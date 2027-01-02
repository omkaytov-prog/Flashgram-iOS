import Foundation
import Postbox
import SwiftSignalKit
public struct Namespaces {
    public struct Message { public static let Cloud: Int32 = 0; public static let Local: Int32 = 1 }
    public struct Peer { public static let CloudUser = PeerId.Namespace._internalFromInt32Value(0); public static let CloudChannel = PeerId.Namespace._internalFromInt32Value(2) }
}
public struct StringStub {}
public final class MessageTextEntity: Codable, Equatable { public static func ==(a: MessageTextEntity, b: MessageTextEntity) -> Bool { return true } }
public struct StickerPackReference {}
public struct StickerMaskCoords {}
public enum TelegramMediaFileAttribute { case FileName(fileName: String); case Sticker(displayText: String, packReference: StickerPackReference?, maskData: StickerMaskCoords?); case CustomEmoji(isPremium: Bool, isSingleColor: Bool, alt: String, packReference: StickerPackReference?) }
public final class TelegramMediaFile: Media, Codable, Equatable { public let fileId: MediaId; public init(fileId: MediaId) { self.fileId = fileId }; public var attributes: [TelegramMediaFileAttribute] { return [] }; public static func ==(a: TelegramMediaFile, b: TelegramMediaFile) -> Bool { return true } }
public struct StarsAmount: Equatable, Codable { public var value: Int64; public var nanos: Int32; public init(value: Int64, nanos: Int32) { self.value = value; self.nanos = nanos } }
public struct CurrencyAmount: Equatable, Codable { public enum Currency: Int32, Codable { case stars = 0; case ton = 1 }; public var amount: StarsAmount; public var currency: Currency; public init(amount: StarsAmount, currency: Currency) { self.amount = amount; self.currency = currency } }
public struct PeerCollectibleColor: Equatable, Codable {}
public enum StarGift: Equatable, Codable {
    public struct Gift: Equatable, Codable { public let id: Int64; public let title: String?; public let file: TelegramMediaFile; public let price: Int64; public var upgradeStars: Int64? { return 25 }; public init(id: Int64, title: String?, file: TelegramMediaFile, price: Int64) { self.id = id; self.title = title; self.file = file; self.price = price } }
    public struct UniqueGift: Equatable, Codable {
        public struct Flags: OptionSet, Codable { public var rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }; public static let isOnchainSale = Flags(rawValue: 4); public static let isFixedSale = Flags(rawValue: 8) }
        public var flags: Flags = []; public var resellForTonOnly: Bool = false
        private func changed(_ r: [CurrencyAmount]?, _ o: Bool, _ f: Flags) -> UniqueGift { return UniqueGift(id: id, giftId: giftId, title: title, number: number, slug: slug, owner: owner, attributes: attributes, availability: availability, giftAddress: nil, resellAmounts: r, resellForTonOnly: o, releasedBy: releasedBy, valueAmount: valueAmount, valueCurrency: valueCurrency, valueUsdAmount: valueUsdAmount, flags: f, themePeerId: nil, peerColor: peerColor, hostPeerId: nil, minOfferStars: nil, craftChancePermille: nil) }
        public func withResellAmounts(_ r: [CurrencyAmount]?) -> UniqueGift { return changed(r, resellForTonOnly, flags) }
        public func withResellForTonOnly(_ o: Bool) -> UniqueGift { return changed(resellAmounts, o, flags) }
        public func withFlags(_ f: Flags) -> UniqueGift { return changed(resellAmounts, resellForTonOnly, f) }
        public enum Attribute: Equatable, Codable {
            public enum AttributeType { case model; case pattern; case backdrop; case originalInfo }
            public enum Rarity: Equatable, Codable { case permille(Int32); case rare; case epic; case legendary; case uncommon }
            case model(name: String, file: TelegramMediaFile, rarity: Rarity, crafted: Bool)
            case pattern(name: String, file: TelegramMediaFile, rarity: Rarity)
            case backdrop(name: String, id: Int32, innerColor: Int32, outerColor: Int32, patternColor: Int32, textColor: Int32, rarity: Rarity)
            case originalInfo(senderPeerId: EnginePeer.Id?, recipientPeerId: EnginePeer.Id, date: Int32, text: String?, entities: [MessageTextEntity]?)
            public var attributeType: AttributeType { switch self { case .model: return .model; case .pattern: return .pattern; case .backdrop: return .backdrop; case .originalInfo: return .originalInfo } }
        }
        public enum Owner: Equatable, Codable { case peerId(EnginePeer.Id); case name(String); case address(String) }
        public struct Availability: Equatable, Codable { public let issued: Int32; public let total: Int32; public init(issued: Int32, total: Int32) { self.issued = issued; self.total = total } }
        public let id: Int64; public let giftId: Int64; public let title: String; public let number: Int32; public let slug: String; public let owner: Owner?; public let attributes: [Attribute]; public let availability: Availability
        public let releasedBy: EnginePeer.Id?; public let valueAmount: Int64?; public let valueCurrency: String?; public let valueUsdAmount: Int64?; public let resellAmounts: [CurrencyAmount]?; public let peerColor: PeerCollectibleColor?
        public init(id: Int64, giftId: Int64, title: String, number: Int32, slug: String, owner: Owner?, attributes: [Attribute], availability: Availability, giftAddress: String?, resellAmounts: [CurrencyAmount]?, resellForTonOnly: Bool, releasedBy: EnginePeer.Id?, valueAmount: Int64?, valueCurrency: String?, valueUsdAmount: Int64?, flags: Flags, themePeerId: EnginePeer.Id?, peerColor: PeerCollectibleColor?, hostPeerId: EnginePeer.Id?, minOfferStars: Int64?, minOfferNanotons: Int64? = nil, feeBps: Int32? = nil, craftChancePermille: Int32?) { self.id = id; self.flags = flags; self.resellForTonOnly = resellForTonOnly; self.resellAmounts = resellAmounts; self.giftId = giftId; self.title = title; self.number = number; self.slug = slug; self.owner = owner; self.attributes = attributes; self.availability = availability; self.releasedBy = releasedBy; self.valueAmount = valueAmount; self.valueCurrency = valueCurrency; self.valueUsdAmount = valueUsdAmount; self.peerColor = peerColor }
    }
    case generic(StarGift.Gift)
    case unique(StarGift.UniqueGift)
}
public enum StarGiftReference: Equatable, Hashable, Codable { case message(messageId: EngineMessage.Id); case peer(peerId: EnginePeer.Id, id: Int64); case slug(slug: String) }
public struct EngineMessage { public typealias Id = MessageId }
public final class ProfileGiftsContext {
    public struct Filters: OptionSet {
        public var rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }
        public static let unlimited = Filters(rawValue: 1 << 0); public static let unique = Filters(rawValue: 1 << 3); public static let displayed = Filters(rawValue: 1 << 4); public static let peerColor = Filters(rawValue: 1 << 6); public static let onTonSale = Filters(rawValue: 1 << 7)
        public static var All: Filters { return [.unlimited] }
    }
    public enum Sorting: Equatable { case date; case value }
    public struct State: Equatable {
        public struct StarGift: Equatable, Codable {
            public let gift: TelegramCore.StarGift; public let reference: StarGiftReference?; public let date: Int32; public let text: String?
            public init(gift: TelegramCore.StarGift, reference: StarGiftReference?, fromPeer: EnginePeer?, date: Int32, text: String?, entities: [MessageTextEntity]?, nameHidden: Bool, savedToProfile: Bool, pinnedToTop: Bool, convertStars: Int64?, canUpgrade: Bool, canExportDate: Int32?, upgradeStars: Int64?, transferStars: Int64?, canTransferDate: Int32?, canResaleDate: Int32?, collectionIds: [Int32]?, prepaidUpgradeHash: String?, upgradeSeparate: Bool, dropOriginalDetailsStars: Int64?, number: Int32?, isRefunded: Bool, canCraftAt: Int32?) { fatalError() }
        }
        public enum DataState: Equatable { case loading; case ready(canLoadMore: Bool, nextOffset: String?) }
        public var gifts: [ProfileGiftsContext.State.StarGift]; public var count: Int32?; public var dataState: ProfileGiftsContext.State.DataState
    }
    public var state: Signal<ProfileGiftsContext.State, NoError> { fatalError() }
    public init(account: Account, peerId: EnginePeer.Id, collectionId: Int32? = nil, sorting: ProfileGiftsContext.Sorting = .date, filter: ProfileGiftsContext.Filters = .All, limit: Int32 = 36) {}
    public func loadMore() {}
}
public enum PeerNameColor: Hashable { case red; case other(Int32); public init(rawValue: Int32) { self = .red }; public var rawValue: Int32 { return 0 } }
public enum PeerColor: Equatable { case preset(PeerNameColor); case collectible(PeerCollectibleColor) }
public struct PeerEmojiStatus: Equatable, Codable {
    public enum Content: Equatable, Codable { case emoji(fileId: Int64); case starGift(id: Int64, fileId: Int64, title: String, slug: String, patternFileId: Int64, innerColor: Int32, outerColor: Int32, patternColor: Int32, textColor: Int32) }
    public var content: Content; public var expirationDate: Int32?
    public init(content: Content, expirationDate: Int32?) { self.content = content; self.expirationDate = expirationDate }
}
public final class TelegramBusinessHours: Equatable, Codable {
    public struct WorkingTimeInterval: Equatable, Codable { public let startMinute: Int; public let endMinute: Int; public init(startMinute: Int, endMinute: Int) { self.startMinute = startMinute; self.endMinute = endMinute } }
    public init(timezoneId: String, weeklyTimeIntervals: [WorkingTimeInterval]) {}
    public static func ==(lhs: TelegramBusinessHours, rhs: TelegramBusinessHours) -> Bool { return true }
}
public final class TelegramBusinessLocation: Equatable, Codable {
    public struct Coordinates: Equatable, Codable {}
    public init(address: String, coordinates: Coordinates?) {}
    public static func ==(lhs: TelegramBusinessLocation, rhs: TelegramBusinessLocation) -> Bool { return true }
}
public final class TelegramStarPendingRating { public init(rating: TelegramStarRating, timestamp: Int32) {} }
public enum ChatListFilter { case allChats }
public struct ChatFolderTitle { public init(text: String, entities: [MessageTextEntity], enableAnimations: Bool) {} }
public final class TelegramCollectibleItemInfo { public enum Subject: Equatable { case username(String); case phoneNumber(String) }
    public let purchaseDate: Int32; public let currencyAmount: Int64; public let cryptoCurrencyAmount: Int64
    public init(subject: Subject, purchaseDate: Int32, currency: String, currencyAmount: Int64, cryptoCurrency: String, cryptoCurrencyAmount: Int64, url: String) { self.purchaseDate = purchaseDate; self.currencyAmount = currencyAmount; self.cryptoCurrencyAmount = cryptoCurrencyAmount } }
public struct StatsPercentValue {}; public struct PrepaidGiveaway {}
public struct ChannelBoostStatus { public let level: Int; public let boosts: Int; public let giftBoosts: Int?; public let currentLevelBoosts: Int; public let nextLevelBoosts: Int?; public let premiumAudience: StatsPercentValue?; public let url: String; public let prepaidGiveaways: [PrepaidGiveaway]; public let boostedByMe: Bool
    public init(level: Int, boosts: Int, giftBoosts: Int?, currentLevelBoosts: Int, nextLevelBoosts: Int?, premiumAudience: StatsPercentValue?, url: String, prepaidGiveaways: [PrepaidGiveaway], boostedByMe: Bool) { self.level = level; self.boosts = boosts; self.giftBoosts = giftBoosts; self.currentLevelBoosts = currentLevelBoosts; self.nextLevelBoosts = nextLevelBoosts; self.premiumAudience = premiumAudience; self.url = url; self.prepaidGiveaways = prepaidGiveaways; self.boostedByMe = boostedByMe } }
public final class TelegramStarRating { public init(level: Int32, currentLevelStars: Int64, stars: Int64, nextLevelStars: Int64?) {} }
public final class CachedUserData: CachedPeerData {
    public func withUpdatedBusinessHours(_ businessHours: TelegramBusinessHours?) -> CachedUserData { return self }
    public func withUpdatedBusinessLocation(_ businessLocation: TelegramBusinessLocation?) -> CachedUserData { return self }
    public func withUpdatedPendingStarRating(_ pendingStarRating: TelegramStarPendingRating?) -> CachedUserData { return self }
    public func withUpdatedStarRating(_ starRating: TelegramStarRating?) -> CachedUserData { return self }
    public var walletCard: WalletCard? { return nil }
    public func withUpdatedWalletCard(_ walletCard: WalletCard?) -> CachedUserData { return self }
}
public struct MediaArea { public struct Coordinates: Codable, Equatable, Sendable { public init() {} } }
public struct WalletNftItem: Codable, Equatable, @unchecked Sendable { public let address: String; public init(address: String) { self.address = address } }
public struct WalletCard: Codable, Equatable, Sendable {
    public struct Sticker: Codable, Equatable, Sendable { public let coordinates: MediaArea.Coordinates; public let nft: WalletNftItem; public init(coordinates: MediaArea.Coordinates, nft: WalletNftItem) { self.coordinates = coordinates; self.nft = nft } }
    public let address: String; public let balance: Int64; public let stickers: [Sticker]; public let backgroundNft: WalletNftItem?
    public init(address: String, balance: Int64, stickers: [Sticker], backgroundNft: WalletNftItem? = nil) { self.address = address; self.balance = balance; self.stickers = stickers; self.backgroundNft = backgroundNft }
}
public struct CachedPremiumGiftOption: Equatable { public let months: Int32; public let currency: String; public let amount: Int64; public init(months: Int32, currency: String, amount: Int64) { self.months = months; self.currency = currency; self.amount = amount } }
public enum BuyStarGiftError { case generic; case priceChanged(CurrencyAmount); case starGiftResellTooEarly(Int32); case serverProvided(String) }
public struct CachedChannelParticipantsSummary { public func withUpdatedMemberCount(_ memberCount: Int32?) -> CachedChannelParticipantsSummary { return self } }
public final class CachedChannelData: CachedPeerData { public let participantsSummary = CachedChannelParticipantsSummary(); public func withUpdatedParticipantsSummary(_ participantsSummary: CachedChannelParticipantsSummary) -> CachedChannelData { return self } }
public enum TelegramMediaActionType {
    case giftPremium(currency: String, amount: Int64, days: Int32, cryptoCurrency: String?, cryptoAmount: Int64?, text: String?, entities: [MessageTextEntity]?)
    case starGift(gift: StarGift, convertStars: Int64?, text: String?, entities: [MessageTextEntity]?, nameHidden: Bool, savedToProfile: Bool, converted: Bool, upgraded: Bool, canUpgrade: Bool, upgradeStars: Int64?, isRefunded: Bool, isPrepaidUpgrade: Bool, upgradeMessageId: Int32?, peerId: EnginePeer.Id?, senderId: EnginePeer.Id?, savedId: Int64?, prepaidUpgradeHash: String?, giftMessageId: Int32?, upgradeSeparate: Bool, isAuctionAcquired: Bool, toPeerId: EnginePeer.Id?, number: Int32?)
    case starGiftUnique(gift: StarGift, isUpgrade: Bool, isTransferred: Bool, savedToProfile: Bool, canExportDate: Int32?, transferStars: Int64?, isRefunded: Bool, isPrepaidUpgrade: Bool, peerId: EnginePeer.Id?, senderId: EnginePeer.Id?, savedId: Int64?, resaleAmount: CurrencyAmount?, canTransferDate: Int32?, canResaleDate: Int32?, dropOriginalDetailsStars: Int64?, assigned: Bool, fromOffer: Bool, canCraftAt: Int32?, isCrafted: Bool, text: String?, entities: [MessageTextEntity]?, nameHidden: Bool)
}
public final class TelegramMediaAction: Media { public let action: TelegramMediaActionType; public init(action: TelegramMediaActionType) { self.action = action } }
func generateEphemeralLocalMessageId(peerId: PeerId, transaction: Transaction, namespace: MessageId.Namespace = 1) -> MessageId { return MessageId(peerId: peerId, namespace: namespace, id: Int32(transaction.added.count + 1)) }
public struct MessageReaction: Equatable, Codable {
    public enum Reaction: Hashable, Comparable, Codable { case builtin(String); case custom(Int64); case stars }
    public var value: Reaction; public var count: Int32; public var chosenOrder: Int?
    public init(value: Reaction, count: Int32, chosenOrder: Int?) { self.value = value; self.count = count; self.chosenOrder = chosenOrder }
}
public final class ReactionsMessageAttribute: Equatable, MessageAttribute {
    public struct RecentPeer {}; public struct TopPeer {}
    public let isTags: Bool = false
    public init(canViewList: Bool, isTags: Bool, reactions: [MessageReaction], recentPeers: [RecentPeer], topPeers: [TopPeer]) {}
    public static func ==(lhs: ReactionsMessageAttribute, rhs: ReactionsMessageAttribute) -> Bool { return true }
}
public class EffectMessageAttribute: MessageAttribute { public let id: Int64; public let isLocal: Bool; public init(id: Int64, isLocal: Bool = false) { self.id = id; self.isLocal = isLocal }; required public init(decoder: PostboxDecoder) { self.id = 0; self.isLocal = false }; public func encode(_ encoder: PostboxEncoder) {} }
public func testOutgoing(_ attributes: [MessageAttribute], hasPremium: Bool) -> [MessageAttribute] { return flashgramOutgoingAttributes(attributes, hasPremium: hasPremium, isPremiumEffect: { $0 == 7 }) }
public class ViewCountMessageAttribute: MessageAttribute { public init(count: Int) {} }
public class ForwardCountMessageAttribute: MessageAttribute { public init(count: Int) {} }
public final class PaidStarsMessageAttribute: Equatable, MessageAttribute { public init(stars: StarsAmount, postponeSending: Bool) {}; public static func ==(lhs: PaidStarsMessageAttribute, rhs: PaidStarsMessageAttribute) -> Bool { return true } }
public struct TelegramPeerUsername: Equatable { public let username: String; public var isActive: Bool { return true } }
public final class TelegramUser: Equatable { public static func ==(a: TelegramUser, b: TelegramUser) -> Bool { return true } }
public enum EnginePeer: Equatable {
    public typealias Id = PeerId
    case user(TelegramUser); case channel(TelegramUser)
    public var id: Id { return PeerId(0) }
}
public extension EnginePeer {
    init(_ peer: Peer) { fatalError() }
    var addressName: String? { return nil }
    var isVerified: Bool { return false }
    var usernames: [TelegramPeerUsername] { return [] }
    var nameColor: PeerColor? { return nil }
    var verificationIconFileId: Int64? { return nil }
    var effectiveProfileColor: PeerNameColor? { return nil }
    var emojiStatus: PeerEmojiStatus? { return nil }
    var backgroundEmojiId: Int64? { return nil }
    var profileBackgroundEmojiId: Int64? { return nil }
}
extension EnginePeer: Codable { public init(from decoder: Decoder) throws { fatalError() }; public func encode(to encoder: Encoder) throws {} }
public final class Network { public var globalTime: TimeInterval { return 0 } }
public final class Account { public let network = Network(); public let peerId: PeerId; public let postbox: Postbox; public init(peerId: PeerId, postbox: Postbox) { self.peerId = peerId; self.postbox = postbox } }
public enum BotPaymentInvoiceSource { case slug(String); case starGift(hideName: Bool, includeUpgrade: Bool, peerId: EnginePeer.Id, giftId: Int64, text: String?, entities: [MessageTextEntity]?); case starGiftResale(slug: String, toPeerId: EnginePeer.Id, ton: Bool, hideName: Bool, text: String?, entities: [MessageTextEntity]?); case premiumGift(peerId: EnginePeer.Id, option: CachedPremiumGiftOption, text: String?, entities: [MessageTextEntity]?) }
public enum SendBotPaymentResult { case done(receiptMessageId: MessageId?, subscriptionPeerId: PeerId?, uniqueStarGift: ProfileGiftsContext.State.StarGift?); case externalVerificationRequired(url: String) }
public enum SendBotPaymentFormError { case generic; case serverProvided(String) }
public final class StarGiftsList { public let items: [StarGift]; init(items: [StarGift]) { self.items = items } }
public var testCatalogue: [StarGift] = []; public var testUnique: StarGift.UniqueGift?
func _internal_cachedStarGifts(postbox: Postbox) -> Signal<StarGiftsList?, NoError> { return .single(StarGiftsList(items: testCatalogue)) }
func _internal_getUniqueStarGift(account: Account, slug: String) -> Signal<StarGift.UniqueGift, GetUniqueStarGiftError> { return testUnique.flatMap { .single($0) } ?? .fail(.generic) }
public func testPurchase(_ account: Account, _ source: BotPaymentInvoiceSource) -> Signal<SendBotPaymentResult, SendBotPaymentFormError>? { return flashgramLocalPurchase(account: account, source: source) }
extension Peer { var debugDisplayTitle: String { return "Name" } }
public enum GetUniqueStarGiftError { case generic }
public enum ResolvePeerResult { case progress; case result(EnginePeer?) }
public protocol TelegramEngineDataItem { associatedtype Result }
public final class StarsContext { public func load(force: Bool) {} }
public final class TelegramEngine {
    public struct EngineData { public struct Item { public struct Peer { public struct Peer: TelegramEngineDataItem { public typealias Result = Optional<EnginePeer>; public init(id: EnginePeer.Id) {} } } }
        public func get<T0: TelegramEngineDataItem>(_ t0: T0) -> Signal<T0.Result, NoError> { fatalError() } }
    public final class Payments {
        public func keepStarGiftsUpdated() -> Signal<Never, NoError> { fatalError() }
        public func cachedStarGifts() -> Signal<[StarGift]?, NoError> { fatalError() }
        public func getUniqueStarGift(slug: String) -> Signal<StarGift.UniqueGift, GetUniqueStarGiftError> { fatalError() }
        public func getStarGiftUpgradeAttributes(giftId: Int64) -> Signal<[StarGift.UniqueGift.Attribute]?, NoError> { fatalError() }
    }
    public final class Peers { public func resolvePeerByName(name: String, referrer: String?, ageLimit: Int32 = 2 * 60 * 60 * 24) -> Signal<ResolvePeerResult, NoError> { fatalError() } }
    public final class Messages { public func requestChatContextResults(botId: PeerId, peerId: PeerId, query: String, location: Signal<(Double, Double)?, NoError> = .single(nil), offset: String, incompleteResults: Bool = false, staleCachedResults: Bool = false) -> Signal<RequestChatContextResultsResult?, RequestChatContextResultsError> { fatalError() } }
    public let messages: Messages; public let data: EngineData; public let payments: Payments; public let peers: Peers
    init() { fatalError() }
}
public func testCollectibleInfo(_ subject: TelegramCollectibleItemInfo.Subject) -> TelegramCollectibleItemInfo? { return flashgramCollectibleInfo(subject: subject) }

public func testListed(_ account: Account, _ slug: String, _ price: CurrencyAmount, _ peerId: PeerId) -> Signal<Never, BuyStarGiftError> { return flashgramBuyListedGift(account: account, slug: slug, price: price, recipientPeerId: peerId, text: nil) }
public func testMerged(_ real: [Int32], _ local: [Int32]) -> [Int32] { return flashgramMergedHistory(real, with: local, isLocal: { $0 < 0 }, date: { abs($0) }) }
public func testPremiumDays(_ months: Int32) -> Int32 { return flashgramPremiumDays(months: months) }

public enum RequestChatContextResultsError { case generic }
public enum ChatContextResultMessage { case text(text: String, entities: Int?, richText: Int?, disableUrlPreview: Bool, previewParameters: Int?, replyMarkup: Int?); case other }
public final class ChatContextResult { public var message: ChatContextResultMessage { return .other } }
public final class ChatContextResultCollection { public let results: [ChatContextResult] = [] }
public struct RequestChatContextResultsResult { public let results: ChatContextResultCollection }
