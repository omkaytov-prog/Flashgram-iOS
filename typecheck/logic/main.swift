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
// gifts
let me = PeerId(100), other = PeerId(200), postbox = Postbox(), account = Account(peerId: me, postbox: postbox)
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
flashgramSetLocalBalance(ton: false, value: 100); expect(flashgramLocalBalance(ton: false), 100, "stars"); expect(flashgramLocalBalance(ton: true), nil, "real gram")
flashgramAddOperation(FlashgramOperation(uid: "m", accountPeerId: me, kind: .stars, amount: -40, title: "x", date: 1)); flashgramSetLocalBalance(ton: false, value: 60)
let _ = flashgramUndoOperation(account: account, operation: flashgramLoadOperations(accountPeerId: me).first(where: { $0.uid == "m" })!).start(); expect(flashgramLocalBalance(ton: false), 100, "undo returns the sum")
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
flashgramClearLocalData(accountPeerId: me)
expect(flashgramLoadProfileGifts(accountPeerId: me, ownerPeerId: me).count + flashgramLoadOperations(accountPeerId: me).count + flashgramLoadScheduledGifts(accountPeerId: me).count + flashgramLocalProfiles().count, 0, "clear"); expect(flashgramPostStats(post), nil, "clear posts"); expect(flashgramLocalBalance(ton: false), nil, "clear balance")
print("LOGIC failures=\(failures)"); exit(failures == 0 ? 0 : 1)
