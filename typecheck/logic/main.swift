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
func deliver(_ g: StarGift, from: PeerId?, to: PeerId, op: String) { let d = FlashgramGiftDelivery(operationId: op, accountPeerId: me, gift: g, senderPeerId: from, recipientPeerId: to, text: "hi", date: 1000, title: "t"); let _ = flashgramDeliverGift(account: account, delivery: d).start() }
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
// wallet
flashgramSetWalletAddress(accountPeerId: me, address: "UQx"); expect(flashgramStoredWalletAddress(accountPeerId: me), "UQx", "address")
flashgramClearLocalData(accountPeerId: me)
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count + flashgramLoadOperations(accountPeerId: me).count + flashgramLoadScheduledGifts(accountPeerId: me).count + flashgramLocalProfiles().count, 0, "clear"); expect(flashgramPostStats(post), nil, "clear posts"); expect(flashgramLocalBalance(accountPeerId: me, ton: false), nil, "clear balance"); expect(flashgramLoadHiddenGifts(accountPeerId: me).count, 0, "clear hidden"); expect(flashgramShowsFolderTags(accountPeerId: me), false, "clear drafts"); expect(flashgramStoredWalletAddress(accountPeerId: me), nil, "clear address")
print("LOGIC failures=\(failures)"); exit(failures == 0 ? 0 : 1)
