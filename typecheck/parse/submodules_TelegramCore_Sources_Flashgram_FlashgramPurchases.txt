import Foundation
import Postbox
import SwiftSignalKit

// Flashgram: what is bought with a balance shown on this device instead of the real one. The purchase appears on this
// device only, and no payment leaves it.

public enum FlashgramPurchaseError: Error {
    /// The balance of this device is not set or is less than the price.
    case insufficientBalance
}

/// Whether payments in stars or GRAM are taken from a balance of this device.
public func flashgramPaysLocally(accountPeerId: PeerId, ton: Bool) -> Bool {
    return flashgramLocalGiftsEnabled() && flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton) != nil
}

// MARK: - Prices

/// How many dollars a thousand stars and one GRAM are worth, as Telegram's settings give them.
public struct FlashgramRates {
    public let usdPerThousandStars: Double
    public let usdPerGram: Double

    public init(usdPerThousandStars: Double, usdPerGram: Double) {
        self.usdPerThousandStars = usdPerThousandStars > 0.0 ? usdPerThousandStars : 13.0
        self.usdPerGram = usdPerGram > 0.0 ? usdPerGram : 1.0
    }

    /// The price in nanotons, in whole hundredths of a GRAM.
    public func grams(stars: Int64) -> Int64 {
        let hundredths = (Double(stars) / 1000.0 * self.usdPerThousandStars / self.usdPerGram * 100.0).rounded(.up)
        return Int64(min(max(hundredths, 1.0), 10_000_000_000.0)) * 10_000_000
    }

    public func stars(grams: Int64) -> Int64 {
        let stars = (Double(grams) / 1_000_000_000.0 * self.usdPerGram / self.usdPerThousandStars * 1000.0).rounded(.up)
        return Int64(min(max(stars, 1.0), 1_000_000_000_000.0))
    }
}

/// A listed collectible as it is sold for the balances of this device: it has a price in each of them, and a lot of the
/// blockchain market needs no real wallet. Without such a balance the listing stays as it is.
public func flashgramLocalListing(_ gift: StarGift.UniqueGift, accountPeerId: PeerId, rates: FlashgramRates) -> StarGift.UniqueGift {
    let paysStars = flashgramPaysLocally(accountPeerId: accountPeerId, ton: false)
    let paysGrams = flashgramPaysLocally(accountPeerId: accountPeerId, ton: true)
    let listedStars = gift.resellAmounts?.first(where: { $0.currency == .stars && $0.amount.value > 0 })
    let listedGrams = gift.resellAmounts?.first(where: { $0.currency == .ton && $0.amount.value > 0 })
    guard listedStars != nil || listedGrams != nil, paysGrams || (paysStars && !gift.flags.contains(.isOnchainSale)) else {
        return gift
    }
    var stars = listedStars
    if stars == nil, paysStars, let listedGrams {
        stars = CurrencyAmount(amount: StarsAmount(value: rates.stars(grams: listedGrams.amount.value), nanos: 0), currency: .stars)
    }
    var grams = listedGrams
    if grams == nil, paysGrams, let listedStars {
        grams = CurrencyAmount(amount: StarsAmount(value: rates.grams(stars: listedStars.amount.value), nanos: 0), currency: .ton)
    }
    // A lot of the blockchain market has no real price in stars.
    let isOnchain = gift.flags.contains(.isOnchainSale)
    return gift
        .withResellAmounts([stars, grams].compactMap { $0 })
        .withResellForTonOnly(isOnchain ? !paysStars : gift.resellForTonOnly && !paysStars)
        .withFlags(gift.flags.subtracting([.isOnchainSale, .isFixedSale]))
}

// MARK: - Purchases

private func flashgramTakeFromBalance(accountPeerId: PeerId, price: Int64, ton: Bool) -> Bool {
    guard flashgramPaysLocally(accountPeerId: accountPeerId, ton: ton), let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton), price >= 0, balance >= price else {
        return false
    }
    flashgramSetLocalBalance(accountPeerId: accountPeerId, ton: ton, value: balance - price)
    return true
}

private func flashgramRecipientName(_ transaction: Transaction, _ peerId: PeerId, accountPeerId: PeerId) -> String {
    return peerId == accountPeerId ? "мне" : (transaction.getPeer(peerId)?.debugDisplayTitle ?? "")
}

public func flashgramBuyGift(account: Account, gift: StarGift, price: Int64, ton: Bool, recipientPeerId: PeerId, text: String?) -> Signal<Void, FlashgramPurchaseError> {
    let accountPeerId = account.peerId
    let postbox = account.postbox
    return deferred { () -> Signal<Void, FlashgramPurchaseError> in
        guard flashgramTakeFromBalance(accountPeerId: accountPeerId, price: price, ton: ton) else {
            return .fail(.insufficientBalance)
        }
        let bought: StarGift
        switch gift {
        case .generic:
            bought = gift
        case let .unique(unique):
            bought = .unique(flashgramLocalCopy(of: unique, ownerPeerId: recipientPeerId))
        }
        return postbox.transaction { transaction -> String in
            return flashgramRecipientName(transaction, recipientPeerId, accountPeerId: accountPeerId)
        }
        |> mapToSignal { name -> Signal<Void, NoError> in
            let date = Int32(Date().timeIntervalSince1970)
            let operation = FlashgramOperation(accountPeerId: accountPeerId, kind: ton ? .gram : .gifts, amount: -price, title: "Покупка: \(flashgramGiftTitle(bought)) → \(name)", date: date, peerId: recipientPeerId == accountPeerId ? nil : recipientPeerId)
            flashgramAddOperation(operation)
            let delivery = FlashgramGiftDelivery(operationId: operation.uid, accountPeerId: accountPeerId, gift: bought, senderPeerId: accountPeerId, recipientPeerId: recipientPeerId, text: text.flatMap { $0.isEmpty ? nil : $0 }, date: date, title: operation.title)
            return flashgramDeliverGifts(postbox: postbox, accountPeerId: accountPeerId, deliveries: [delivery])
        }
        |> castError(FlashgramPurchaseError.self)
    }
}

/// The same for a caller that only knows the listing's name and has agreed on the price.
func flashgramBuyListedGift(account: Account, slug: String, price: CurrencyAmount, recipientPeerId: PeerId, text: String?) -> Signal<Never, BuyStarGiftError> {
    return _internal_getUniqueStarGift(account: account, slug: slug)
    |> take(1)
    |> mapError { _ -> BuyStarGiftError in
        return .generic
    }
    |> mapToSignal { gift -> Signal<Never, BuyStarGiftError> in
        return flashgramBuyGift(account: account, gift: .unique(gift), price: price.amount.value, ton: price.currency == .ton, recipientPeerId: recipientPeerId, text: text)
        |> mapError { _ -> BuyStarGiftError in
            return .generic
        }
        |> ignoreValues
    }
}

/// Turns on the Premium badge of a profile on this device; for another person the card of the gift appears in the chat.
/// `usdCents` is what the card says a price in GRAM is worth.
public func flashgramBuyPremium(account: Account, months: Int32, price: Int64, ton: Bool, usdCents: Int64, recipientPeerId: PeerId, text: String?) -> Signal<Void, FlashgramPurchaseError> {
    let accountPeerId = account.peerId
    let postbox = account.postbox
    return deferred { () -> Signal<Void, FlashgramPurchaseError> in
        guard flashgramTakeFromBalance(accountPeerId: accountPeerId, price: price, ton: ton) else {
            return .fail(.insufficientBalance)
        }
        let date = Int32(Date().timeIntervalSince1970)
        return postbox.transaction { transaction -> (name: String, messageId: MessageId?) in
            let name = flashgramRecipientName(transaction, recipientPeerId, accountPeerId: accountPeerId)
            guard recipientPeerId != accountPeerId, recipientPeerId.namespace == Namespaces.Peer.CloudUser, transaction.getPeer(recipientPeerId) != nil else {
                return (name: name, messageId: nil)
            }
            let action: TelegramMediaActionType = .giftPremium(currency: ton ? "USD" : "XTR", amount: ton ? usdCents : price, days: flashgramPremiumDays(months: months), cryptoCurrency: ton ? "TON" : nil, cryptoAmount: ton ? price : nil, text: text.flatMap { $0.isEmpty ? nil : $0 }, entities: nil)
            let messageId = generateEphemeralLocalMessageId(peerId: recipientPeerId, transaction: transaction, namespace: Namespaces.Message.Local)
            let storeMessage = StoreMessage(id: messageId, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: date, flags: [], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: accountPeerId, text: "", attributes: [], media: [TelegramMediaAction(action: action)])
            let _ = transaction.addMessages([storeMessage], location: .Random)
            return (name: name, messageId: messageId)
        }
        |> map { result -> Void in
            let hadPremium = flashgramLocalProfile(recipientPeerId)?.premiumBadge == true
            flashgramUpdateLocalProfile(recipientPeerId, { profile in
                var profile = profile
                profile.premiumBadge = true
                return profile
            })
            flashgramAddOperation(FlashgramOperation(accountPeerId: accountPeerId, kind: ton ? .gram : .stars, amount: -price, title: "Покупка: Telegram Premium, \(months) мес. → \(result.name)", date: date, messageIds: [result.messageId].compactMap { $0 }, peerId: recipientPeerId == accountPeerId ? nil : recipientPeerId, premiumPeerId: hadPremium ? nil : recipientPeerId))
            return Void()
        }
        |> castError(FlashgramPurchaseError.self)
    }
}

/// The card tells months by their days: a year is 365, and every month is 30.
func flashgramPremiumDays(months: Int32) -> Int32 {
    return months / 12 * 365 + months % 12 * 30
}

/// Telegram's own payment form, paid from the stars of this device. Nil when the real balance is shown or the payment
/// is for something else: then Telegram goes on as usual.
func flashgramLocalPurchase(account: Account, source: BotPaymentInvoiceSource) -> Signal<SendBotPaymentResult, SendBotPaymentFormError>? {
    let accountPeerId = account.peerId
    let purchase: Signal<Void, FlashgramPurchaseError>
    switch source {
    case let .starGift(_, includeUpgrade, peerId, giftId, text, _):
        guard flashgramPaysLocally(accountPeerId: accountPeerId, ton: false) else {
            return nil
        }
        purchase = _internal_cachedStarGifts(postbox: account.postbox)
        |> take(1)
        |> castError(FlashgramPurchaseError.self)
        |> mapToSignal { list -> Signal<Void, FlashgramPurchaseError> in
            for case let .generic(gift) in list?.items ?? [] where gift.id == giftId {
                return flashgramBuyGift(account: account, gift: .generic(gift), price: gift.price + (includeUpgrade ? gift.upgradeStars ?? 0 : 0), ton: false, recipientPeerId: peerId, text: text)
            }
            return .fail(.insufficientBalance)
        }
    case let .starGiftResale(slug, toPeerId, isTon, _, text, _):
        guard flashgramPaysLocally(accountPeerId: accountPeerId, ton: isTon) else {
            return nil
        }
        purchase = _internal_getUniqueStarGift(account: account, slug: slug)
        |> take(1)
        |> mapError { _ -> FlashgramPurchaseError in
            return .insufficientBalance
        }
        |> mapToSignal { gift -> Signal<Void, FlashgramPurchaseError> in
            guard let price = gift.resellAmounts?.first(where: { $0.currency == (isTon ? .ton : .stars) }) else {
                return .fail(.insufficientBalance)
            }
            return flashgramBuyGift(account: account, gift: .unique(gift), price: price.amount.value, ton: isTon, recipientPeerId: toPeerId, text: text)
        }
    case let .premiumGift(peerId, option, text, _):
        guard flashgramPaysLocally(accountPeerId: accountPeerId, ton: false) else {
            return nil
        }
        purchase = flashgramBuyPremium(account: account, months: option.months, price: option.amount, ton: false, usdCents: 0, recipientPeerId: peerId, text: text)
    default:
        return nil
    }
    return purchase
    |> map { _ -> SendBotPaymentResult in
        return .done(receiptMessageId: nil, subscriptionPeerId: nil, uniqueStarGift: nil)
    }
    |> mapError { _ -> SendBotPaymentFormError in
        return .generic
    }
}
