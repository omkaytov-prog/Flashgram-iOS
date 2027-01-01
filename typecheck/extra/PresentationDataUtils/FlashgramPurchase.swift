import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData

// Flashgram: the dialogs of what is bought with the balances of this device.

private func flashgramAmountText(_ amount: Int64, ton: Bool) -> String {
    guard ton else {
        return "\(amount) ⭐️"
    }
    let whole = amount / 1_000_000_000
    var fraction = String(format: "%09lld", amount % 1_000_000_000)
    while fraction.hasSuffix("0") {
        fraction.removeLast()
    }
    return fraction.isEmpty ? "\(whole) GRAM" : "\(whole),\(fraction) GRAM"
}

/// Says how much is missing and offers the screen where the balance of this device is set.
public func flashgramPresentInsufficientBalance(context: AccountContext, required: Int64, ton: Bool, present: (ViewController) -> Void, push: @escaping (ViewController) -> Void) {
    let balance = flashgramLocalBalance(accountPeerId: context.account.peerId, ton: ton) ?? 0
    present(textAlertController(
        context: context,
        title: ton ? "Не хватает GRAM" : "Не хватает звёзд",
        text: "Нужно \(flashgramAmountText(required, ton: ton)), на балансе этого устройства \(flashgramAmountText(balance, ton: ton)).",
        actions: [
            TextAlertAction(type: .genericAction, title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: "Пополнить", action: {
                push(context.sharedContext.makeFlashgramScreen(context: context, screen: .money))
            })
        ]
    ))
}

/// What Telegram asks for Premium in stars; it has no such price for a single month.
public func flashgramPremiumStars(months: Int32) -> Int64 {
    switch months {
    case 3:
        return 1000
    case 6:
        return 1500
    case 12...:
        return Int64(months) * 2500 / 12
    default:
        return Int64(max(months, 1)) * 400
    }
}

/// Offers Premium for the balances of this device. `openReal` is Telegram's own purchase, `started` comes before the
/// purchase and `finished` after it, with whether it went through.
public func flashgramPresentPremiumPurchase(context: AccountContext, recipientPeerId: EnginePeer.Id, months: Int32, stars: Int64?, text: String?, openReal: (() -> Void)?, present: @escaping (ViewController) -> Void, push: @escaping (ViewController) -> Void, started: @escaping () -> Void, finished: @escaping (Bool) -> Void) {
    let accountPeerId = context.account.peerId
    let rates = FlashgramRates(context: context)
    let starsPrice = stars ?? flashgramPremiumStars(months: months)
    let buy: (Bool) -> Void = { ton in
        let price = ton ? rates.grams(stars: starsPrice) : starsPrice
        guard let balance = flashgramLocalBalance(accountPeerId: accountPeerId, ton: ton), balance >= price else {
            flashgramPresentInsufficientBalance(context: context, required: price, ton: ton, present: present, push: push)
            return
        }
        started()
        let _ = (flashgramBuyPremium(account: context.account, months: months, price: price, ton: ton, usdCents: Int64(Double(starsPrice) * rates.usdPerThousandStars / 10.0), recipientPeerId: recipientPeerId, text: text)
        |> deliverOnMainQueue).startStandalone(error: { _ in
            finished(false)
        }, completed: {
            context.starsContext?.load(force: true)
            context.tonContext?.load(force: true)
            finished(true)
        })
    }
    var actions: [TextAlertAction] = []
    for ton in [false, true] where flashgramPaysLocally(accountPeerId: accountPeerId, ton: ton) {
        actions.append(TextAlertAction(type: .defaultAction, title: "За \(flashgramAmountText(ton ? rates.grams(stars: starsPrice) : starsPrice, ton: ton))", action: {
            buy(ton)
        }))
    }
    if let openReal {
        actions.append(TextAlertAction(type: .genericAction, title: "Обычная покупка в Telegram", action: openReal))
    }
    actions.append(TextAlertAction(type: .genericAction, title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Cancel, action: {}))
    present(textAlertController(
        context: context,
        title: "Telegram Premium, \(months) мес.",
        text: "Спишется с баланса этого устройства. Premium появится только у тебя на экране, настоящая оплата не пройдёт.",
        actions: actions,
        actionLayout: .vertical
    ))
}
