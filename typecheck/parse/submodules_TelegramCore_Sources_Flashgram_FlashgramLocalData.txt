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

private let flashgramLocalGiftsKey = "flashgram.localGiftsEnabled"

/// Whether the local gifts and balances are shown.
public func flashgramLocalGiftsEnabled() -> Bool {
    return UserDefaults.standard.bool(forKey: flashgramLocalGiftsKey)
}

public func flashgramSetLocalGiftsEnabled(_ value: Bool) {
    if flashgramLocalGiftsEnabled() != value {
        UserDefaults.standard.set(value, forKey: flashgramLocalGiftsKey)
        flashgramLocalDataPipe.putNext(Void())
    }
}

private let flashgramCurrentAccount = Atomic<Int64>(value: 0)

/// The account whose chats are on screen. Profiles and posts are kept for every account on its own, and the places that
/// draw a name or a colour know only the peer.
public func flashgramSetCurrentAccount(_ peerId: PeerId) {
    let accountId = peerId.toInt64()
    if flashgramCurrentAccount.swap(accountId) != accountId {
        flashgramMoveSharedData(accountId: accountId)
        flashgramLocalDataPipe.putNext(Void())
    }
}

private func flashgramAccountKey(_ key: String) -> String {
    return "\(flashgramCurrentAccount.with({ $0 })):\(key)"
}

/// The first version kept the profiles, posts and balances of all the accounts together; they go to the account that is
/// open when the update starts.
private func flashgramMoveSharedData(accountId: Int64) {
    if flashgramProfiles.get().keys.contains(where: { !$0.contains(":") }) {
        flashgramProfiles.update { profiles in
            var updated: [String: FlashgramLocalProfile] = [:]
            for (key, profile) in profiles {
                updated[key.contains(":") ? key : "\(accountId):\(key)"] = profile
            }
            return updated
        }
    }
    if flashgramPosts.get().keys.contains(where: { $0.components(separatedBy: ":").count == 3 }) {
        flashgramPosts.update { posts in
            var updated: [String: FlashgramPostStats] = [:]
            for (key, stats) in posts {
                updated[key.components(separatedBy: ":").count == 3 ? "\(accountId):\(key)" : key] = stats
            }
            return updated
        }
    }
    for ton in [false, true] {
        let sharedKey = ton ? "flashgram.localGramNano" : "flashgram.localStars"
        if let value = UserDefaults.standard.object(forKey: sharedKey) as? NSNumber {
            UserDefaults.standard.set(value, forKey: flashgramBalanceKey(accountId: accountId, ton: ton))
            UserDefaults.standard.removeObject(forKey: sharedKey)
        }
    }
}

/// One JSON file in Application Support, read once and kept in memory.
private final class FlashgramStore<Value: Codable> {
    private let name: String
    private let empty: Value
    private let value = Atomic<Value?>(value: nil)
    private let waitsForSaving = Atomic<Bool>(value: false)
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
        // Many changes in a row are written once.
        if !self.waitsForSaving.swap(true) {
            self.queue.async {
                let _ = self.waitsForSaving.swap(false)
                guard let value = self.value.with({ $0 }), let url = self.url(), let data = try? JSONEncoder().encode(value) else {
                    return
                }
                let _ = try? data.write(to: url, options: .atomic)
            }
        }
        flashgramLocalDataPipe.putNext(Void())
    }
}

// MARK: - Profiles

/// What a collectible username or number is said to have cost. `name` is the username in lower case or the digits.
public struct FlashgramCollectible: Codable, Equatable {
    public var name: String
    public var nanoGram: Int64
    public var usdCents: Int64
    public var date: Int32

    public init(name: String, nanoGram: Int64, usdCents: Int64, date: Int32) {
        self.name = name
        self.nanoGram = nanoGram
        self.usdCents = usdCents
        self.date = date
    }
}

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
    public var collectibles: [FlashgramCollectible]?
    /// Points that join the rating at the date.
    public var pendingPoints: Int64?
    public var pendingDate: Int32?
    public var boosts: Int32?
    public var boostLevel: Int32?
    /// The channel in the profile; zero hides the real one.
    public var personalChannelId: Int64?
    /// The real badge or status is not shown.
    public var hidesVerified: Bool?
    public var hidesEmojiStatus: Bool?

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
        self.collectibles = nil
        self.pendingPoints = nil
        self.pendingDate = nil
        self.boosts = nil
        self.boostLevel = nil
        self.personalChannelId = nil
        self.hidesVerified = nil
        self.hidesEmojiStatus = nil
    }

    public var isEmpty: Bool {
        var empty = FlashgramLocalProfile()
        empty.title = self.title
        return self == empty
    }

    /// Telegram does not publish its table of levels; here a level starts at its square times a hundred points.
    public static func points(level: Int64) -> Int64 {
        return level < 0 ? -level * level * 100 : level * level * 100
    }

    public static func level(points: Int64) -> Int64 {
        return points < 0 ? -1 : Int64((Double(points) / 100.0).squareRoot())
    }

    /// The points now: those set, with the ones whose time has come.
    public func currentPoints(now: Int32 = Int32(Date().timeIntervalSince1970)) -> Int64? {
        guard let ratingPoints = self.ratingPoints else {
            return nil
        }
        if let pendingPoints = self.pendingPoints, let pendingDate = self.pendingDate, pendingDate <= now {
            return ratingPoints + pendingPoints
        }
        return ratingPoints
    }

    public var level: Int64? {
        return self.currentPoints().flatMap { FlashgramLocalProfile.level(points: $0) }
    }

    static func rating(points: Int64) -> TelegramStarRating {
        let level = FlashgramLocalProfile.level(points: points)
        return TelegramStarRating(level: Int32(clamping: level), currentLevelStars: FlashgramLocalProfile.points(level: level), stars: points, nextLevelStars: FlashgramLocalProfile.points(level: level + 1))
    }

    public func collectible(_ name: String) -> FlashgramCollectible? {
        let name = name.lowercased()
        return self.collectibles?.first(where: { $0.name == name })
    }
}

private let flashgramProfiles = FlashgramStore<[String: FlashgramLocalProfile]>(name: "profiles", empty: [:])

/// The local look of a profile, nil when the user changed nothing in it.
public func flashgramLocalProfile(_ peerId: PeerId) -> FlashgramLocalProfile? {
    let profiles = flashgramProfiles.get()
    if profiles.isEmpty {
        return nil
    }
    return profiles[flashgramAccountKey("\(peerId.toInt64())")]
}

public func flashgramLocalProfiles() -> [(peerId: PeerId, profile: FlashgramLocalProfile)] {
    let prefix = flashgramAccountKey("")
    return flashgramProfiles.get().compactMap { key, profile -> (peerId: PeerId, profile: FlashgramLocalProfile)? in
        guard key.hasPrefix(prefix), let value = Int64(key.dropFirst(prefix.count)) else {
            return nil
        }
        return (peerId: PeerId(value), profile: profile)
    }.sorted(by: { $0.peerId.toInt64() < $1.peerId.toInt64() })
}

public func flashgramUpdateLocalProfile(_ peerId: PeerId, _ f: (FlashgramLocalProfile) -> FlashgramLocalProfile) {
    flashgramProfiles.update { profiles in
        var profiles = profiles
        let key = flashgramAccountKey("\(peerId.toInt64())")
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
    var cachedData = cachedData
    if let userData = cachedData as? CachedUserData {
        let walletCard = flashgramDisplayedWalletCard(userData.walletCard, peerId: peerId)
        if walletCard != userData.walletCard {
            cachedData = userData.withUpdatedWalletCard(walletCard)
        }
    }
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
        if let points = profile.currentPoints() {
            userData = userData.withUpdatedStarRating(FlashgramLocalProfile.rating(points: points))
            var pendingRating: TelegramStarPendingRating?
            if let pendingPoints = profile.pendingPoints, let pendingDate = profile.pendingDate, pendingDate > Int32(Date().timeIntervalSince1970) {
                pendingRating = TelegramStarPendingRating(rating: FlashgramLocalProfile.rating(points: points + pendingPoints), timestamp: pendingDate)
            }
            userData = userData.withUpdatedPendingStarRating(pendingRating)
        }
        return userData
    } else if let channelData = cachedData as? CachedChannelData, let subscribers = profile.subscribers {
        return channelData.withUpdatedParticipantsSummary(channelData.participantsSummary.withUpdatedMemberCount(subscribers))
    }
    return cachedData
}

/// The price and the date set for a username or a number in any of the changed profiles.
func flashgramCollectibleInfo(subject: TelegramCollectibleItemInfo.Subject) -> TelegramCollectibleItemInfo? {
    let name: String
    let url: String
    switch subject {
    case let .username(username):
        name = username.lowercased()
        url = "https://fragment.com/username/\(name)"
    case let .phoneNumber(phoneNumber):
        name = phoneNumber.filter { "0123456789".contains($0) }
        url = "https://fragment.com/number/\(name)"
    }
    for item in flashgramLocalProfiles() {
        if let collectible = item.profile.collectible(name) {
            return TelegramCollectibleItemInfo(subject: subject, purchaseDate: collectible.date, currency: "USD", currencyAmount: collectible.usdCents, cryptoCurrency: "TON", cryptoCurrencyAmount: collectible.nanoGram, url: url)
        }
    }
    return nil
}

/// The boosts as they are shown on this device; the real ones and what they allow stay as they are.
func flashgramDisplayedBoostStatus(_ status: ChannelBoostStatus?, peerId: PeerId) -> ChannelBoostStatus? {
    guard let status, let profile = flashgramLocalProfile(peerId), profile.boosts != nil || profile.boostLevel != nil else {
        return status
    }
    let boosts = Int(profile.boosts ?? Int32(clamping: status.boosts))
    let level = Int(profile.boostLevel ?? Int32(clamping: status.level))
    return ChannelBoostStatus(level: level, boosts: boosts, giftBoosts: status.giftBoosts, currentLevelBoosts: min(status.currentLevelBoosts, boosts), nextLevelBoosts: max(status.nextLevelBoosts ?? 0, boosts + 1), premiumAudience: status.premiumAudience, url: status.url, prepaidGiveaways: status.prepaidGiveaways, boostedByMe: status.boostedByMe)
}

// A colour of the user's own is a colour number with this bit: Telegram's numbers are small.
private let flashgramRgbFlag: Int32 = 0x40000000

public func flashgramColorNumber(rgb: UInt32) -> Int32 {
    return flashgramRgbFlag | Int32(rgb & 0xffffff)
}

public func flashgramColorRgb(number: Int32) -> UInt32? {
    guard number > 0, number & flashgramRgbFlag != 0 else {
        return nil
    }
    return UInt32(number & 0xffffff)
}

// MARK: - Gifts

private func flashgramGiftEmoji(_ gift: StarGift.Gift) -> String {
    for attribute in gift.file.attributes {
        if case let .Sticker(displayText, _, _) = attribute, !displayText.isEmpty {
            return displayText
        } else if case let .CustomEmoji(_, _, alt, _) = attribute, !alt.isEmpty {
            return alt
        }
    }
    return "🎁"
}

public func flashgramGiftTitle(_ gift: StarGift) -> String {
    switch gift {
    case let .generic(gift):
        return "\(flashgramGiftEmoji(gift)) \(gift.title ?? "Подарок за \(gift.price) ⭐")"
    case let .unique(gift):
        return "💎 \(gift.title) #\(gift.number)"
    }
}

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

/// How many local gifts one profile can have.
public let flashgramProfileGiftsLimit: Int = 1000

private let flashgramProfileGifts = FlashgramStore<[FlashgramProfileGift]>(name: "gifts", empty: [])

public func flashgramProfileGift(uid: String) -> FlashgramProfileGift? {
    return flashgramProfileGifts.get().first(where: { $0.uid == uid })
}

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
        var counts: [String: Int] = [:]
        return (added + current).filter { gift in
            let profileKey = "\(gift.accountId):\(gift.ownerId)"
            let count = (counts[profileKey] ?? 0) + 1
            counts[profileKey] = count
            return count <= flashgramProfileGiftsLimit
        }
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

/// Puts the gifts in the given order into the places they take in the list; the other gifts stay where they are.
public func flashgramOrderProfileGifts(uids: [String]) {
    flashgramProfileGifts.update { current in
        let places = current.indices.filter { uids.contains(current[$0].uid) }
        var gifts: [String: FlashgramProfileGift] = [:]
        for place in places {
            gifts[current[place].uid] = current[place]
        }
        let ordered = uids.compactMap { gifts[$0] }
        guard ordered.count == places.count else {
            return current
        }
        var updated = current
        for (place, gift) in zip(places, ordered) {
            updated[place] = gift
        }
        return updated
    }
}

public func flashgramLocalCopy(of gift: StarGift.UniqueGift, ownerPeerId: EnginePeer.Id) -> StarGift.UniqueGift {
    return flashgramLocalCopy(of: gift, owner: .peerId(ownerPeerId))
}

/// The collectible as it looks in a local profile: its owner's, and not for sale. The owner can be a wallet.
public func flashgramLocalCopy(of gift: StarGift.UniqueGift, owner: StarGift.UniqueGift.Owner) -> StarGift.UniqueGift {
    return StarGift.UniqueGift(
        id: gift.id,
        giftId: gift.giftId,
        title: gift.title,
        number: gift.number,
        slug: gift.slug,
        owner: owner,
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
        return flashgramProfileGiftState(item, fromPeer: item.senderId.flatMap { peers[PeerId($0)] })
    }
}

/// A local gift as an entry of the native grid.
public func flashgramProfileGiftState(_ item: FlashgramProfileGift, fromPeer: EnginePeer?) -> ProfileGiftsContext.State.StarGift {
    return ProfileGiftsContext.State.StarGift(
        gift: item.gift,
        reference: nil,
        fromPeer: fromPeer,
        date: item.date,
        text: item.text,
        entities: nil,
        nameHidden: false,
        savedToProfile: !item.isHidden,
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

/// The local gift behind an entry of the native grid; nil for a real one.
public func flashgramProfileGift(_ state: ProfileGiftsContext.State.StarGift, accountPeerId: PeerId, ownerPeerId: PeerId) -> FlashgramProfileGift? {
    guard state.reference == nil else {
        return nil
    }
    return flashgramLoadProfileGifts(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId).first(where: { gift in
        return !gift.isHidden && gift.gift == state.gift && gift.date == state.date && gift.text == state.text
    })
}

/// The local gift whose card in a chat the message is; nil when that gift is gone: removed, sold, given away or upgraded.
public func flashgramProfileGift(cardId: EngineMessage.Id, gift: StarGift, date: Int32, accountPeerId: PeerId) -> FlashgramProfileGift? {
    guard let operation = flashgramLoadOperations(accountPeerId: accountPeerId).first(where: { $0.messageIds.contains(cardId) }) else {
        return nil
    }
    let gifts = operation.giftUids.compactMap { flashgramProfileGift(uid: $0) }
    return gifts.first(where: { $0.gift == gift && $0.date == date }) ?? (operation.messageIds.count == 1 ? gifts.first : nil)
}

public enum FlashgramUpgradeError: Error {
    /// The gift is no longer there or is a collectible already.
    case gone
    case noBalance
    case notEnough(balance: Int64)
}

/// A random model, pattern and backdrop.
public func flashgramRandomLook(_ attributes: [StarGift.UniqueGift.Attribute]) -> [StarGift.UniqueGift.Attribute] {
    return [StarGift.UniqueGift.Attribute.AttributeType.model, .pattern, .backdrop].compactMap { type in
        return attributes.filter({ $0.attributeType == type }).randomElement()
    }
}

/// Makes a collectible out of a local gift; `price` is taken from the local stars. It can be undone like any operation.
public func flashgramUpgradeGift(accountPeerId: PeerId, uid: String, attributes: [StarGift.UniqueGift.Attribute], price: Int64) -> Result<FlashgramProfileGift, FlashgramUpgradeError> {
    guard let gift = flashgramProfileGift(uid: uid), case let .generic(generic) = gift.gift else {
        return .failure(.gone)
    }
    if price > 0 {
        guard let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: false) else {
            return .failure(.noBalance)
        }
        guard balance >= price else {
            return .failure(.notEnough(balance: balance))
        }
        flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: false, value: balance - price)
    }
    let now = Int32(Date().timeIntervalSince1970)
    let ownerPeerId = PeerId(gift.ownerId)
    let unique = flashgramMakeLocalNft(from: generic, attributes: flashgramRandomLook(attributes), number: Int32.random(in: 1 ... 99999), ownerPeerId: ownerPeerId)
    var upgraded = FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: ownerPeerId, gift: .unique(unique), date: now, senderPeerId: gift.senderId.flatMap { PeerId($0) }, text: gift.text)
    upgraded.isPinned = gift.isPinned
    upgraded.isHidden = gift.isHidden
    flashgramRemoveProfileGifts(uids: [uid])
    let added = flashgramAppendProfileGifts([upgraded])
    flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: .gifts, amount: -price, title: "Улучшение: \(flashgramGiftTitle(.unique(unique)))", date: now, giftUids: added, removedGifts: [gift]))
    return .success(added.first.flatMap { flashgramProfileGift(uid: $0) } ?? upgraded)
}

/// How a collectible looks as an emoji status; nil when it has no model, pattern or backdrop.
public func flashgramEmojiStatus(_ gift: StarGift.UniqueGift) -> PeerEmojiStatus? {
    var fileId: Int64?
    var patternFileId: Int64?
    var colors: (inner: Int32, outer: Int32, pattern: Int32, text: Int32)?
    for attribute in gift.attributes {
        switch attribute {
        case let .model(_, file, _, _):
            fileId = file.fileId.id
        case let .pattern(_, file, _):
            patternFileId = file.fileId.id
        case let .backdrop(_, _, innerColor, outerColor, patternColor, textColor, _):
            colors = (inner: innerColor, outer: outerColor, pattern: patternColor, text: textColor)
        case .originalInfo:
            break
        }
    }
    guard let fileId, let patternFileId, let colors else {
        return nil
    }
    return PeerEmojiStatus(content: .starGift(id: gift.id, fileId: fileId, title: "\(gift.title) #\(gift.number)", slug: gift.slug, patternFileId: patternFileId, innerColor: colors.inner, outerColor: colors.outer, patternColor: colors.pattern, textColor: colors.text), expirationDate: nil)
}

/// Puts the collectible next to the name of a profile on this device, or takes it off when `gift` is nil.
public func flashgramWearGift(_ gift: StarGift.UniqueGift?, peerId: PeerId, title: String) -> Bool {
    let emojiStatus = gift.flatMap { flashgramEmojiStatus($0) }
    if gift != nil && emojiStatus == nil {
        return false
    }
    flashgramUpdateLocalProfile(peerId, { profile in
        var profile = profile
        if !title.isEmpty {
            profile.title = title
        }
        profile.emojiStatus = emojiStatus
        if emojiStatus != nil {
            profile.hidesEmojiStatus = nil
        }
        return profile
    })
    return true
}

/// A real gift of the account that is not shown on this device.
public struct FlashgramHiddenGift: Codable, Equatable {
    public var accountId: Int64
    public var key: String
    public var title: String

    public init(accountPeerId: PeerId, key: String, title: String) {
        self.accountId = accountPeerId.toInt64()
        self.key = key
        self.title = title
    }
}

private let flashgramHiddenGifts = FlashgramStore<[FlashgramHiddenGift]>(name: "hidden", empty: [])

public func flashgramLoadHiddenGifts(accountPeerId: PeerId) -> [FlashgramHiddenGift] {
    let accountId = accountPeerId.toInt64()
    return flashgramHiddenGifts.get().filter { $0.accountId == accountId }
}

public func flashgramHideGifts(_ gifts: [FlashgramHiddenGift]) {
    flashgramHiddenGifts.update { current in
        return current + gifts.filter { !current.contains($0) }
    }
}

public func flashgramUnhideGifts(accountPeerId: PeerId, keys: [String]) {
    let accountId = accountPeerId.toInt64()
    flashgramHiddenGifts.update { current in
        return current.filter { $0.accountId != accountId || !keys.contains($0.key) }
    }
}

/// What tells a real gift of the account from its other gifts; nil for a gift of this device.
public func flashgramGiftKey(_ gift: ProfileGiftsContext.State.StarGift) -> String? {
    switch gift.reference {
    case let .message(messageId):
        return "message:\(messageId.peerId.toInt64()):\(messageId.id)"
    case let .peer(peerId, id):
        return "peer:\(peerId.toInt64()):\(id)"
    case let .slug(slug):
        return "slug:\(slug)"
    case nil:
        return nil
    }
}

private func flashgramHidesRealGiftsKey(_ accountPeerId: PeerId) -> String {
    return "flashgram.hideRealGifts.\(accountPeerId.toInt64())"
}

public func flashgramHidesRealGifts(accountPeerId: PeerId) -> Bool {
    return UserDefaults.standard.bool(forKey: flashgramHidesRealGiftsKey(accountPeerId))
}

public func flashgramSetHidesRealGifts(accountPeerId: PeerId, value: Bool) {
    UserDefaults.standard.set(value, forKey: flashgramHidesRealGiftsKey(accountPeerId))
    flashgramLocalDataPipe.putNext(Void())
}

/// The account's own real gifts without those hidden on this device.
func flashgramVisibleGifts(_ gifts: [ProfileGiftsContext.State.StarGift], accountPeerId: PeerId) -> [ProfileGiftsContext.State.StarGift] {
    let hidden = Set(flashgramLoadHiddenGifts(accountPeerId: accountPeerId).map { $0.key })
    if hidden.isEmpty {
        return gifts
    }
    return gifts.filter { gift in
        guard let key = flashgramGiftKey(gift) else {
            return true
        }
        return !hidden.contains(key)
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

/// The gifts of an operation that have not come yet do not come, and their part of its price returns.
public func flashgramStopSeries(accountPeerId: PeerId, operationId: String) {
    let waiting = flashgramLoadScheduledGifts(accountPeerId: accountPeerId).filter { $0.operationId == operationId }.count
    if waiting == 0 {
        return
    }
    flashgramScheduledGifts.update { current in
        return current.filter { $0.operationId != operationId }
    }
    guard let operation = flashgramLoadOperations(accountPeerId: accountPeerId).first(where: { $0.uid == operationId }), operation.amount != 0 else {
        return
    }
    let returned = -operation.amount / Int64(operation.giftUids.count + waiting) * Int64(waiting)
    let isGram = operation.kind == .gram
    if let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: isGram) {
        flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: isGram, value: max(0, balance + returned))
    }
    flashgramUpdateOperation(uid: operationId, { current in
        var current = current
        current.amount += returned
        return current
    })
}

public func flashgramUpdateScheduledGift(uid: String, _ f: (FlashgramGiftDelivery) -> FlashgramGiftDelivery) {
    flashgramScheduledGifts.update { current in
        return current.map { $0.uid == uid ? f($0) : $0 }
    }
}

/// Puts the card of a gift into the chat: a local message of this device.
private func flashgramAddGiftCard(transaction: Transaction, accountPeerId: PeerId, gift: StarGift, senderPeerId: PeerId?, recipientPeerId: PeerId, text: String?, date: Int32) -> MessageId? {
    let isIncoming = recipientPeerId == accountPeerId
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
    // A channel gets gifts into its profile, not into its chat.
    guard chatPeerId.namespace == Namespaces.Peer.CloudUser, transaction.getPeer(chatPeerId) != nil else {
        return nil
    }
    let actionType: TelegramMediaActionType
    switch gift {
    case .generic:
        actionType = .starGift(gift: gift, convertStars: nil, text: text, entities: nil, nameHidden: false, savedToProfile: false, converted: false, upgraded: false, canUpgrade: false, upgradeStars: nil, isRefunded: false, isPrepaidUpgrade: false, upgradeMessageId: nil, peerId: nil, senderId: authorPeerId, savedId: nil, prepaidUpgradeHash: nil, giftMessageId: nil, upgradeSeparate: false, isAuctionAcquired: false, toPeerId: recipientPeerId, number: nil)
    case .unique:
        actionType = .starGiftUnique(gift: gift, isUpgrade: false, isTransferred: false, savedToProfile: false, canExportDate: nil, transferStars: nil, isRefunded: false, isPrepaidUpgrade: false, peerId: nil, senderId: authorPeerId, savedId: nil, resaleAmount: nil, canTransferDate: nil, canResaleDate: nil, dropOriginalDetailsStars: nil, assigned: false, fromOffer: false, canCraftAt: nil, isCrafted: false, text: text, entities: nil, nameHidden: false)
    }
    let messageId = generateEphemeralLocalMessageId(peerId: chatPeerId, transaction: transaction, namespace: Namespaces.Message.Local)
    let isFromOther = authorPeerId != accountPeerId
    let storeMessage = StoreMessage(id: messageId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: date, flags: isFromOther ? [.Incoming] : [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: authorPeerId, text: "", attributes: [], media: [TelegramMediaAction(action: actionType)])
    let _ = transaction.addMessages([storeMessage], location: .Random)
    return messageId
}

/// Puts the gifts into the local profiles of their recipients and their cards into the chats. The cards are local
/// messages of this device; nothing is bought, paid or sent.
func flashgramDeliverGifts(postbox: Postbox, accountPeerId: PeerId, deliveries: [FlashgramGiftDelivery]) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> [MessageId?] in
        return deliveries.map { delivery in
            return flashgramAddGiftCard(transaction: transaction, accountPeerId: accountPeerId, gift: delivery.gift, senderPeerId: delivery.senderId.flatMap { PeerId($0) }, recipientPeerId: PeerId(delivery.recipientId), text: delivery.text, date: delivery.date)
        }
    }
    |> map { messageIds -> Void in
        var operationIds: [String] = []
        for delivery in deliveries where !operationIds.contains(delivery.operationId) {
            operationIds.append(delivery.operationId)
        }
        for operationId in operationIds {
            let items = zip(deliveries, messageIds).filter { $0.0.operationId == operationId }
            // The last one is on top.
            let gifts = items.reversed().map { item -> FlashgramProfileGift in
                let delivery = item.0
                let recipientPeerId = PeerId(delivery.recipientId)
                return FlashgramProfileGift(accountPeerId: accountPeerId, ownerPeerId: recipientPeerId, gift: delivery.gift, date: delivery.date, senderPeerId: recipientPeerId == accountPeerId ? delivery.senderId.flatMap { PeerId($0) } : accountPeerId, text: delivery.text)
            }
            let giftUids = flashgramAppendProfileGifts(gifts)
            flashgramRecordGifts(operationId: operationId, accountPeerId: accountPeerId, title: items[0].0.title, date: items[0].0.date, giftUids: giftUids, messageIds: items.compactMap { $0.1 })
        }
        return Void()
    }
}

public func flashgramDeliverGifts(account: Account, deliveries: [FlashgramGiftDelivery]) -> Signal<Void, NoError> {
    return flashgramDeliverGifts(postbox: account.postbox, accountPeerId: account.peerId, deliveries: deliveries)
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
        return flashgramDeliverGifts(postbox: postbox, accountPeerId: accountPeerId, deliveries: due).start(completed: {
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
    /// Whom a transfer was made to or came from: a person or a wallet address.
    public var peerId: Int64?
    public var address: String?
    public var comment: String?
    /// The real gifts the operation hid.
    public var hiddenGiftKeys: [String]?
    /// Whose Premium badge the operation turned on.
    public var premiumPeerId: Int64?

    public init(uid: String = UUID().uuidString, accountPeerId: PeerId, kind: Kind, amount: Int64, title: String, date: Int32, giftUids: [String] = [], messageIds: [EngineMessage.Id] = [], removedGifts: [FlashgramProfileGift] = [], peerId: PeerId? = nil, address: String? = nil, comment: String? = nil, hiddenGiftKeys: [String]? = nil, premiumPeerId: PeerId? = nil) {
        self.uid = uid
        self.accountId = accountPeerId.toInt64()
        self.kind = kind
        self.amount = amount
        self.title = title
        self.date = date
        self.giftUids = giftUids
        self.messageIds = messageIds
        self.removedGifts = removedGifts
        self.peerId = peerId?.toInt64()
        self.address = address
        self.comment = comment
        self.hiddenGiftKeys = hiddenGiftKeys
        self.premiumPeerId = premiumPeerId?.toInt64()
    }
}

private let flashgramOperations = FlashgramStore<[FlashgramOperation]>(name: "operations", empty: [])

private func flashgramOperationOrderKey(_ accountPeerId: PeerId) -> String {
    return "flashgram.operationOrder.\(accountPeerId.toInt64())"
}

/// The newest first, or in the user's own order with those added after it on top.
public func flashgramLoadOperations(accountPeerId: PeerId) -> [FlashgramOperation] {
    let accountId = accountPeerId.toInt64()
    let operations = flashgramOperations.get().filter { $0.accountId == accountId }.sorted(by: { $0.date > $1.date })
    guard let order = UserDefaults.standard.stringArray(forKey: flashgramOperationOrderKey(accountPeerId)) else {
        return operations
    }
    var places: [String: Int] = [:]
    for (index, uid) in order.enumerated() {
        places[uid] = index
    }
    let ordered = operations.filter { places[$0.uid] != nil }.sorted(by: { (places[$0.uid] ?? 0) < (places[$1.uid] ?? 0) })
    return operations.filter { places[$0.uid] == nil } + ordered
}

public func flashgramHasOperationOrder(accountPeerId: PeerId) -> Bool {
    return UserDefaults.standard.stringArray(forKey: flashgramOperationOrderKey(accountPeerId)) != nil
}

/// Puts the operations in the given order into the places they take in the history; nil returns the order by date.
public func flashgramOrderOperations(accountPeerId: PeerId, uids: [String]?) {
    if let uids {
        var order = flashgramLoadOperations(accountPeerId: accountPeerId).map { $0.uid }
        let places = order.indices.filter { uids.contains(order[$0]) }
        let known = uids.filter { order.contains($0) }
        guard known.count == places.count else {
            return
        }
        for (place, uid) in zip(places, known) {
            order[place] = uid
        }
        UserDefaults.standard.set(order, forKey: flashgramOperationOrderKey(accountPeerId))
    } else {
        UserDefaults.standard.removeObject(forKey: flashgramOperationOrderKey(accountPeerId))
    }
    flashgramLocalDataPipe.putNext(Void())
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

private func flashgramBalanceKey(accountId: Int64, ton: Bool) -> String {
    return (ton ? "flashgram.localGramNano" : "flashgram.localStars") + ".\(accountId)"
}

/// The balance shown instead of the real one, nil for the real one. GRAM is in nanotons, as the server sends it.
public func flashgramLocalBalance(accountPeerId: PeerId, ton: Bool) -> Int64? {
    guard let value = UserDefaults.standard.object(forKey: flashgramBalanceKey(accountId: accountPeerId.toInt64(), ton: ton)) as? NSNumber, value.int64Value >= 0 else {
        return nil
    }
    return value.int64Value
}

public func flashgramSetLocalBalance(accountPeerId: PeerId, ton: Bool, value: Int64?) {
    let key = flashgramBalanceKey(accountId: accountPeerId.toInt64(), ton: ton)
    if let value {
        UserDefaults.standard.set(NSNumber(value: value), forKey: key)
    } else {
        UserDefaults.standard.removeObject(forKey: key)
    }
    flashgramLocalDataPipe.putNext(Void())
}

/// The GRAM balance the wallet shows, nil for the real one.
public func flashgramDisplayedGramBalance(accountPeerId: PeerId) -> Int64? {
    guard flashgramLocalGiftsEnabled() else {
        return nil
    }
    return flashgramLocalBalance(accountPeerId: accountPeerId, ton: true)
}

/// The operations that changed a balance shown instead of the real one, the newest first.
public func flashgramBalanceOperations(accountPeerId: PeerId, ton: Bool) -> [FlashgramOperation] {
    guard flashgramLocalGiftsEnabled(), flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) != nil else {
        return []
    }
    return flashgramLoadOperations(accountPeerId: accountPeerId).filter { operation in
        return operation.amount != 0 && (operation.kind == .gram) == ton
    }.sorted(by: { $0.date > $1.date })
}

/// How much GRAM has come to the balance of this device in all, nil when the real one is shown.
public func flashgramGramProceeds(accountPeerId: PeerId) -> Int64? {
    guard let balance = flashgramDisplayedGramBalance(accountPeerId: accountPeerId) else {
        return nil
    }
    let incoming = flashgramBalanceOperations(accountPeerId: accountPeerId, ton: true).reduce(Int64(0)) { result, operation in
        return operation.amount > 0 ? result.addingReportingOverflow(operation.amount).partialValue : result
    }
    return max(balance, incoming)
}

/// A list of the server, the newest first, with the entries of this device in their places. Entries of this device that
/// are already in the list are replaced.
func flashgramMergedHistory<T>(_ items: [T], with localItems: [T], isLocal: (T) -> Bool, date: (T) -> Int32) -> [T] {
    var result: [T] = []
    var index = 0
    for item in items where !isLocal(item) {
        while index < localItems.count, date(localItems[index]) >= date(item) {
            result.append(localItems[index])
            index += 1
        }
        result.append(item)
    }
    result.append(contentsOf: localItems[index...])
    return result
}

/// Changes who gave the gifts of an operation, to whom, when and with what words. Their cards move with them.
public func flashgramChangeGifts(account: Account, operation: FlashgramOperation, senderPeerId: PeerId?, recipientPeerId: PeerId, date: Int32, text: String?) -> Signal<Void, NoError> {
    let postbox = account.postbox
    let accountPeerId = account.peerId
    let uids = Set(operation.giftUids)
    // The gifts of one operation can come one after another; they keep the time between them.
    let firstDate = flashgramProfileGifts.get().filter { uids.contains($0.uid) }.map { $0.date }.min() ?? operation.date
    let senderId = recipientPeerId == accountPeerId ? senderPeerId?.toInt64() : accountPeerId.toInt64()
    flashgramProfileGifts.update { current in
        return current.map { gift in
            guard uids.contains(gift.uid) else {
                return gift
            }
            var gift = gift
            if case let .unique(unique) = gift.gift, case .peerId = unique.owner, gift.ownerId != recipientPeerId.toInt64() {
                gift.gift = .unique(flashgramLocalCopy(of: unique, ownerPeerId: recipientPeerId))
            }
            gift.ownerId = recipientPeerId.toInt64()
            gift.senderId = senderId
            gift.date = Int32(clamping: Int64(date) + Int64(gift.date) - Int64(firstDate))
            gift.text = text
            return gift
        }
    }
    let changed = flashgramProfileGifts.get().filter { uids.contains($0.uid) }
    let removeCards: Signal<Void, NoError>
    if operation.messageIds.isEmpty {
        removeCards = .single(Void())
    } else {
        removeCards = postbox.transaction { transaction -> Void in
            transaction.deleteMessages(operation.messageIds, forEachMedia: nil)
        }
    }
    return removeCards
    |> mapToSignal { _ -> Signal<[MessageId?], NoError> in
        return postbox.transaction { transaction -> [MessageId?] in
            return changed.map { gift in
                return flashgramAddGiftCard(transaction: transaction, accountPeerId: accountPeerId, gift: gift.gift, senderPeerId: senderPeerId, recipientPeerId: recipientPeerId, text: text, date: gift.date)
            }
        }
    }
    |> map { messageIds -> Void in
        flashgramUpdateOperation(uid: operation.uid, { current in
            var current = current
            current.messageIds = messageIds.compactMap { $0 }
            current.date = date
            return current
        })
        return Void()
    }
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
        let accountPeerId = PeerId(operation.accountId)
        if let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: isGram) {
            flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: isGram, value: max(0, balance - operation.amount))
        }
    }
    if let hiddenGiftKeys = operation.hiddenGiftKeys, !hiddenGiftKeys.isEmpty {
        flashgramUnhideGifts(accountPeerId: PeerId(operation.accountId), keys: hiddenGiftKeys)
    }
    if let premiumPeerId = operation.premiumPeerId {
        flashgramUpdateLocalProfile(PeerId(premiumPeerId), { profile in
            var profile = profile
            profile.premiumBadge = false
            return profile
        })
    }
    flashgramRemoveOperation(uid: operation.uid)
    if operation.messageIds.isEmpty {
        return .single(Void())
    }
    return postbox.transaction { transaction -> Void in
        transaction.deleteMessages(operation.messageIds, forEachMedia: nil)
    }
}

// MARK: - Wallet card

private struct FlashgramWalletCard: Codable {
    var address: String?
    /// The local collectibles on the card, as the wallet module encodes them.
    var stickers: Data?
    /// The same ones as the card in the profile shows them, and the one that colours it.
    var profileStickers: [WalletCard.Sticker]?
    var backgroundNft: WalletNftItem?
}

/// The address of a local collectible in the wallet starts with this, its uid follows.
public let flashgramWalletPrefix: String = "flashgram:"

/// How many collectibles fit on the card.
private let flashgramWalletCardLimit: Int = 10

private let flashgramWalletCards = FlashgramStore<[String: FlashgramWalletCard]>(name: "wallet", empty: [:])

/// The address set instead of the real one, whether it is shown now or not.
public func flashgramStoredWalletAddress(accountPeerId: PeerId) -> String? {
    return flashgramWalletCards.get()["\(accountPeerId.toInt64())"]?.address
}

/// The address the wallet card and its QR code show instead of the real one.
public func flashgramWalletAddress(accountPeerId: PeerId) -> String? {
    return flashgramLocalGiftsEnabled() ? flashgramStoredWalletAddress(accountPeerId: accountPeerId) : nil
}

public func flashgramSetWalletAddress(accountPeerId: PeerId, address: String?) {
    flashgramWalletCards.update { cards in
        var cards = cards
        cards["\(accountPeerId.toInt64())", default: FlashgramWalletCard()].address = address
        return cards
    }
}

public func flashgramWalletStickers(accountPeerId: PeerId) -> Data? {
    return flashgramWalletCards.get()["\(accountPeerId.toInt64())"]?.stickers
}

public func flashgramSetWalletStickers(accountPeerId: PeerId, stickers: Data?, profileStickers: [WalletCard.Sticker], backgroundNft: WalletNftItem?) {
    flashgramWalletCards.update { cards in
        var cards = cards
        var card = cards["\(accountPeerId.toInt64())"] ?? FlashgramWalletCard()
        card.stickers = stickers
        card.profileStickers = profileStickers.isEmpty ? nil : profileStickers
        card.backgroundNft = backgroundNft
        cards["\(accountPeerId.toInt64())"] = card
        return cards
    }
}

/// The card in the own profile: with the balance, the address and the collectibles of this device. It can be given a
/// card that it has already returned.
public func flashgramDisplayedWalletCard(_ card: WalletCard?, peerId: PeerId) -> WalletCard? {
    let accountId = peerId.toInt64()
    guard flashgramLocalGiftsEnabled(), flashgramCurrentAccount.with({ $0 }) == accountId else {
        return card
    }
    let stored = flashgramWalletCards.get()["\(accountId)"]
    let balance = flashgramLocalBalance(accountPeerId: peerId, ton: true)
    let isOwned: (WalletNftItem) -> Bool = { nft in
        // A gift that was sold, given away or hidden is off the card.
        guard let gift = flashgramProfileGift(uid: String(nft.address.dropFirst(flashgramWalletPrefix.count))) else {
            return false
        }
        return gift.accountId == accountId && gift.ownerId == accountId && !gift.isHidden
    }
    let stickers = (stored?.profileStickers ?? []).filter { isOwned($0.nft) }
    guard card != nil || balance != nil else {
        return nil
    }
    if balance == nil && stored?.address == nil && stickers.isEmpty {
        return card
    }
    let realStickers = (card?.stickers ?? []).filter { !$0.nft.address.hasPrefix(flashgramWalletPrefix) }
    var backgroundNft = card?.backgroundNft
    if let localNft = stored?.backgroundNft, isOwned(localNft) {
        backgroundNft = localNft
    }
    return WalletCard(
        address: stored?.address ?? card?.address ?? "",
        balance: balance ?? card?.balance ?? 0,
        stickers: Array((realStickers + stickers).suffix(flashgramWalletCardLimit)),
        backgroundNft: backgroundNft
    )
}

// MARK: - Drafts

// What the previews of the Premium features keep: names of the fields and their texts. Telegram does not get them.
private let flashgramDrafts = FlashgramStore<[String: [String: String]]>(name: "drafts", empty: [:])

public func flashgramDraft(accountPeerId: PeerId, _ key: String) -> String? {
    return flashgramDrafts.get()["\(accountPeerId.toInt64())"]?[key]
}

public func flashgramSetDraft(accountPeerId: PeerId, _ key: String, _ value: String?) {
    flashgramDrafts.update { drafts in
        var drafts = drafts
        drafts["\(accountPeerId.toInt64())", default: [:]][key] = value
        return drafts
    }
}

/// Entries the user adds to a list, such as quick replies; each is a name and a text.
public struct FlashgramDraftEntry: Codable, Equatable {
    public var name: String
    public var text: String

    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }
}

public func flashgramDraftEntries(accountPeerId: PeerId, _ key: String) -> [FlashgramDraftEntry] {
    guard let data = flashgramDraft(accountPeerId: accountPeerId, key)?.data(using: .utf8) else {
        return []
    }
    return (try? JSONDecoder().decode([FlashgramDraftEntry].self, from: data)) ?? []
}

public func flashgramSetDraftEntries(accountPeerId: PeerId, _ key: String, _ entries: [FlashgramDraftEntry]) {
    let data = entries.isEmpty ? nil : try? JSONEncoder().encode(entries)
    flashgramSetDraft(accountPeerId: accountPeerId, key, data.flatMap { String(data: $0, encoding: .utf8) })
}

/// Whether the chat list shows the coloured tags of the folders without Premium.
public func flashgramShowsFolderTags(accountPeerId: PeerId) -> Bool {
    return flashgramDraft(accountPeerId: accountPeerId, "folderTags") != nil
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
    return flashgramAccountKey("\(id.peerId.toInt64()):\(id.namespace):\(id.id)")
}

public func flashgramPostStats(_ id: EngineMessage.Id) -> FlashgramPostStats? {
    let posts = flashgramPosts.get()
    if posts.isEmpty {
        return nil
    }
    return posts[flashgramPostKey(id)]
}

/// The posts whose counters were changed, the newest first.
public func flashgramChangedPosts(peerId: PeerId? = nil) -> [EngineMessage.Id] {
    let prefix = flashgramAccountKey("")
    return flashgramPosts.get().keys.compactMap { key -> EngineMessage.Id? in
        guard key.hasPrefix(prefix) else {
            return nil
        }
        let parts = key.dropFirst(prefix.count).components(separatedBy: ":")
        guard parts.count == 3, let postPeerId = Int64(parts[0]), let namespace = Int32(parts[1]), let id = Int32(parts[2]) else {
            return nil
        }
        return EngineMessage.Id(peerId: PeerId(postPeerId), namespace: namespace, id: id)
    }.filter { peerId == nil || $0.peerId == peerId }.sorted(by: { $0.peerId == $1.peerId ? $0.id > $1.id : $0.peerId < $1.peerId })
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
    let prefix = "\(accountId):"
    flashgramProfiles.update { $0.filter { !$0.key.hasPrefix(prefix) } }
    flashgramPosts.update { $0.filter { !$0.key.hasPrefix(prefix) } }
    flashgramProfileGifts.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramScheduledGifts.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramOperations.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramHiddenGifts.update { current in
        return current.filter { $0.accountId != accountId }
    }
    flashgramWalletCards.update { $0.filter { $0.key != "\(accountId)" } }
    flashgramDrafts.update { $0.filter { $0.key != "\(accountId)" } }
    UserDefaults.standard.removeObject(forKey: flashgramHidesRealGiftsKey(accountPeerId))
    UserDefaults.standard.removeObject(forKey: flashgramOperationOrderKey(accountPeerId))
    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: false, value: nil)
    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: true, value: nil)
}
