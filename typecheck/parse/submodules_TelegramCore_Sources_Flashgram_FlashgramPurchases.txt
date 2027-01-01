import Foundation
import Postbox
import SwiftSignalKit

/// Flashgram: while a balance of this device is shown instead of the real one, a gift from Telegram's own store or from
/// a resale is bought for that balance. The gift appears on this device only, and no payment leaves it. Nil when the
/// real balance is shown or the payment is for something else: then Telegram goes on as usual.
func flashgramLocalPurchase(account: Account, source: BotPaymentInvoiceSource) -> Signal<SendBotPaymentResult, SendBotPaymentFormError>? {
    guard flashgramLocalGiftsEnabled() else {
        return nil
    }
    let accountPeerId = account.peerId
    let item: Signal<(gift: StarGift, price: Int64)?, NoError>
    let recipientPeerId: PeerId
    let text: String?
    let ton: Bool
    switch source {
    case let .starGift(_, includeUpgrade, peerId, giftId, giftText, _):
        ton = false
        recipientPeerId = peerId
        text = giftText
        item = _internal_cachedStarGifts(postbox: account.postbox)
        |> take(1)
        |> map { list -> (gift: StarGift, price: Int64)? in
            for case let .generic(gift) in list?.items ?? [] where gift.id == giftId {
                return (gift: .generic(gift), price: gift.price + (includeUpgrade ? gift.upgradeStars ?? 0 : 0))
            }
            return nil
        }
    case let .starGiftResale(slug, toPeerId, isTon, _, giftText, _):
        ton = isTon
        recipientPeerId = toPeerId
        text = giftText
        item = _internal_getUniqueStarGift(account: account, slug: slug)
        |> map { gift -> (gift: StarGift, price: Int64)? in
            guard let price = gift.resellAmounts?.first(where: { $0.currency == (isTon ? .ton : .stars) }) else {
                return nil
            }
            return (gift: .unique(flashgramLocalCopy(of: gift, ownerPeerId: toPeerId)), price: price.amount.value)
        }
        |> `catch` { _ -> Signal<(gift: StarGift, price: Int64)?, NoError> in
            return .single(nil)
        }
    default:
        return nil
    }
    guard flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) != nil else {
        return nil
    }
    let postbox = account.postbox
    return item
    |> take(1)
    |> castError(SendBotPaymentFormError.self)
    |> mapToSignal { item -> Signal<SendBotPaymentResult, SendBotPaymentFormError> in
        guard let item, let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton), balance >= item.price else {
            return .fail(.generic)
        }
        flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: balance - item.price)
        return postbox.transaction { transaction -> String in
            return transaction.getPeer(recipientPeerId)?.debugDisplayTitle ?? ""
        }
        |> mapToSignal { name -> Signal<Void, NoError> in
            let date = Int32(Date().timeIntervalSince1970)
            let operation = FlashgramOperation(accountPeerId: accountPeerId, kind: ton ? .gram : .gifts, amount: -item.price, title: "Покупка: \(flashgramGiftTitle(item.gift)) → \(recipientPeerId == accountPeerId ? "мне" : name)", date: date)
            flashgramAddOperation(operation)
            let delivery = FlashgramGiftDelivery(operationId: operation.uid, accountPeerId: accountPeerId, gift: item.gift, senderPeerId: accountPeerId, recipientPeerId: recipientPeerId, text: text.flatMap { $0.isEmpty ? nil : $0 }, date: date, title: operation.title)
            return flashgramDeliverGifts(postbox: postbox, accountPeerId: accountPeerId, deliveries: [delivery])
        }
        |> castError(SendBotPaymentFormError.self)
        |> map { _ -> SendBotPaymentResult in
            return .done(receiptMessageId: nil, subscriptionPeerId: nil, uniqueStarGift: nil)
        }
    }
}
