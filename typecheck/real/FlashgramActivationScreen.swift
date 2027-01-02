import Foundation
import UIKit
import Display
import AppBundle
import TelegramCore
import TelegramPresentationData

// Flashgram: the screen over the app where a code is entered. It looks like Telegram's own login.

final class FlashgramAccessController: ViewController {
    private let presentationData: PresentationData
    private var content: FlashgramAccessView?

    /// The number of other accounts on this device.
    var accounts: Int = 0
    var perform: ((FlashgramAccessAction) -> Void)?
    var openChat: (() -> Void)?
    var switchAccount: (() -> Void)?

    private(set) var hasReply = false

    init(presentationData: PresentationData) {
        self.presentationData = presentationData
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
        self.supportedOrientations = ViewControllerSupportedOrientations(regularSize: .all, compactSize: .portrait)
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func displayNodeDidLoad() {
        super.displayNodeDidLoad()

        self.displayNode.backgroundColor = self.presentationData.theme.list.plainBackgroundColor
        let content = FlashgramAccessView(theme: self.presentationData.theme, hasOtherAccounts: self.accounts != 0)
        content.perform = { [weak self] action in
            self?.perform?(action)
        }
        content.openChat = { [weak self] in
            self?.openChat?()
        }
        content.switchAccount = { [weak self] in
            self?.switchAccount?()
        }
        self.content = content
        self.displayNode.view.addSubview(content)
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        guard let content = self.content else {
            return
        }
        transition.updateFrame(view: content, frame: CGRect(origin: CGPoint(), size: layout.size))
        content.updateInsets(top: layout.statusBarHeight ?? 20.0, bottom: max(layout.inputHeight ?? 0.0, layout.intrinsicInsets.bottom), side: max(layout.safeInsets.left, layout.safeInsets.right))
    }

    func setLoading(_ value: Bool) {
        self.content?.setLoading(value)
    }

    /// nil when the bot did not answer.
    func setReply(_ reply: FlashgramAccessReply?, isSilent: Bool) {
        if reply != nil {
            self.hasReply = true
        }
        self.content?.setReply(reply, isSilent: isSilent)
    }
}

private final class FlashgramAccessView: UIView, UITextFieldDelegate {
    private let theme: PresentationTheme
    private let hasOtherAccounts: Bool

    private let scrollView = UIScrollView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()
    private let fieldBackground = UIView()
    private let field = UITextField()
    private let errorLabel = UILabel()
    private let codeButton = UIButton(type: .system)
    private let freeButton = UIButton(type: .system)
    private let buyButton = UIButton(type: .system)
    private let accountButton = UIButton(type: .system)
    private let indicator: UIActivityIndicatorView

    var perform: ((FlashgramAccessAction) -> Void)?
    var openChat: (() -> Void)?
    var switchAccount: (() -> Void)?

    private var reply: FlashgramAccessReply?
    private var isLoading = false
    private var insets = UIEdgeInsets()

    init(theme: PresentationTheme, hasOtherAccounts: Bool) {
        self.theme = theme
        self.hasOtherAccounts = hasOtherAccounts
        self.indicator = UIActivityIndicatorView(style: .medium)

        super.init(frame: CGRect())

        self.backgroundColor = theme.list.plainBackgroundColor
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.keyboardDismissMode = .interactive
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.addSubview(self.scrollView)

        self.iconView.image = UIImage(named: "FlashOrange", in: getAppBundle(), compatibleWith: nil)
        self.iconView.layer.cornerRadius = 26.0
        self.iconView.layer.masksToBounds = true

        self.titleLabel.font = Font.bold(28.0)
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.textLabel.font = Font.regular(16.0)
        self.textLabel.textColor = theme.list.itemSecondaryTextColor
        self.errorLabel.font = Font.regular(14.0)
        self.errorLabel.textColor = theme.list.itemDestructiveColor
        for label in [self.titleLabel, self.textLabel, self.errorLabel] {
            label.numberOfLines = 0
            label.textAlignment = .center
        }

        self.fieldBackground.backgroundColor = theme.list.itemInputField.backgroundColor
        self.fieldBackground.layer.cornerRadius = 14.0
        self.field.font = Font.monospace(22.0)
        self.field.textColor = theme.list.itemPrimaryTextColor
        self.field.tintColor = theme.list.itemAccentColor
        self.field.textAlignment = .center
        self.field.autocapitalizationType = .allCharacters
        self.field.autocorrectionType = .no
        self.field.spellCheckingType = .no
        self.field.keyboardType = .asciiCapable
        self.field.keyboardAppearance = theme.rootController.keyboardColor.keyboardAppearance
        self.field.returnKeyType = .done
        self.field.attributedPlaceholder = NSAttributedString(string: "XXXX-XXXX-XXXX", attributes: [.font: Font.monospace(22.0), .foregroundColor: theme.list.itemPlaceholderTextColor])
        self.field.accessibilityLabel = "Код"
        self.field.delegate = self
        self.field.addTarget(self, action: Selector(), for: .editingChanged)

        self.codeButton.setTitle("Активировать", for: [])
        self.codeButton.backgroundColor = theme.list.itemCheckColors.fillColor
        self.codeButton.setTitleColor(theme.list.itemCheckColors.foregroundColor, for: [])
        self.codeButton.titleLabel?.font = Font.semibold(17.0)
        self.codeButton.layer.cornerRadius = 25.0
        self.freeButton.backgroundColor = theme.list.itemAccentColor.withAlphaComponent(0.12)
        self.freeButton.setTitleColor(theme.list.itemAccentColor, for: [])
        self.freeButton.titleLabel?.font = Font.semibold(17.0)
        self.freeButton.layer.cornerRadius = 25.0
        self.buyButton.setTitle("Купить у владельца", for: [])
        self.buyButton.setTitleColor(theme.list.itemAccentColor, for: [])
        self.buyButton.titleLabel?.font = Font.regular(17.0)
        self.accountButton.setTitle(hasOtherAccounts ? "Сменить аккаунт" : "Войти в другой аккаунт", for: [])
        self.accountButton.setTitleColor(theme.list.itemSecondaryTextColor, for: [])
        self.accountButton.titleLabel?.font = Font.regular(15.0)
        self.codeButton.addTarget(self, action: Selector(), for: .touchUpInside)
        self.freeButton.addTarget(self, action: Selector(), for: .touchUpInside)
        self.buyButton.addTarget(self, action: Selector(), for: .touchUpInside)
        self.accountButton.addTarget(self, action: Selector(), for: .touchUpInside)
        self.indicator.color = theme.list.itemSecondaryTextColor

        self.fieldBackground.addSubview(self.field)
        for view in [self.iconView, self.titleLabel, self.textLabel, self.fieldBackground, self.errorLabel, self.codeButton, self.freeButton, self.buyButton, self.accountButton, self.indicator] as [UIView] {
            self.scrollView.addSubview(view)
        }
        self.titleLabel.text = "Flashgram"
        self.textLabel.text = "Проверяем доступ…"
        self.updateState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var code: String {
        return flashgramCleanAccessCode(self.field.text ?? "")
    }

    /// Nothing can be chosen before the first answer; without an answer the button asks again.
    private var hasNoAnswer = false

    func setLoading(_ value: Bool) {
        self.isLoading = value
        self.updateState()
    }

    func setReply(_ reply: FlashgramAccessReply?, isSilent: Bool) {
        if let reply {
            self.hasNoAnswer = false
            self.reply = reply
            self.titleLabel.text = reply.title
            self.textLabel.text = reply.text
            if !isSilent {
                self.errorLabel.text = reply.errorText
            }
        } else if !isSilent {
            self.hasNoAnswer = self.reply == nil
            self.errorLabel.text = "Нет ответа. Проверьте интернет и попробуйте ещё раз."
            if self.hasNoAnswer {
                self.textLabel.text = "Не получилось проверить доступ."
            }
        }
        self.updateState()
    }

    private func updateState() {
        let hasCode = self.reply.map { $0.r == "none" || $0.r == "expired" } ?? false
        self.fieldBackground.isHidden = !hasCode
        if hasCode {
            self.codeButton.setTitle("Активировать", for: [])
        } else if self.reply?.r == "devices" {
            self.codeButton.setTitle("Перенести сюда", for: [])
        } else {
            self.codeButton.setTitle("Попробовать ещё раз", for: [])
        }
        self.codeButton.isHidden = !hasCode && self.reply?.r != "devices" && !self.hasNoAnswer
        let codeEnabled = !self.isLoading && (!hasCode || self.code.count == flashgramAccessCodeLength)
        self.codeButton.isEnabled = codeEnabled
        self.codeButton.alpha = codeEnabled ? 1.0 : 0.5

        let offer = self.reply?.offer ?? 0
        let trial = self.reply?.trial ?? 0
        self.freeButton.isHidden = !hasCode || (offer == 0 && trial == 0) || (offer == 0 && self.reply?.review == true)
        self.freeButton.setTitle(offer != 0 ? "Забрать подарок: \(flashgramDaysText(offer))" : "Попробовать бесплатно: \(flashgramDaysText(trial))", for: [])
        self.freeButton.isEnabled = !self.isLoading
        self.freeButton.alpha = self.isLoading ? 0.5 : 1.0
        self.buyButton.isHidden = self.reply == nil
        self.buyButton.setTitle(hasCode ? "Купить у владельца" : "Написать владельцу", for: [])
        self.buyButton.isEnabled = !self.isLoading
        self.accountButton.isEnabled = !self.isLoading
        if self.isLoading || (self.reply == nil && !self.hasNoAnswer) {
            self.indicator.startAnimating()
        } else {
            self.indicator.stopAnimating()
        }
        self.layoutContent()
    }

    func updateInsets(top: CGFloat, bottom: CGFloat, side: CGFloat) {
        let insets = UIEdgeInsets(top: top, left: side, bottom: bottom, right: side)
        let keyboardAppeared = bottom > self.insets.bottom
        self.insets = insets
        self.layoutContent()
        if keyboardAppeared && self.field.isFirstResponder {
            self.scrollView.scrollRectToVisible(self.codeButton.frame.insetBy(dx: 0.0, dy: -12.0), animated: true)
        }
    }

    private func layoutContent() {
        let size = self.bounds.size
        guard size.width > 0.0 else {
            return
        }
        self.scrollView.frame = self.bounds
        let width = min(360.0, size.width - self.insets.left - self.insets.right - 48.0)
        let x = (size.width - width) / 2.0

        var views: [(view: UIView, height: CGFloat, spacing: CGFloat)] = [(self.iconView, 112.0, 0.0)]
        for (label, spacing) in [(self.titleLabel, 22.0), (self.textLabel, 10.0)] as [(UILabel, CGFloat)] {
            views.append((label, ceil(label.sizeThatFits(CGSize(width: width, height: 1000.0)).height), spacing))
        }
        views.append((self.fieldBackground, 54.0, 26.0))
        views.append((self.errorLabel, (self.errorLabel.text ?? "").isEmpty ? 0.0 : ceil(self.errorLabel.sizeThatFits(CGSize(width: width, height: 1000.0)).height), (self.errorLabel.text ?? "").isEmpty ? 0.0 : 10.0))
        views.append((self.codeButton, 50.0, 16.0))
        views.append((self.freeButton, 50.0, 10.0))
        views.append((self.buyButton, 44.0, 8.0))
        views.append((self.accountButton, 40.0, 0.0))
        views.append((self.indicator, 24.0, 8.0))
        // The place of the indicator stays, so nothing jumps while it turns.
        let shown = views.filter { !$0.view.isHidden || $0.view === self.indicator }
        let contentHeight = shown.reduce(0.0, { $0 + $1.height + $1.spacing })
        let areaHeight = size.height - self.insets.top - self.insets.bottom
        var y = self.insets.top + max(24.0, floor((areaHeight - contentHeight) * 0.4))
        for item in shown {
            y += item.spacing
            if item.view === self.iconView {
                item.view.frame = CGRect(x: floor((size.width - item.height) / 2.0), y: y, width: item.height, height: item.height)
            } else {
                item.view.frame = CGRect(x: x, y: y, width: width, height: item.height)
            }
            y += item.height
        }
        self.field.frame = self.fieldBackground.bounds.insetBy(dx: 12.0, dy: 0.0)
        self.scrollView.contentSize = CGSize(width: size.width, height: max(size.height, y + 24.0 + self.insets.bottom))
    }

    private func codeChanged() {
        self.field.text = flashgramAccessCodeText(self.code)
        self.errorLabel.text = nil
        self.updateState()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.codePressed()
        return false
    }

    private func codePressed() {
        guard self.codeButton.isEnabled, !self.codeButton.isHidden else {
            return
        }
        self.endEditing(true)
        self.errorLabel.text = nil
        switch self.reply?.r {
        case "none", "expired":
            self.perform?(.code(self.code))
        case "devices":
            self.perform?(.move)
        default:
            self.perform?(.status)
        }
    }

    private func freePressed() {
        self.endEditing(true)
        self.errorLabel.text = nil
        self.perform?((self.reply?.offer ?? 0) != 0 ? .offer : .trial)
    }

    private func buyPressed() {
        self.endEditing(true)
        self.errorLabel.text = nil
        self.openChat?()
    }

    private func accountPressed() {
        self.endEditing(true)
        self.switchAccount?()
    }
}

/// "1 день", "3 дня", "7 дней".
private func flashgramDaysText(_ days: Int) -> String {
    let tens = days % 100
    switch days % 10 {
    case 1 where tens != 11:
        return "\(days) день"
    case 2 ... 4 where tens < 12 || tens > 14:
        return "\(days) дня"
    default:
        return "\(days) дней"
    }
}
