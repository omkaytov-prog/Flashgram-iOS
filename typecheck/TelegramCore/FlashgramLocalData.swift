import Foundation
import Postbox
import SwiftSignalKit

// Flashgram: everything the user changed in how Telegram looks on this device: profiles, gifts, balances, posts.
// Nothing here is sent to Telegram. The values are read only where something is drawn, and the account's real data,
// gifts, payments and limits stay as they are.

private let flashgramLocalDataPipe = ValuePipe<Void>()

/// Fires at once and then after every change of the local data.
public func flashgramLocalDataUpdates() -> Signal<Void, NoError> {
    return .single(Void())
    |> then(flashgramLocalDataPipe.signal())
}

/// One JSON file in Application Support, read once and kept in memory.
private final class FlashgramStore<Value: Codable> {
    private let name: String
    private let empty: Value
    private let value = Atomic<Value?>(value: nil)
    private let queue: Queue

    init(name: String, empty: Value) {
        self.name = name
        self.empty = empty
        self.queue = Queue(name: "flashgram.\(name)", qos: .utility)
    }

    private func url() -> URL? {
        guard let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let _ = try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        return directory.appendingPathComponent("flashgram-\(self.name).json")
    }

    private func load() -> Value {
        guard let url = self.url(), let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Value.self, from: data) else {
            return self.empty
        }
        return value
    }

    func get() -> Value {
        let current = self.value.modify { current -> Value? in
            return current ?? self.load()
        }
        return current ?? self.empty
    }

    func update(_ f: (Value) -> Value) {
        let _ = self.value.modify { current -> Value? in
            return f(current ?? self.load())
        }
        self.queue.async {
            guard let value = self.value.with({ $0 }), let url = self.url(), let data = try? JSONEncoder().encode(value) else {
                return
            }
            let _ = try? data.write(to: url, options: .atomic)
        }
        flashgramLocalDataPipe.putNext(Void())
    }
}

// MARK: - Profiles

public struct FlashgramLocalProfile: Codable, Equatable {
    /// The peer's name when it was chosen, for the list of changed profiles.
    public var title: String
    public var premiumBadge: Bool
    public var verified: Bool
    public var verificationIconFileId: Int64?
    public var emojiStatus: PeerEmojiStatus?
    public var phone: String
    public var usernames: [String]
    public var ratingPoints: Int64?
    public var nameColor: Int32?
    public var backgroundEmojiId: Int64?
    public var profileColor: Int32?
    public var profileBackgroundEmojiId: Int64?
    public var businessHours: TelegramBusinessHours?
    public var businessHoursText: String
    public var address: String
    public var subscribers: Int32?
    public var paidMessageStars: Int64?

    public init() {
        self.title = ""
        self.premiumBadge = false
        self.verified = false
        self.verificationIconFileId = nil
        self.emojiStatus = nil
        self.phone = ""
        self.usernames = []
        self.ratingPoints = nil
        self.nameColor = nil
        self.backgroundEmojiId = nil
        self.profileColor = nil
        self.profileBackgroundEmojiId = nil
        self.businessHours = nil
        self.businessHoursText = ""
        self.address = ""
        self.subscribers = nil
        self.paidMessageStars = nil
    }

    public var isEmpty: Bool {
        var empty = FlashgramLocalProfile()
        empty.title = self.title
        return self == empty
    }

    /// Telegram does not publish its table of levels; here a level starts at its square times a hundred points.
    public static func points(level: Int64) -> Int64 {
        return level * level * 100
    }

    public var level: Int64? {
        guard let ratingPoints = self.ratingPoints else {
            return nil
        }
        return Int64((Double(max(0, ratingPoints)) / 100.0).squareRoot())
    }
}

private let flashgramProfiles = FlashgramStore<[String: FlashgramLocalProfile]>(name: "profiles", empty: [:])

/// The local look of a profile, nil when the user changed nothing in it.
public func flashgramLocalProfile(_ peerId: PeerId) -> FlashgramLocalProfile? {
    let profiles = flashgramProfiles.get()
    if profiles.isEmpty {
        return nil
    }
    return profiles["\(peerId.toInt64())"]
}

public func flashgramLocalProfiles() -> [(peerId: PeerId, profile: FlashgramLocalProfile)] {
    return flashgramProfiles.get().compactMap { key, profile -> (peerId: PeerId, profile: FlashgramLocalProfile)? in
        guard let value = Int64(key) else {
            return nil
        }
        return (peerId: PeerId(value), profile: profile)
    }.sorted(by: { $0.peerId.toInt64() < $1.peerId.toInt64() })
}

public func flashgramUpdateLocalProfile(_ peerId: PeerId, _ f: (FlashgramLocalProfile) -> FlashgramLocalProfile) {
    flashgramProfiles.update { profiles in
        var profiles = profiles
        let key = "\(peerId.toInt64())"
        let updated = f(profiles[key] ?? FlashgramLocalProfile())
        if updated.isEmpty {
            profiles.removeValue(forKey: key)
        } else {
            profiles[key] = updated
        }
        return profiles
    }
}

/// What the profile page reads besides the peer itself: hours, address, rating and the number of subscribers.
public func flashgramDisplayedCachedData(_ cachedData: CachedPeerData?, peerId: PeerId) -> CachedPeerData? {
    guard let profile = flashgramLocalProfile(peerId) else {
        return cachedData
    }
    if var userData = cachedData as? CachedUserData {
        if let businessHours = profile.businessHours {
            userData = userData.withUpdatedBusinessHours(businessHours)
        }
        if !profile.address.isEmpty {
            userData = userData.withUpdatedBusinessLocation(TelegramBusinessLocation(address: profile.address, coordinates: nil))
        }
        if let level = profile.level, let points = profile.ratingPoints {
            userData = userData.withUpdatedStarRating(TelegramStarRating(level: Int32(clamping: level), currentLevelStars: FlashgramLocalProfile.points(level: level), stars: points, nextLevelStars: FlashgramLocalProfile.points(level: level + 1)))
        }
        return userData
    } else if let channelData = cachedData as? CachedChannelData, let subscribers = profile.subscribers {
        return channelData.withUpdatedParticipantsSummary(channelData.participantsSummary.withUpdatedMemberCount(subscribers))
    }
    return cachedData
}

// MARK: - Gifts

public struct FlashgramProfileGift: Codable, Equatable {
    public var uid: String
    public var accountId: Int64
    public var ownerId: Int64
    public var gift: StarGift
    public var date: Int32
    public var senderId: Int64?
    public var text: String?
    public var isPinned: Bool
    public var isHidden: Bool
    /// What the gift was copied from, so that copying a collection again skips it.
    public var sourceKey: String?

    public init(accountPeerId: PeerId, ownerPeerId: PeerId, gift: StarGift, date: Int32, senderPeerId: PeerId? = nil, text: String? = nil, sourceKey: String? = nil) {
        self.uid = UUID().uuidString
        self.accountId = accountPeerId.toInt64()
        self.ownerId = ownerPeerId.toInt64()
        self.gift = gift
        self.date = date
        self.senderId = senderPeerId?.toInt64()
        self.text = text
        self.isPinned = false
        self.isHidden = false
        self.sourceKey = sourceKey
    }
}

public let flashgramProfileGiftsLimit: Int = 1000

private let flashgramProfileGifts = FlashgramStore<[FlashgramProfileGift]>(name: "gifts", empty: [])

public func flashgramLoadProfileGifts(accountPeerId: PeerId, ownerPeerId: PeerId) -> [FlashgramProfileGift] {
    let accountId = accountPeerId.toInt64()
    let ownerId = ownerPeerId.toInt64()
    return flashgramProfileGifts.get().filter { $0.accountId == accountId && $0.ownerId == ownerId }
}

public func flashgramHasLocalGifts(accountPeerId: PeerId, ownerPeerId: PeerId) -> Bool {
    guard UserDefaults.standard.bool(forKey: "flashgram.localGiftsEnabled") else {
        return false
    }
    return flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId).contains(where: { !$0.isHidden })
}

/// Adds the gifts in front of the stored ones, without those already copied; returns the ids of the added ones.
public func flashgramAppendProfileGifts(_ gifts: [FlashgramProfileGift]) -> [String] {
    var added: [FlashgramProfileGift] = []
    flashgramProfileGifts.update { current in
        added = []
        let key: (FlashgramProfileGift) -> String? = { gift in
            return gift.sourceKey.flatMap { "\(gift.accountId):\(gift.ownerId):\($0)" }
        }
        var known = Set(current.compactMap(key))
        for gift in gifts {
            if let giftKey = key(gift), !known.insert(giftKey).inserted {
                continue
            }
            added.append(gift)
        }
        return Array((added + current).prefix(flashgramProfileGiftsLimit))
    }
    return added.prefix(flashgramProfileGiftsLimit).map { $0.uid }
}

public func flashgramUpdateProfileGift(uid: String, _ f: (FlashgramProfileGift) -> FlashgramProfileGift) {
    flashgramProfileGifts.update { current in
        return current.map { $0.uid == uid ? f($0) : $0 }
    }
}

public func flashgramRemoveProfileGifts(uids: [String]) {
    let uids = Set(uids)
    flashgramProfileGifts.update { current in
        return current.filter { !uids.contains($0.uid) }
    }
}

/// Moves the gift by one place among the gifts of the same profile.
public func flashgramMoveProfileGift(uid: String, up: Bool) {
    flashgramProfileGifts.update { current in
        guard let index = current.firstIndex(where: { $0.uid == uid }) else {
            return current
        }
        let gift = current[index]
        let others = current.indices.filter { $0 != index && current[$0].accountId == gift.accountId && current[$0].ownerId == gift.ownerId && current[$0].isPinned == gift.isPinned }
        guard let other = up ? others.last(where: { $0 < index }) : others.first(where: { $0 > index }) else {
            return current
        }
        var updated = current
        updated.swapAt(index, other)
        return updated
    }
}

/// The collectible as it looks in a local profile: its owner's, and not for sale.
public func flashgramLocalCopy(of gift: StarGift.UniqueGift, ownerPeerId: EnginePeer.Id) -> StarGift.UniqueGift {
    return StarGift.UniqueGift(
        id: gift.id,
        giftId: gift.giftId,
        title: gift.title,
        number: gift.number,
        slug: gift.slug,
        owner: .peerId(ownerPeerId),
        attributes: gift.attributes,
        availability: gift.availability,
        giftAddress: nil,
        resellAmounts: nil,
        resellForTonOnly: false,
        releasedBy: gift.releasedBy,
        valueAmount: gift.valueAmount,
        valueCurrency: gift.valueCurrency,
        valueUsdAmount: gift.valueUsdAmount,
        flags: StarGift.UniqueGift.Flags(rawValue: 0),
        themePeerId: nil,
        peerColor: gift.peerColor,
        hostPeerId: nil,
        minOfferStars: nil,
        craftChancePermille: nil
    )
}

/// A collectible made on this device from a catalogue gift; `attributes` are the chosen model, pattern and backdrop.
public func flashgramMakeLocalNft(from gift: StarGift.Gift, attributes: [StarGift.UniqueGift.Attribute], number: Int32, ownerPeerId: EnginePeer.Id) -> StarGift.UniqueGift {
    let title = gift.title ?? "Flashgram Gift"
    let rarity: StarGift.UniqueGift.Attribute.Rarity = .permille(5)
    var resolved = attributes
    if !resolved.contains(where: { $0.attributeType == .model }) {
        resolved.append(.model(name: title, file: gift.file, rarity: rarity, crafted: false))
    }
    if !resolved.contains(where: { $0.attributeType == .pattern }) {
        resolved.append(.pattern(name: title, file: gift.file, rarity: rarity))
    }
    if !resolved.contains(where: { $0.attributeType == .backdrop }) {
        resolved.append(.backdrop(name: "Flashgram", id: 1, innerColor: 0xFF8A3D, outerColor: 0xCC5A10, patternColor: 0xFFFFFF, textColor: 0xFFFFFF, rarity: rarity))
    }
    let localId = -Int64.random(in: 1 ... Int64(Int32.max) * 1000)
    return StarGift.UniqueGift(
        id: localId,
        giftId: gift.id,
        title: title,
        number: number,
        slug: "flashgram-\(-localId)",
        owner: .peerId(ownerPeerId),
        attributes: resolved,
        availability: StarGift.UniqueGift.Availability(issued: max(number, 1), total: max(number, 10000)),
        giftAddress: nil,
        resellAmounts: nil,
        resellForTonOnly: false,
        releasedBy: nil,
        valueAmount: nil,
        valueCurrency: nil,
        valueUsdAmount: nil,
        flags: StarGift.UniqueGift.Flags(rawValue: 0),
        themePeerId: nil,
        peerColor: nil,
        hostPeerId: nil,
        minOfferStars: nil,
        craftChancePermille: nil
    )
}

/// A gift of another profile as it is added to a local one.
public func flashgramCopiedGift(_ item: ProfileGiftsContext.State.StarGift, from peerId: EnginePeer.Id, accountPeerId: EnginePeer.Id, ownerPeerId: EnginePeer.Id) -> FlashgramProfileGift {
    switch item.gift {
    case .generic:
        let itemKey: String
        switch item.reference {
        case let .message(messageId):
            itemKey = "m\(messageId.id)"
        case let .peer(_, id):
            itemKey = "p\(id)"
        case let .slug(slug):
            itemKey = "s\(slug)"
        case nil:
            itemKey = "d\(item.date)"
        }
        return FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId, gift: item.gift, date: item.date, sourceKey: "gift:\(peerId.toInt64()):\(itemKey)")
    case let .unique(gift):
        return FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId, gift: .unique(flashgramLocalCopy(of: gift, ownerPeerId: ownerPeerId)), date: item.date, sourceKey: "nft:\(gift.slug)")
    }
}

// The stored gifts of a profile as entries of the native grid. They carry no reference, so actions on them that need
// the server do nothing.
func flashgramProfileGiftStates(accountPeerId: PeerId, ownerPeerId: PeerId, filter: ProfileGiftsContext.Filters, peers: [PeerId: EnginePeer]) -> [ProfileGiftsContext.State.StarGift] {
    // Lists made for an action on a real gift (upgrade, sale, name colour) never show local ones.
    if !filter.contains(.displayed) || filter.contains(.peerColor) || filter.contains(.onTonSale) {
        return []
    }
    let gifts = flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId).filter { item in
        if item.isHidden {
            return false
        }
        switch item.gift {
        case .generic:
            return filter.contains(.unlimited)
        case .unique:
            return filter.contains(.unique) && filter.contains(.unlimited)
        }
    }
    return (gifts.filter { $0.isPinned } + gifts.filter { !$0.isPinned }).map { item in
        return ProfileGiftsContext.State.StarGift(
            gift: item.gift,
            reference: nil,
            fromPeer: item.senderId.flatMap { peers[PeerId($0)] },
            date: item.date,
            text: item.text,
            entities: nil,
            nameHidden: false,
            savedToProfile: true,
            pinnedToTop: false,
            convertStars: nil,
            canUpgrade: false,
            canExportDate: nil,
            upgradeStars: nil,
            transferStars: nil,
            canTransferDate: nil,
            canResaleDate: nil,
            collectionIds: nil,
            prepaidUpgradeHash: nil,
            upgradeSeparate: false,
            dropOriginalDetailsStars: nil,
            number: nil,
            isRefunded: false,
            canCraftAt: nil
        )
    }
}

// MARK: - Delivery, now or later

public struct FlashgramGiftDelivery: Codable, Equatable {
    public var uid: String
    /// One number of gifts sent from the form is one operation in the history.
    public var operationId: String
    public var accountId: Int64
    public var gift: StarGift
    public var senderId: Int64?
    public var recipientId: Int64
    public var text: String?
    public var date: Int32
    public var title: String

    public init(operationId: String, accountPeerId: PeerId, gift: StarGift, senderPeerId: PeerId?, recipientPeerId: PeerId, text: String?, date: Int32, title: String) {
        self.uid = UUID().uuidString
        self.operationId = operationId
        self.accountId = accountPeerId.toInt64()
        self.gift = gift
        self.senderId = senderPeerId?.toInt64()
        self.recipientId = recipientPeerId.toInt64()
        self.text = text
        self.date = date
        self.title = title
    }
}

private let flashgramScheduledGifts = FlashgramStore<[FlashgramGiftDelivery]>(name: "scheduled", empty: [])

public func flashgramLoadScheduledGifts(accountPeerId: PeerId) -> [FlashgramGiftDelivery] {
    let accountId = accountPeerId.toInt64()
    return flashgramScheduledGifts.get().filter { $0.accountId == accountId }.sorted(by: { $0.date < $1.date })
}

public func flashgramScheduleGifts(_ deliveries: [FlashgramGiftDelivery]) {
    flashgramScheduledGifts.update { $0 + deliveries }
}

public func flashgramRemoveScheduledGift(uid: String) {
    flashgramScheduledGifts.update { current in
        return current.filter { $0.uid != uid }
    }
}

public func flashgramUpdateScheduledGift(uid: String, _ f: (FlashgramGiftDelivery) -> FlashgramGiftDelivery) {
    flashgramScheduledGifts.update { current in
        return current.map { $0.uid == uid ? f($0) : $0 }
    }
}

/// Puts the gift into the recipient's local profile and its card into the chat. The card is a local message of this
/// device; nothing is bought, paid or sent.
func flashgramDeliverGift(postbox: Postbox, accountPeerId: PeerId, delivery: FlashgramGiftDelivery) -> Signal<Void, NoError> {
    let recipientPeerId = PeerId(delivery.recipientId)
    let senderPeerId = delivery.senderId.flatMap { PeerId($0) }
    let isIncoming = recipientPeerId == accountPeerId
    return postbox.transaction { transaction -> MessageId? in
        let chatPeerId: PeerId
        let authorPeerId: PeerId
        if isIncoming {
            // Without a sender the gift is only in the profile.
            guard let senderPeerId else {
                return nil
            }
            chatPeerId = senderPeerId
            authorPeerId = senderPeerId
        } else {
            chatPeerId = recipientPeerId
            authorPeerId = accountPeerId
        }
        guard transaction.getPeer(chatPeerId) != nil else {
            return nil
        }
        let actionType: TelegramMediaActionType
        switch delivery.gift {
        case .generic:
            actionType = .starGift(gift: delivery.gift, convertStars: nil, text: delivery.text, entities: nil, nameHidden: false, savedToProfile: false, converted: false, upgraded: false, canUpgrade: false, upgradeStars: nil, isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: authorPeerId, savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false, isAuctionAcquired: false, toPeerId: recipientPeerId, number: nil)
        case .unique:
            actionType = .starGiftUnique(gift: delivery.gift, isUpgrade: false, isTransferred: false, savedToProfile: false, canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false, peerId: nil, senderId: authorPeerId, savedId: nil, resaleAmount: nil, canTransferDate: nil, canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false, canCraftAt: nil, isCrafted: false, text: delivery.text, entities: nil, nameHidden: false)
        }
        let messageId = generateEphemeralLocalMessageId(peerId: chatPeerId, transaction: transaction, namespace: Namespaces.Message.Local)
        let isFromOther = authorPeerId != accountPeerId
        let storeMessage = StoreMessage(id: messageId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: delivery.date, flags: isFromOther ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: authorPeerId, text: "", attributes: [], media: [TelegramMediaAction(action: actionType)])
        let _ = transaction.addMessages([storeMessage], location: .Random)
        return messageId
    }
    |> map { messageId -> Void in
        let giftUids = flashgramAppendProfileGifts([FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: recipientPeerId, gift: delivery.gift, date: delivery.date, senderPeerId: isIncoming ? senderPeerId : accountPeerId, text: delivery.text)])
        flashgramRecordGifts(operationId: delivery.operationId, accountPeerId: accountPeerId, title: delivery.title, date: delivery.date, giftUids: giftUids, messageIds: messageId.flatMap { [$0] } ?? [])
        return Void()
    }
}

public func flashgramDeliverGift(account: Account, delivery: FlashgramGiftDelivery) -> Signal<Void, NoError> {
    return flashgramDeliverGift(postbox: account.postbox, accountPeerId: account.peerId, delivery: delivery)
}

/// Delivers the gifts whose time has come, also those that came due while the app was closed.
func managedFlashgramScheduledGifts(postbox: Postbox, accountPeerId: PeerId) -> Signal<Never, NoError> {
    let poll = Signal<Never, NoError> { subscriber in
        let now = Int32(Date().timeIntervalSince1970)
        let due = flashgramLoadScheduledGifts(accountPeerId: accountPeerId).filter { $0.date <= now }
        if due.isEmpty {
            subscriber.putCompletion()
            return EmptyDisposable
        }
        let dueUids = Set(due.map { $0.uid })
        flashgramScheduledGifts.update { current in
            return current.filter { !dueUids.contains($0.uid) }
        }
        return combineLatest(due.map { flashgramDeliverGift(postbox: postbox, accountPeerId: accountPeerId, delivery: $0) }).start(completed: {
            subscriber.putCompletion()
        })
    }
    return (poll |> then(.complete() |> suspendAwareDelay(5.0, queue: Queue.concurrentDefaultQueue()))) |> restart
}

// MARK: - Balances and history

public struct FlashgramOperation: Codable, Equatable {
    public enum Kind: Int32, Codable {
        case stars
        case gram
        case gifts
    }

    public var uid: String
    public var accountId: Int64
    public var kind: Kind
    /// Stars, or nanotons for GRAM; for gifts the stars taken from the local balance.
    public var amount: Int64
    public var title: String
    public var date: Int32
    public var giftUids: [String]
    public var messageIds: [EngineMessage.Id]
    /// The gifts the operation took away; undoing it brings them back.
    public var removedGifts: [FlashgramProfileGift]

    public init(uid: String = UUID().uuidString, accountPeerId: PeerId, kind: Kind, amount: Int64, title: String, date: Int32, giftUids: [String] = [], messageIds: [EngineMessage.Id] = [], removedGifts: [FlashgramProfileGift] = []) {
        self.uid = uid
        self.accountId = accountPeerId.toInt64()
        self.kind = kind
        self.amount = amount
        self.title = title
        self.date = date
        self.giftUids = giftUids
        self.messageIds = messageIds
        self.removedGifts = removedGifts
    }
}

private let flashgramOperations = FlashgramStore<[FlashgramOperation]>(name: "operations", empty: [])

public func flashgramLoadOperations(accountPeerId: PeerId) -> [FlashgramOperation] {
    let accountId = accountPeerId.toInt64()
    return flashgramOperations.get().filter { $0.accountId == accountId }.sorted(by: { $0.date > $1.date })
}

public func flashgramAddOperation(_ operation: FlashgramOperation) {
    flashgramOperations.update { $0 + [operation] }
}

public func flashgramUpdateOperation(uid: String, _ f: (FlashgramOperation) -> FlashgramOperation) {
    flashgramOperations.update { current in
        return current.map { $0.uid == uid ? f($0) : $0 }
    }
}

public func flashgramRemoveOperation(uid: String) {
    flashgramOperations.update { current in
        return current.filter { $0.uid != uid }
    }
}

public func flashgramRecordGifts(operationId: String, accountPeerId: PeerId, title: String, date: Int32, giftUids: [String], messageIds: [EngineMessage.Id]) {
    flashgramOperations.update { current in
        var current = current
        if let index = current.firstIndex(where: { $0.uid == operationId }) {
            current[index].giftUids.append(contentsOf: giftUids)
            current[index].messageIds.append(contentsOf: messageIds)
        } else {
            current.append(FlashgramOperation(uid: operationId, accountPeerId: accountPeerId, kind: .gifts, amount: 0, title: title, date: date, giftUids: giftUids, messageIds: messageIds))
        }
        return current
    }
}

private func flashgramBalanceKey(ton: Bool) -> String {
    return ton ? "flashgram.localGramNano" : "flashgram.localStars"
}

/// The balance shown instead of the real one, nil for the real one. GRAM is in nanotons, as the server sends it.
public func flashgramLocalBalance(ton: Bool) -> Int64? {
    guard let value = UserDefaults.standard.object(forKey: flashgramBalanceKey(ton: ton)) as? NSNumber, value.int64Value >= 0 else {
        return nil
    }
    return value.int64Value
}

public func flashgramSetLocalBalance(ton: Bool, value: Int64?) {
    if let value {
        UserDefaults.standard.set(NSNumber(value: value), forKey: flashgramBalanceKey(ton: ton))
    } else {
        UserDefaults.standard.removeObject(forKey: flashgramBalanceKey(ton: ton))
    }
    flashgramLocalDataPipe.putNext(Void())
}

/// Undoes what the operation did: its gifts, their cards, the gifts still waiting, and the balance.
public func flashgramUndoOperation(account: Account, operation: FlashgramOperation) -> Signal<Void, NoError> {
    let postbox = account.postbox
    flashgramRemoveProfileGifts(uids: operation.giftUids)
    if !operation.removedGifts.isEmpty {
        let _ = flashgramAppendProfileGifts(operation.removedGifts)
    }
    flashgramScheduledGifts.update { current in
        return current.filter { $0.operationId != operation.uid }
    }
    if operation.amount != 0 {
        let isGram = operation.kind == .gram
        if let balance = flashgramLocalBalance(ton: isGram) {
            flashgramSetLocalBalance(ton: isGram, value: max(0, balance - operation.amount))
        }
    }
    flashgramRemoveOperation(uid: operation.uid)
    if operation.messageIds.isEmpty {
        return .single(Void())
    }
    return postbox.transaction { transaction -> Void in
        transaction.deleteMessages(operation.messageIds, forEachMedia: nil)
    }
}

// MARK: - Posts

public struct FlashgramPostStats: Codable, Equatable {
    public var views: Int64?
    public var forwards: Int64?
    public var reactions: [MessageReaction]

    public init(views: Int64? = nil, forwards: Int64? = nil, reactions: [MessageReaction] = []) {
        self.views = views
        self.forwards = forwards
        self.reactions = reactions
    }

    public var isEmpty: Bool {
        return self == FlashgramPostStats()
    }
}

private let flashgramPosts = FlashgramStore<[String: FlashgramPostStats]>(name: "posts", empty: [:])

private func flashgramPostKey(_ id: MessageId) -> String {
    return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
}

public func flashgramPostStats(_ id: EngineMessage.Id) -> FlashgramPostStats? {
    let posts = flashgramPosts.get()
    if posts.isEmpty {
        return nil
    }
    return posts[flashgramPostKey(id)]
}

public func flashgramSetPostStats(account: Account, id: EngineMessage.Id, stats: FlashgramPostStats) -> Signal<Void, NoError> {
    let postbox = account.postbox
    flashgramPosts.update { posts in
        var posts = posts
        if stats.isEmpty {
            posts.removeValue(forKey: flashgramPostKey(id))
        } else {
            posts[flashgramPostKey(id)] = stats
        }
        return posts
    }
    // The message is stored again as it is: its new version makes the open chat draw it again.
    return postbox.transaction { transaction -> Void in
        transaction.updateMessage(id, update: { currentMessage in
            let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
        })
    }
}

/// The message as the chat draws it, with the local counters and the local price of messages.
public func flashgramDisplayedMessage(_ message: Message, accountPeerId: PeerId) -> Message {
    guard message.id.namespace == Namespaces.Message.Cloud else {
        return message
    }
    let stats = flashgramPostStats(message.id)
    var paidStars: Int64?
    if message.id.peerId.namespace == Namespaces.Peer.CloudUser, message.id.peerId != accountPeerId {
        // Whoever gets the message sets its price.
        paidStars = flashgramLocalProfile(message.flags.contains(.Incoming) ? accountPeerId : message.id.peerId)?.paidMessageStars
    }
    if stats == nil && paidStars == nil {
        return message
    }
    var attributes = message.attributes
    if let paidStars, paidStars > 0, !attributes.contains(where: { $0 is PaidStarsMessageAttribute }) {
        attributes.append(PaidStarsMessageAttribute(stars: StarsAmount(value: paidStars, nanos: 0), postponeSending: false))
    }
    if let views = stats?.views {
        attributes.removeAll(where: { $0 is ViewCountMessageAttribute })
        attributes.append(ViewCountMessageAttribute(count: Int(views)))
    }
    if let forwards = stats?.forwards {
        attributes.removeAll(where: { $0 is ForwardCountMessageAttribute })
        attributes.append(ForwardCountMessageAttribute(count: Int(forwards)))
    }
    if let reactions = stats?.reactions, !reactions.isEmpty {
        let current = attributes.first(where: { $0 is ReactionsMessageAttribute }) as? ReactionsMessageAttribute
        attributes.removeAll(where: { $0 is ReactionsMessageAttribute })
        attributes.append(ReactionsMessageAttribute(canViewList: false, isTags: current?.isTags ?? false, reactions: reactions, recentPeers: [], topPeers: []))
    }
    return message.withUpdatedAttributes(attributes)
}

/// Whether the post's stars were set here; a tap on them must not start a real payment.
public func flashgramHasLocalStarsReaction(_ id: EngineMessage.Id) -> Bool {
    return flashgramPostStats(id)?.reactions.contains(where: { $0.value == .stars }) ?? false
}

// MARK: - Reset

/// Removes everything the user changed for this account.
public func flashgramClearLocalData(accountPeerId: PeerId) {
    let accountId = accountPeerId.toInt64()
    flashgramProfiles.update { _ in [:] }
    flashgramPosts.update { _ in [:] }
    flashgramProfileGifts.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramScheduledGifts.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramOperations.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramSetLocalBalance(ton: false, value: nil)
    flashgramSetLocalBalance(ton: true, value: nil)
}
