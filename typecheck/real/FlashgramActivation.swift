import Foundation
import UIKit
import CryptoKit
import Security
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData

// Flashgram: asks the owner's bot for access and covers the app until there is some. The bot is asked with inline
// queries: Telegram itself tells it which account is asking, nothing appears in the chats, and no other server is used.

/// The bot's username; without it the app is open to everybody.
private let flashgramAccessBot: String = "VisualFlash_bot"
/// Checks the bot's signatures; the key that makes them is not in the app.
private let flashgramAccessPublicKey: String = "CdMB/32QtzYe7llwy2r7X8LkvbdX94mV7x+vlnmXHxU="

var flashgramRequiresAccess: Bool {
    return !flashgramAccessBot.isEmpty
}

private func flashgramIsSigned(_ text: Data, _ signature: Data) -> Bool {
    guard let keyData = Data(base64Encoded: flashgramAccessPublicKey), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
        return false
    }
    return key.isValidSignature(signature, for: text)
}

/// A random mark of this device. It is in the keychain, so it outlives the app.
private let flashgramDeviceMark: String = {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "flashgram.access",
        kSecAttrAccount as String: "device"
    ]
    var search = query
    search[kSecReturnData as String] = true
    var result: CFTypeRef?
    if SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data, let mark = String(data: data, encoding: .utf8), mark.count == 32 {
        return mark
    }
    let defaultsKey = "flashgram.accessDevice"
    let mark = UserDefaults.standard.string(forKey: defaultsKey) ?? UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    UserDefaults.standard.set(mark, forKey: defaultsKey)
    var insert = query
    insert[kSecValueData as String] = Data(mark.utf8)
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let _ = SecItemAdd(insert as CFDictionary, nil)
    return mark
}()

/// The licences of the accounts on this device. Used on the main queue.
private final class FlashgramLicenses {
    static let shared = FlashgramLicenses()

    private let key = "flashgram.licenses"
    private var licenses: [Int64: FlashgramLicense] = [:]

    private init() {
        for text in (UserDefaults.standard.dictionary(forKey: self.key) as? [String: String] ?? [:]).values {
            if let license = FlashgramLicense(text, isSigned: flashgramIsSigned) {
                self.licenses[license.accountId] = license
            }
        }
    }

    func license(_ context: AccountContext) -> FlashgramLicense? {
        let accountId = context.account.peerId.toInt64()
        guard let license = self.licenses[accountId], license.isValid(at: Int64(context.account.network.globalTime), accountId: accountId, device: flashgramDeviceMark) else {
            return nil
        }
        return license
    }

    /// nil takes the access away.
    func set(_ text: String?, accountId: Int64) {
        var texts = UserDefaults.standard.dictionary(forKey: self.key) as? [String: String] ?? [:]
        let license = text.flatMap { FlashgramLicense($0, isSigned: flashgramIsSigned) }
        texts["\(accountId)"] = license == nil ? nil : text
        self.licenses[accountId] = license
        UserDefaults.standard.set(texts, forKey: self.key)
    }
}

enum FlashgramAccessAction {
    case status
    case trial
    case offer
    case code(String)
    case move

    fileprivate var query: String {
        switch self {
        case .status:
            return "s \(flashgramDeviceMark)"
        case .trial:
            return "t \(flashgramDeviceMark)"
        case .offer:
            return "h \(flashgramDeviceMark)"
        case let .code(code):
            return "c \(flashgramDeviceMark) \(code)"
        case .move:
            return "m \(flashgramDeviceMark)"
        }
    }
}

private func flashgramAccessBotPeer(context: AccountContext) -> Signal<EnginePeer?, NoError> {
    return context.engine.peers.resolvePeerByName(name: flashgramAccessBot, referrer: nil)
    |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
        switch result {
        case .progress:
            return .complete()
        case let .result(peer):
            return .single(peer)
        }
    }
    |> take(1)
}

/// nil when there is no answer. A licence in the answer is saved, a refusal takes the saved one away.
private func flashgramAskForAccess(context: AccountContext, action: FlashgramAccessAction) -> Signal<FlashgramAccessReply?, NoError> {
    let accountPeerId = context.account.peerId
    let accountId = accountPeerId.toInt64()
    let answer = flashgramAccessBotPeer(context: context)
    |> mapToSignal { peer -> Signal<FlashgramAccessReply?, NoError> in
        guard let peer else {
            return .single(nil)
        }
        return context.engine.messages.requestChatContextResults(botId: peer.id, peerId: accountPeerId, query: action.query, offset: "")
        |> map { result -> FlashgramAccessReply? in
            guard let message = result?.results.results.first?.message, case let .text(text, _, _, _, _, _) = message else {
                return nil
            }
            return FlashgramAccessReply(text)
        }
        |> `catch` { _ -> Signal<FlashgramAccessReply?, NoError> in
            return .single(nil)
        }
    }
    return answer
    |> take(1)
    |> timeout(20.0, queue: Queue.mainQueue(), alternate: .single(nil))
    |> deliverOnMainQueue
    |> beforeNext { reply in
        if let reply {
            FlashgramLicenses.shared.set(reply.r == "ok" ? reply.license : nil, accountId: accountId)
        }
    }
}

/// The rows of the Flashgram menu.
func flashgramAccessRows(context: AccountContext, host: FlashgramMenuHost, rows: FlashgramMenuRows) {
    guard flashgramRequiresAccess else {
        return
    }
    rows.header("Доступ")
    if let license = FlashgramLicenses.shared.license(context) {
        rows.text("accessState", "\(license.title): \(license.subtitle).")
    } else {
        rows.text("accessState", "Открыт с другого аккаунта на этом устройстве.")
    }
    rows.button("accessCode", "Активировать код", { [weak host] in
        host?.edit("Код", "Срок нового кода прибавится к тому, что осталось.", value: "", placeholder: "XXXX-XXXX-XXXX", limit: 20, apply: { text in
            let code = flashgramCleanAccessCode(text)
            guard code.count == flashgramAccessCodeLength else {
                return "В коде 12 букв и цифр."
            }
            host?.run(flashgramAskForAccess(context: context, action: .code(code)), next: { reply in
                host?.refresh()
                if let reply {
                    host?.message(reply.errorText ?? (reply.r == "ok" ? "Код активирован." : reply.title))
                } else {
                    host?.message("Нет ответа от бота. Проверь интернет и попробуй ещё раз.")
                }
            })
            return nil
        })
    })
}

/// Covers the app while none of the accounts on this device has access. One for every opened account.
public final class FlashgramAccessGuard {
    private let context: AccountContext
    private let window: Window1
    private weak var navigationController: NavigationController?

    private var accounts: [(id: AccountRecordId, context: AccountContext)] = []
    private var accountsDisposable: Disposable?
    private let requestDisposable = MetaDisposable()
    private let chatDisposable = MetaDisposable()
    private var timer: SwiftSignalKit.Timer?

    private var controller: FlashgramAccessController?
    private var presentedAt: Double = 0.0
    private var isAsking = false
    private var nextCheck: Double = 0.0
    /// While the bot's chat is opened from the cover.
    private var isInChat = false
    private var chatOpeningEnd: Double = 0.0

    public init(context: AccountContext, window: Window1, navigationController: NavigationController) {
        self.context = context
        self.window = window
        self.navigationController = navigationController
        guard flashgramRequiresAccess else {
            return
        }
        self.accountsDisposable = (context.sharedContext.activeAccountContexts
        |> deliverOnMainQueue).start(next: { [weak self] value in
            self?.accounts = value.accounts.map { (id: $0.0, context: $0.1) }
        })
        let timer = SwiftSignalKit.Timer(timeout: 0.15, repeat: true, completion: { [weak self] in
            self?.update()
        }, queue: Queue.mainQueue())
        self.timer = timer
        timer.start()
    }

    deinit {
        self.accountsDisposable?.dispose()
        self.requestDisposable.dispose()
        self.chatDisposable.dispose()
        self.timer?.invalidate()
        if let controller = self.controller {
            Queue.mainQueue().async {
                controller.dismiss()
            }
        }
    }

    private func update() {
        guard let navigationController = self.navigationController, self.window.viewController === navigationController else {
            self.hide()
            return
        }
        let time = CACurrentMediaTime()
        let contexts = self.accounts.isEmpty ? [self.context] : self.accounts.map { $0.context }
        if let (licensed, license) = contexts.lazy.compactMap({ context in FlashgramLicenses.shared.license(context).flatMap { (context, $0) } }).first {
            self.hide()
            self.isInChat = false
            if time >= self.nextCheck && !self.isAsking && license.needsRefresh(at: Int64(licensed.account.network.globalTime)) {
                self.ask(licensed, .status, isSilent: true)
            }
            return
        }
        if self.isInChat {
            let isChatOnTop = (navigationController.topViewController as? ChatController)?.chatLocation.peerId == self.botPeerId && self.botPeerId != nil
            if isChatOnTop {
                self.chatOpeningEnd = 0.0
            }
            if isChatOnTop || time < self.chatOpeningEnd {
                self.hide()
                return
            }
            self.isInChat = false
            self.nextCheck = 0.0
        }
        self.show(navigationController: navigationController)
        if time >= self.nextCheck && !self.isAsking {
            self.ask(self.context, .status, isSilent: self.controller?.hasReply == true)
        }
    }

    private var botPeerId: EnginePeer.Id?

    private func show(navigationController: NavigationController) {
        if let controller = self.controller {
            // Something else could have removed it.
            if CACurrentMediaTime() < self.presentedAt + 2.0 || (controller.isViewLoaded && controller.view.superview != nil) {
                return
            }
            controller.dismiss()
        }
        navigationController.view.endEditing(true)
        let controller = FlashgramAccessController(presentationData: self.context.sharedContext.currentPresentationData.with { $0 })
        controller.accounts = self.accounts.filter { $0.context !== self.context }.count
        controller.perform = { [weak self] action in
            guard let self else {
                return
            }
            self.ask(self.context, action, isSilent: false)
        }
        controller.openChat = { [weak self] in
            self?.openChat()
        }
        controller.switchAccount = { [weak self] in
            guard let self else {
                return
            }
            // The next account on this device; with no other one, a new login.
            let ids = self.accounts.map { $0.id }
            if ids.count > 1, let index = self.accounts.firstIndex(where: { $0.context === self.context }) {
                self.context.sharedContext.switchToAccount(id: ids[(index + 1) % ids.count], fromSettingsController: nil, withChatListController: nil)
            } else {
                self.context.sharedContext.beginNewAuth(testingEnvironment: false)
            }
        }
        self.controller = controller
        self.presentedAt = CACurrentMediaTime()
        self.nextCheck = 0.0
        self.window.present(controller, on: .passcode)
    }

    private func hide() {
        if let controller = self.controller {
            self.controller = nil
            controller.dismiss()
        }
    }

    private func ask(_ context: AccountContext, _ action: FlashgramAccessAction, isSilent: Bool) {
        self.isAsking = true
        if !isSilent {
            self.controller?.setLoading(true)
        }
        self.requestDisposable.set(flashgramAskForAccess(context: context, action: action).start(next: { [weak self] reply in
            guard let self else {
                return
            }
            self.isAsking = false
            // The cover waits for the owner's answer; an open app only looks whether the access is still there.
            self.nextCheck = CACurrentMediaTime() + (self.controller == nil ? 300.0 : 20.0)
            if !isSilent {
                self.controller?.setLoading(false)
            }
            if reply != nil || !isSilent {
                self.controller?.setReply(reply, isSilent: isSilent)
            }
            self.update()
        }))
    }

    private func openChat() {
        guard let navigationController = self.navigationController else {
            return
        }
        self.controller?.setLoading(true)
        self.chatDisposable.set((flashgramAccessBotPeer(context: self.context)
        |> timeout(20.0, queue: Queue.mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue).start(next: { [weak self, weak navigationController] peer in
            guard let self, let navigationController else {
                return
            }
            self.controller?.setLoading(false)
            guard let peer else {
                self.controller?.setReply(nil, isSilent: false)
                return
            }
            self.botPeerId = peer.id
            self.isInChat = true
            self.chatOpeningEnd = CACurrentMediaTime() + 3.0
            self.context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: self.context, chatLocation: .peer(peer)))
        }))
    }
}
