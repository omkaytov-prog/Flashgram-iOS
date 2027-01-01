import Foundation
import TelegramCore

public extension FlashgramRates {
    /// What Telegram's settings give now.
    init(context: AccountContext) {
        let configuration = StarsSubscriptionConfiguration.with(appConfiguration: context.currentAppConfiguration.with { $0 })
        self.init(usdPerThousandStars: Double(configuration.usdWithdrawRate) / 100.0, usdPerGram: configuration.tonUsdRate)
    }
}

/// Whether anything is paid from a balance of this device.
public func flashgramPaysLocally(context: AccountContext) -> Bool {
    let accountPeerId = context.account.peerId
    return flashgramPaysLocally(accountPeerId: accountPeerId, ton: false) || flashgramPaysLocally(accountPeerId: accountPeerId, ton: true)
}
