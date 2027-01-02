import Foundation
import Postbox
import SwiftSignalKit
import TelegramCore
var failures = 0
func expect<T: Equatable>(_ a: T, _ b: T, _ n: String) { if a != b { failures += 1; print("FAIL \(n): \(a) != \(b)") } else { print("ok \(n)") } }
setenv("TZ", "UTC", 1)
// text
expect(flashgramCleanUsername(" https://t.me/@durov "), "durov", "username link")
expect(flashgramWords("a, b;\nc"), ["a", "b", "c"], "words")
expect(flashgramParseInterval("30с"), 30, "30s"); expect(flashgramParseInterval("10м"), 600, "10m"); expect(flashgramParseInterval("2ч"), 7200, "2h"); expect(flashgramParseInterval("1д"), 86400, "1d"); expect(flashgramParseInterval("x"), nil, "bad interval"); expect(flashgramParseInterval("-5"), nil, "negative interval")
let date = flashgramParseDate("31.12.2026 18:30"); expect(date.map(flashgramDateText), "31.12.2026 18:30", "date round trip")
expect(flashgramParseDate("32.13.2026"), nil, "bad date"); expect(flashgramParseDate("+10м")! - flashgramNow() >= 599, true, "relative date")
expect(flashgramParseGram("1,5"), 1_500_000_000, "gram"); expect(flashgramParseGram("0.000000001"), 1, "nano"); expect(flashgramParseGram("1.2.3"), nil, "bad gram"); expect(flashgramParseGram("-1"), nil, "negative gram"); expect(flashgramParseGram("1."), nil, "gram without decimals")
expect(flashgramGramText(1_500_000_000), "1,5", "gram text"); expect(flashgramGramText(-1), "-0,000000001", "nano text"); expect(flashgramGramText(1_000_000_000_000), "1000", "whole gram")
// prices, links and the dragged order
expect(flashgramParsePrice("100 TON", rate: 3.0)?.usdCents, 30000, "ton to dollars"); expect(flashgramParsePrice("350 usdt", rate: 3.5)?.nanoGram, 100_000_000_000, "dollars to ton"); expect(flashgramParsePrice("100 ton 350 usdt", rate: nil)?.usdCents, 35000, "both sums")
expect(flashgramParsePrice("1,5", rate: 2.0)?.usdCents, 300, "ton by default"); expect(flashgramParsePrice("100 TON", rate: nil) == nil, true, "no rate"); expect(flashgramParsePrice("999999999 TON", rate: 90.0) == nil, true, "too much"); expect(flashgramParsePrice("1000000000 usdt", rate: 0.0001) == nil, true, "too much ton"); expect(flashgramParsePrice(",", rate: 1.5) == nil, true, "only a comma"); expect(flashgramParsePrice("5 eur", rate: 1.5) == nil, true, "other currency"); expect(flashgramParsePrice("5 ton 6 ton", rate: 1.5) == nil, true, "twice")
expect(flashgramParsePostId("https://t.me/name/123?single"), 123, "post link"); expect(flashgramParsePostId("77"), 77, "post number"); expect(flashgramParsePostId("https://t.me/c/1234567/9"), 9, "private post"); expect(flashgramParsePostId("https://t.me/name"), nil, "no post")
expect(flashgramPostChannelName("https://t.me/s/name/5"), "name", "channel of a link"); expect(flashgramPostChannelName("https://t.me/c/123/5"), nil, "private link"); expect(flashgramPostChannelName("5"), nil, "number")
expect(flashgramParseUsernames("@a, t.me/b_1 A").usernames, ["a", "b_1"], "usernames"); expect(flashgramParseUsernames("привет").problem == nil, false, "bad username")
expect(flashgramMovedOrder(["a", "b", "c"], id: "a", to: "b", isDown: true), ["b", "a", "c"], "down"); expect(flashgramMovedOrder(["a", "b", "c"], id: "c", to: "a", isDown: false), ["c", "a", "b"], "up"); expect(flashgramMovedOrder(["a", "b", "c"], id: "b", to: "header", isDown: false), ["b", "a", "c"], "over the header"); expect(flashgramMovedOrder(["a", "b", "c"], id: "b", to: "footer", isDown: true), ["a", "c", "b"], "under the text")
// gifts
let me = PeerId(100), other = PeerId(200), postbox = Postbox(), account = Account(peerId: me, postbox: postbox)
// data of the first version, which had no accounts
let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
var oldProfile = FlashgramLocalProfile(); oldProfile.title = "Old"; oldProfile.phone = "1"
try! JSONEncoder().encode(["\(other.toInt64())": oldProfile]).write(to: support.appendingPathComponent("flashgram-profiles.json"))
UserDefaults.standard.set(NSNumber(value: Int64(55)), forKey: "flashgram.localStars")
flashgramSetCurrentAccount(me)
expect(flashgramLocalProfile(other)?.phone, "1", "old profile moved"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 55, "old balance moved"); expect(UserDefaults.standard.object(forKey: "flashgram.localStars") == nil, true, "old key gone")
flashgramSetCurrentAccount(other); expect(flashgramLocalProfile(other), nil, "profile of another account"); flashgramSetCurrentAccount(me)
flashgramClearLocalData(accountPeerId: me)
let file = TelegramMediaFile(fileId: MediaId(namespace: 0, id: 7))
let gift = StarGift.Gift(id: 1, title: "Cake", file: file, price: 50)
func deliver(_ g: StarGift, from: PeerId?, to: PeerId, op: String) { let d = FlashgramGiftDelivery(operationId: op, accountPeerId: me, gift: g, senderPeerId: from, recipientPeerId: to, text: "hi", date: 1000, title: "t"); let _ = flashgramDeliverGifts(account: account, deliveries: [d]).start() }
deliver(.generic(gift), from: nil, to: me, op: "a")
expect(postbox.tx.added.count, 0, "no card without a sender"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count, 1, "own gift")
deliver(.generic(gift), from: other, to: me, op: "b")
expect(postbox.tx.added.last?.id.peerId, other, "card in the sender's chat"); expect(postbox.tx.added.last?.flags.contains(.Incoming), true, "incoming")
expect(postbox.tx.added.last?.id.namespace, Namespaces.Message.Local, "card is local")
deliver(.generic(gift), from: me, to: other, op: "c"); deliver(.generic(gift), from: me, to: other, op: "c")
expect(postbox.tx.added.last?.flags.contains(.Incoming), false, "outgoing"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: other).count, 2, "gifts of the recipient")
expect(flashgramLoadOperations(accountPeerId: me).count, 3, "two gifts of one form are one operation")
let c = flashgramLoadOperations(accountPeerId: me).first(where: { $0.uid == "c" })!
let _ = flashgramUndoOperation(account: account, operation: c).start()
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: other).count, 0, "undo removes gifts"); expect(postbox.tx.deleted.count, 2, "undo removes cards"); expect(flashgramLoadOperations(accountPeerId: me).count, 2, "undo removes the entry")
// order
let uids = flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).map { $0.uid }
flashgramMoveProfileGift(uid: uids[1], up: true); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).map { $0.uid }, [uids[1], uids[0]], "move up")
flashgramMoveProfileGift(uid: uids[1], up: true); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).map { $0.uid }, [uids[1], uids[0]], "move at the top")
// collectible
let nft = flashgramMakeLocalNft(from: gift, attributes: [], number: 5, ownerPeerId: me); expect(nft.attributes.count, 3, "nft has every attribute"); expect(nft.number, 5, "nft number")
// copying twice
let copy = FlashgramProfileGift(accountPeerId: me, ownerPeerId: me, gift: .unique(nft), date: 1, sourceKey: "nft:x")
expect(flashgramAppendProfileGifts([copy, copy]).count, 1, "one of two equal"); expect(flashgramAppendProfileGifts([copy]).count, 0, "already copied")
// balances
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 100); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 100, "stars"); expect(flashgramLocalBalance(accountPeerId: me, ton: true), nil, "real gram")
flashgramAddOperation(FlashgramOperation(uid: "m", accountPeerId: me, kind: .stars, amount: -40, title: "x", date: 1)); flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 60)
let _ = flashgramUndoOperation(account: account, operation: flashgramLoadOperations(accountPeerId: me).first(where: { $0.uid == "m" })!).start(); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 100, "undo returns the sum")
// waiting
flashgramScheduleGifts([FlashgramGiftDelivery(operationId: "s", accountPeerId: me, gift: .generic(gift), senderPeerId: nil, recipientPeerId: me, text: nil, date: flashgramNow() + 99, title: "t")]); expect(flashgramLoadScheduledGifts(accountPeerId: me).count, 1, "waits")
// profile
flashgramUpdateLocalProfile(me, { p in var p = p; p.title = "Me"; p.ratingPoints = FlashgramLocalProfile.points(level: 7); return p }); expect(flashgramLocalProfile(me)?.level, 7, "level")
flashgramUpdateLocalProfile(me, { p in var p = p; p.ratingPoints = nil; return p }); expect(flashgramLocalProfile(me), nil, "empty profile goes away")
flashgramUpdateLocalProfile(me, { p in var p = p; p.phone = "+888"; return p })
// posts
let post = MessageId(peerId: other, namespace: 0, id: 9)
let _ = flashgramSetPostStats(account: account, id: post, stats: FlashgramPostStats(views: 5, reactions: [MessageReaction(value: .stars, count: 3, chosenOrder: nil)])).start(); expect(flashgramHasLocalStarsReaction(post), true, "local stars")
// files
Thread.sleep(forTimeInterval: 1.0)
let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
let saved = try JSONDecoder().decode([FlashgramProfileGift].self, from: Data(contentsOf: dir.appendingPathComponent("flashgram-gifts.json")))
expect(saved, flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me), "gifts read back from disk")
// accounts do not share balances
flashgramSetLocalBalance(accountPeerId: other, ton: false, value: 5); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 100, "balance of the other account"); flashgramSetLocalBalance(accountPeerId: other, ton: false, value: nil)
// rating
expect(FlashgramLocalProfile.points(level: -1) < 0, true, "negative points"); expect(FlashgramLocalProfile.level(points: -5), -1, "negative level"); expect(FlashgramLocalProfile.level(points: 0), 0, "level zero")
for level in [Int64(1), 25, 999] { expect(Int64(FlashgramLocalProfile.level(points: FlashgramLocalProfile.points(level: level))), level, "level \(level)"); expect(Int64(FlashgramLocalProfile.level(points: FlashgramLocalProfile.points(level: level) - 1)), level - 1, "below level \(level)") }
var rated = FlashgramLocalProfile(); rated.ratingPoints = 100; rated.pendingPoints = 50; rated.pendingDate = 1000
expect(rated.currentPoints(now: 999), 100, "waits for the addition"); expect(rated.currentPoints(now: 1000), 150, "the addition came")
// colours
expect(flashgramColorRgb(number: flashgramColorNumber(rgb: 0xFF8A3D)), 0xFF8A3D, "own colour"); expect(flashgramColorRgb(number: 5), nil, "colour of Telegram"); expect(flashgramColorRgb(number: flashgramColorNumber(rgb: 0)), 0, "black")
// collectibles
flashgramUpdateLocalProfile(me, { p in var p = p; p.usernames = ["Duck"]; p.collectibles = [FlashgramCollectible(name: "duck", nanoGram: 7, usdCents: 9, date: 3)]; return p })
expect(testCollectibleInfo(.username("DUCK"))?.cryptoCurrencyAmount, 7, "price of a username"); expect(testCollectibleInfo(.username("goose")) == nil, true, "no price")
// owner kept or changed
expect(flashgramLocalCopy(of: nft, owner: .name("duck.ton")).owner, .name("duck.ton"), "owner by name")
// order
let fresh = (1 ... 4).map { FlashgramProfileGift(accountPeerId: me, ownerPeerId: other, gift: .generic(gift), date: Int32($0)) }
let freshUids = flashgramAppendProfileGifts(fresh)
let wanted = [freshUids[2], freshUids[0], freshUids[3], freshUids[1]]; flashgramOrderProfileGifts(uids: wanted)
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: other).map { $0.uid }, wanted, "order"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count > 0, true, "others stay")
// moving an operation to another person
deliver(.unique(nft), from: nil, to: me, op: "e"); let before = postbox.tx.added.count
func entry(_ uid: String) -> FlashgramOperation { return flashgramLoadOperations(accountPeerId: me).first(where: { $0.uid == uid })! }
let _ = flashgramChangeGifts(account: account, operation: entry("e"), senderPeerId: nil, recipientPeerId: other, date: 777, text: "hi").start()
let movedGift = flashgramProfileGift(uid: entry("e").giftUids[0])!
expect(movedGift.ownerId, other.toInt64(), "new owner"); expect(movedGift.date, 777, "new date"); expect(movedGift.text, "hi", "new text"); expect(postbox.tx.added.count, before + 1, "one new card"); expect(entry("e").messageIds.count, 1, "card remembered")
if case let .unique(unique) = movedGift.gift { expect(unique.owner, .peerId(other), "nft follows") } else { expect(true, false, "nft") }
let deletedBefore = postbox.tx.deleted.count
let _ = flashgramChangeGifts(account: account, operation: entry("e"), senderPeerId: other, recipientPeerId: me, date: 778, text: nil).start()
expect(postbox.tx.deleted.count, deletedBefore + 1, "old card removed"); expect(postbox.tx.added.last?.id.peerId, other, "card in the sender's chat now"); expect(flashgramProfileGift(uid: entry("e").giftUids[0])?.senderId, other.toInt64(), "new sender")
// hidden gifts
flashgramHideGifts([FlashgramHiddenGift(accountPeerId: me, key: "k1", title: "One"), FlashgramHiddenGift(accountPeerId: me, key: "k2", title: "Two")]); flashgramHideGifts([FlashgramHiddenGift(accountPeerId: me, key: "k1", title: "One")])
expect(flashgramLoadHiddenGifts(accountPeerId: me).count, 2, "hidden once"); expect(flashgramLoadHiddenGifts(accountPeerId: other).count, 0, "hidden for one account")
flashgramAddOperation(FlashgramOperation(uid: "h", accountPeerId: me, kind: .gifts, amount: 0, title: "t", date: 1, hiddenGiftKeys: ["k2"])); let _ = flashgramUndoOperation(account: account, operation: entry("h")).start()
expect(flashgramLoadHiddenGifts(accountPeerId: me).map { $0.key }, ["k1"], "undo shows the original")
// drafts
flashgramSetDraft(accountPeerId: me, "folderTags", "1"); expect(flashgramShowsFolderTags(accountPeerId: me), true, "tags"); expect(flashgramShowsFolderTags(accountPeerId: other), false, "tags of the other account")
flashgramSetDraftEntries(accountPeerId: me, "replies", [FlashgramDraftEntry(name: "a", text: "b")]); expect(flashgramDraftEntries(accountPeerId: me, "replies").count, 1, "draft list"); flashgramSetDraftEntries(accountPeerId: me, "replies", []); expect(flashgramDraft(accountPeerId: me, "replies"), nil, "empty list goes away")
// purchases in Telegram's store
testCatalogue = [.generic(gift)]; flashgramSetLocalGiftsEnabled(true); flashgramSetLocalBalance(accountPeerId: me, ton: false, value: nil)
let buy = BotPaymentInvoiceSource.starGift(hideName: true, includeUpgrade: false, peerId: other, giftId: 1, text: "", entities: nil)
expect(testPurchase(account, buy) == nil, true, "the real balance buys for real"); expect(testPurchase(account, .slug("x")) == nil, true, "other payments are Telegram's")
func purchase(_ s: BotPaymentInvoiceSource) -> String { var r = "nothing"; let _ = testPurchase(account, s)?.start(next: { _ in r = "done" }, error: { _ in r = "error" }); return r }
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 60); let hadGifts = flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: other).count
expect(testPurchase(account, .slug("x")) == nil, true, "other payments stay Telegram's"); expect(purchase(buy), "done", "bought"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 10, "paid"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: other).count, hadGifts + 1, "gift came")
expect(purchase(buy), "error", "not enough"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 10, "nothing taken")
let bought = flashgramLoadOperations(accountPeerId: me).first(where: { $0.title.hasPrefix("Покупка") })!; expect(bought.giftUids.count, 1, "one entry with its gift")
let _ = flashgramUndoOperation(account: account, operation: bought).start(); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 60, "purchase undone")
testUnique = nft; expect(purchase(.starGiftResale(slug: "s", toPeerId: other, ton: false, hideName: true, text: nil, entities: nil)), "error", "not for sale")
let channel = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(5)); let cards = postbox.tx.added.count
deliver(.generic(gift), from: me, to: channel, op: "ch"); expect(postbox.tx.added.count, cards, "no card in a channel"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: channel).count, 1, "gift of a channel")
// series
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 0); flashgramAddOperation(FlashgramOperation(uid: "se", accountPeerId: me, kind: .gifts, amount: -100, title: "x", date: 5)); deliver(.generic(gift), from: me, to: other, op: "se")
flashgramScheduleGifts((1 ... 3).map { FlashgramGiftDelivery(operationId: "se", accountPeerId: me, gift: .generic(gift), senderPeerId: me, recipientPeerId: other, text: nil, date: flashgramNow() + 99 * Int32($0), title: "x") })
let waitingBefore = flashgramLoadScheduledGifts(accountPeerId: me).count; flashgramStopSeries(accountPeerId: me, operationId: "se")
expect(flashgramLoadScheduledGifts(accountPeerId: me).count, waitingBefore - 3, "series stopped"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 75, "rest returned"); expect(entry("se").amount, -25, "price of what came"); expect(entry("se").giftUids.count, 1, "what came stays")
// order of operations
let all = flashgramLoadOperations(accountPeerId: me).map { $0.uid }; flashgramOrderOperations(accountPeerId: me, uids: [all[2], all[0]])
expect(Array(flashgramLoadOperations(accountPeerId: me).map { $0.uid }.prefix(3)), [all[2], all[1], all[0]], "operations moved"); flashgramAddOperation(FlashgramOperation(uid: "new", accountPeerId: me, kind: .stars, amount: 1, title: "x", date: 1)); expect(flashgramLoadOperations(accountPeerId: me)[0].uid, "new", "new one on top"); flashgramOrderOperations(accountPeerId: me, uids: nil); expect(flashgramHasOperationOrder(accountPeerId: me), false, "by date again")
// upgrade in the card of a gift
func upgrade(_ uid: String, _ price: Int64) -> String { switch flashgramUpgradeGift(accountPeerId: me, uid: uid, attributes: [], price: price) { case let .success(g): return "ok " + g.uid; case .failure(.gone): return "gone"; case .failure(.noBalance): return "no balance"; case let .failure(.notEnough(b)): return "has \(b)" } }
let plain = flashgramAppendProfileGifts([FlashgramProfileGift(accountPeerId: me, ownerPeerId: me, gift: .generic(gift), date: 77, senderPeerId: other, text: "hi")])[0]
flashgramUpdateProfileGift(uid: plain, { var g = $0; g.isPinned = true; return g })
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: nil); expect(upgrade(plain, 25), "no balance", "upgrade needs a balance")
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 20); expect(upgrade(plain, 25), "has 20", "upgrade is too expensive"); expect(flashgramProfileGift(uid: plain) != nil, true, "the gift stays")
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 30); let upgradedUid = String(upgrade(plain, 25).dropFirst(3)); let upgradedGift = flashgramProfileGift(uid: upgradedUid)!
expect(flashgramLocalBalance(accountPeerId: me, ton: false), 5, "upgrade paid"); expect(flashgramProfileGift(uid: plain) == nil, true, "upgraded gift is gone"); expect(upgradedGift.isPinned, true, "still pinned"); expect(upgradedGift.text, "hi", "text stays"); expect(upgradedGift.senderId, other.toInt64(), "sender stays")
if case let .unique(u) = upgradedGift.gift { expect(u.attributes.count, 3, "look"); expect(flashgramEmojiStatus(u) != nil, true, "can be worn"); expect(flashgramWearGift(u, peerId: me, title: "I"), true, "worn"); expect(flashgramLocalProfile(me)?.emojiStatus != nil, true, "status"); expect(flashgramWearGift(nil, peerId: me, title: ""), true, "taken off"); expect(flashgramLocalProfile(me)?.emojiStatus == nil, true, "no status") } else { expect(0, 1, "a collectible") }
expect(upgrade(upgradedUid, 0), "gone", "a collectible is not upgraded"); expect(upgrade("none", 0), "gone", "no gift")
let upgradeEntry = flashgramLoadOperations(accountPeerId: me).first(where: { $0.title.hasPrefix("Улучшение") })!; let _ = flashgramUndoOperation(account: account, operation: upgradeEntry).start()
expect(flashgramLocalBalance(accountPeerId: me, ton: false), 30, "upgrade undone"); expect(flashgramProfileGift(uid: plain)?.isPinned, true, "the gift is back")
// the card in a chat knows its gift
deliver(.generic(gift), from: other, to: me, op: "card"); let cardEntry = entry("card"); let cardGift = flashgramProfileGift(uid: cardEntry.giftUids[0])!
expect(flashgramProfileGift(cardId: cardEntry.messageIds[0], gift: .generic(gift), date: cardGift.date, accountPeerId: me)?.uid, cardGift.uid, "gift of a card")
flashgramRemoveProfileGifts(uids: [cardGift.uid]); expect(flashgramProfileGift(cardId: cardEntry.messageIds[0], gift: .generic(gift), date: cardGift.date, accountPeerId: me) == nil, true, "card of a removed gift")
// effects
func effect(_ id: Int64, _ premium: Bool) -> Bool { return (testOutgoing([ViewCountMessageAttribute(count: 1), EffectMessageAttribute(id: id)], hasPremium: premium)[1] as! EffectMessageAttribute).isLocal }
expect(effect(7, false), true, "premium effect stays here"); expect(effect(7, true), false, "sent with Premium"); expect(effect(3, false), false, "free effect is sent")
// every profile has its own limit, and many gifts come together
let keep = flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count
let _ = flashgramDeliverGifts(account: account, deliveries: (1 ... 1100).map { FlashgramGiftDelivery(operationId: "many", accountPeerId: me, gift: .generic(gift), senderPeerId: me, recipientPeerId: PeerId(300), text: nil, date: Int32($0), title: "x") }).start()
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: PeerId(300)).count, 1000, "limit"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: PeerId(300))[0].date, 1100, "the last one on top"); expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count, keep, "other profiles keep theirs")
// wallet
flashgramSetWalletAddress(accountPeerId: me, address: "UQx"); expect(flashgramStoredWalletAddress(accountPeerId: me), "UQx", "address")
flashgramClearLocalData(accountPeerId: me)
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count + flashgramLoadOperations(accountPeerId: me).count + flashgramLoadScheduledGifts(accountPeerId: me).count + flashgramLocalProfiles().count, 0, "clear"); expect(flashgramPostStats(post), nil, "clear posts"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), nil, "clear balance"); expect(flashgramLoadHiddenGifts(accountPeerId: me).count, 0, "clear hidden"); expect(flashgramShowsFolderTags(accountPeerId: me), false, "clear drafts"); expect(flashgramStoredWalletAddress(accountPeerId: me), nil, "clear address")
// history next to the real one
expect(testMerged([90, 50, 10], [-95, -50, -20]), [-95, 90, -50, 50, -20, 10], "local operations at their dates"); expect(testMerged([90, -95, 50], [-60]), [90, -60, 50], "the old local ones are replaced")
flashgramSetLocalGiftsEnabled(true); flashgramSetLocalBalance(accountPeerId: me, ton: true, value: 5_000_000_000); flashgramAddOperation(FlashgramOperation(uid: "in", accountPeerId: me, kind: .gram, amount: 7_000_000_000, title: "x", date: 3)); flashgramAddOperation(FlashgramOperation(uid: "out", accountPeerId: me, kind: .gram, amount: -2_000_000_000, title: "x", date: 4))
expect(flashgramBalanceOperations(accountPeerId: me, ton: true).map { $0.uid }, ["out", "in"], "operations of the balance"); expect(flashgramGramProceeds(accountPeerId: me), 7_000_000_000, "all that came")
// the card in the profile
expect(flashgramDisplayedWalletCard(nil, peerId: me)?.balance, 5_000_000_000, "balance on the card"); expect(flashgramDisplayedWalletCard(nil, peerId: other) == nil, true, "no card for others")
// prices
let rates = FlashgramRates(usdPerThousandStars: 12, usdPerGram: 3); expect(rates.grams(stars: 1000), 4_000_000_000, "stars to GRAM"); expect(rates.stars(grams: 4_000_000_000), 1000, "GRAM to stars"); expect(rates.grams(stars: 1), 10_000_000, "never free"); expect(testPremiumDays(12), 365, "a year"); expect(testPremiumDays(3), 90, "months")
func price(_ v: Int64, _ c: CurrencyAmount.Currency) -> CurrencyAmount { return CurrencyAmount(amount: StarsAmount(value: v, nanos: 0), currency: c) }
func amounts(_ g: StarGift.UniqueGift) -> [Int64] { return (g.resellAmounts ?? []).map { $0.amount.value } }
let starsLot = nft.withResellAmounts([price(1000, .stars)]); let onchainLot = nft.withResellAmounts([price(4_000_000_000, .ton)]).withFlags([.isOnchainSale, .isFixedSale])
let forGrams = flashgramLocalListing(starsLot, accountPeerId: me, rates: rates); expect(amounts(forGrams), [1000, 4_000_000_000], "a lot in stars sells for GRAM too"); expect(forGrams.resellForTonOnly, false, "both")
let bothOff = flashgramLocalListing(onchainLot, accountPeerId: me, rates: rates); expect(bothOff.flags.isEmpty, true, "no blockchain"); expect(amounts(bothOff), [4_000_000_000], "GRAM price"); expect(bothOff.resellForTonOnly, true, "only GRAM")
flashgramSetLocalBalance(accountPeerId: me, ton: false, value: 3000); let both = flashgramLocalListing(onchainLot, accountPeerId: me, rates: rates); expect(amounts(both), [1000, 4_000_000_000], "and for stars"); expect(both.resellForTonOnly, false, "a choice")
flashgramSetLocalBalance(accountPeerId: me, ton: true, value: nil); expect(flashgramLocalListing(onchainLot, accountPeerId: me, rates: rates).flags.contains(.isOnchainSale), true, "without local GRAM the real way"); flashgramSetLocalBalance(accountPeerId: me, ton: true, value: 5_000_000_000)
// an NFT for GRAM
func outcome(_ s: Signal<Void, FlashgramPurchaseError>) -> String { var r = "nothing"; let _ = s.start(error: { _ in r = "error" }, completed: { r = "done" }); return r }
let own = flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count
expect(outcome(flashgramBuyGift(account: account, gift: .unique(forGrams), price: 4_000_000_000, ton: true, recipientPeerId: me, text: "hey")), "done", "NFT for GRAM"); expect(flashgramLocalBalance(accountPeerId: me, ton: true), 1_000_000_000, "GRAM taken"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 3000, "stars untouched")
let mine = flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me); expect(mine.count, own + 1, "NFT in the profile"); expect(mine[0].text, "hey", "with its text"); if case let .unique(u) = mine[0].gift { expect(u.resellAmounts == nil, true, "not for sale") } else { expect(0, 1, "an NFT") }
expect(outcome(flashgramBuyGift(account: account, gift: .unique(forGrams), price: 4_000_000_000, ton: true, recipientPeerId: me, text: nil)), "error", "not enough GRAM"); expect(flashgramLocalBalance(accountPeerId: me, ton: true), 1_000_000_000, "nothing taken again")
testUnique = starsLot; var listed = "nothing"; let _ = testListed(account, "s", price(900, .stars), other).start(error: { _ in listed = "error" }, completed: { listed = "done" }); expect(listed, "done", "bought by name"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 2100, "the agreed price")
// Premium
let chat = postbox.tx.added.count; expect(outcome(flashgramBuyPremium(account: account, months: 3, price: 1000, ton: false, usdCents: 0, recipientPeerId: me, text: nil)), "done", "Premium for oneself"); expect(flashgramLocalProfile(me)?.premiumBadge, true, "badge"); expect(postbox.tx.added.count, chat, "no card for oneself"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 1100, "Premium paid")
let premiumEntry = flashgramLoadOperations(accountPeerId: me).first(where: { $0.title.contains("Premium") })!; let _ = flashgramUndoOperation(account: account, operation: premiumEntry).start(); expect(flashgramLocalProfile(me)?.premiumBadge != true, true, "badge taken off"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), 2100, "Premium returned")
expect(purchase(.premiumGift(peerId: other, option: CachedPremiumGiftOption(months: 12, currency: "XTR", amount: 2000), text: "", entities: nil)), "done", "Premium as a gift"); expect(postbox.tx.added.count, chat + 1, "its card in the chat"); expect(purchase(.premiumGift(peerId: other, option: CachedPremiumGiftOption(months: 12, currency: "XTR", amount: 2000), text: "", entities: nil)), "error", "not enough for the second")
flashgramClearLocalData(accountPeerId: me); flashgramClearLocalData(accountPeerId: other)
// access
func access(_ s: String, signed: Bool = true) -> FlashgramLicense? { return FlashgramLicense(s, isSigned: { text, signature in signed && signature == Data([255, 254]) && String(data: text, encoding: .utf8)!.hasPrefix("FG1.") && text.count > 20 }) }
let day: Int64 = 86400; let t0: Int64 = 1_800_000_000
let month = access("FG1.10.month.\(t0 + 30 * day).\(t0).dev.__4")!; expect(month.kind, "month", "licence")
expect(month.isValid(at: t0 + 1, accountId: 10, device: "dev"), true, "works"); expect(month.isValid(at: t0 + 1, accountId: 11, device: "dev"), false, "another account"); expect(month.isValid(at: t0 + 1, accountId: 10, device: "x"), false, "another device")
expect(month.isValid(at: t0 + 13 * day, accountId: 10, device: "dev"), true, "without internet"); expect(month.isValid(at: t0 + 14 * day, accountId: 10, device: "dev"), false, "the bot was not asked for too long")
let trialL = access("FG1.10.trial.\(t0 + 3 * day).\(t0).dev.__4")!; expect(trialL.isValid(at: t0 + 3 * day - 1, accountId: 10, device: "dev"), true, "last second"); expect(trialL.isValid(at: t0 + 3 * day, accountId: 10, device: "dev"), false, "over"); expect(trialL.isValid(at: 0, accountId: 10, device: "dev"), true, "a clock set back is the time of the signature")
let foreverL = access("FG1.10.forever.0.\(t0).dev.__4")!; expect(foreverL.isValid(at: t0 + 5 * day, accountId: 10, device: "dev"), true, "forever"); expect(foreverL.subtitle, "навсегда", "forever text"); expect(foreverL.needsRefresh(at: t0 + 60), false, "fresh"); expect(foreverL.needsRefresh(at: t0 + day), true, "asks again")
for bad in ["", "FG1", "FG1.10.month.5.6.dev", "FG2.10.month.5.6.dev.__4", "FG1.x.month.5.6.dev.__4", "FG1.10.month.-5.6.dev.__4", "FG1.10.month.5.6.dev.AAA", "FG1.10.month.5.6.dev.__4.1"] { expect(access(bad) == nil, true, "bad licence \(bad)") }
expect(access("FG1.10.forever.0.\(t0).dev.__4", signed: false) == nil, true, "not signed")
let none = FlashgramAccessReply("{\"r\":\"none\",\"trial\":3,\"offer\":0,\"review\":false,\"error\":\"used\"}")!; expect(none.trial, 3, "reply"); expect(none.title, "Активируйте код", "title"); expect(none.errorText != nil, true, "what is wrong"); expect(FlashgramAccessReply("{\"r\":\"ok\",\"license\":\"x\"}")?.license, "x", "licence in the reply"); expect(FlashgramAccessReply("hello") == nil, true, "not a reply")
expect(flashgramCleanAccessCode(" abcd-efgh jkmn99"), "ABCDEFGHJKMN", "typed code"); expect(flashgramAccessCodeText("ABCDEFGHJKMN"), "ABCD-EFGH-JKMN", "shown code"); expect(flashgramAccessCodeText("ABCD"), "ABCD", "no dash at the end"); expect(flashgramAccessCodeText(""), "", "empty")
print("LOGIC failures=\(failures)"); exit(failures == 0 ? 0 : 1)
