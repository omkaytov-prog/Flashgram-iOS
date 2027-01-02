import Foundation
public func CACurrentMediaTime() -> Double { return 0 }
public struct Selector { public init() {} }
public struct UIEdgeInsets: Equatable { public var top: CGFloat = 0; public var left: CGFloat = 0; public var bottom: CGFloat = 0; public var right: CGFloat = 0; public init() {}; public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {} }
open class UITraitCollection: NSObject {}
open class UIResponder: NSObject { public var isFirstResponder: Bool { return false } }
public class CALayer: NSObject { public var cornerRadius: CGFloat = 0; public var masksToBounds = false }
open class UIView: UIResponder { public init(frame: CGRect) {}; public override init() {}; public required init?(coder: NSCoder) { return nil }
    public let layer = CALayer(); public var frame = CGRect.zero; public var bounds = CGRect.zero; public var backgroundColor: UIColor?; public var tintColor: UIColor!; public var isHidden = false; public var alpha: CGFloat = 1
    public var superview: UIView? { return nil }; public var accessibilityLabel: String?
    public func addSubview(_ view: UIView) {}; @discardableResult public func endEditing(_ force: Bool) -> Bool { return true }; public func sizeThatFits(_ size: CGSize) -> CGSize { return size } }
open class UIViewController: UIResponder { public var navigationController: UINavigationController? { return nil }; public var view: UIView! { return nil }; public var isViewLoaded: Bool { return false }; public required init(coder aDecoder: NSCoder) {}; public override init() {} }
open class UINavigationController: UIViewController { public var topViewController: UIViewController? { return nil } }
public final class UIPasteboard { public static let general = UIPasteboard(); public var string: String? }
public class UIColor: NSObject { public func withAlphaComponent(_ a: CGFloat) -> UIColor { return self } }
public class UIFont: NSObject {}
public class UIImage: NSObject { public init?(named: String, in bundle: Bundle?, compatibleWith: UITraitCollection?) { return nil } }
public class UIImageView: UIView { public var image: UIImage? }
public enum NSTextAlignment { case center; case left }
public class UILabel: UIView { public var font: UIFont!; public var textColor: UIColor!; public var numberOfLines = 1; public var textAlignment: NSTextAlignment = .left; public var text: String? }
public class UIScrollView: UIView { public enum KeyboardDismissMode { case interactive }; public enum ContentInsetAdjustmentBehavior { case never }; public var alwaysBounceVertical = false; public var keyboardDismissMode: KeyboardDismissMode = .interactive; public var contentInsetAdjustmentBehavior: ContentInsetAdjustmentBehavior = .never; public var contentSize = CGSize.zero; public func scrollRectToVisible(_ rect: CGRect, animated: Bool) {} }
public class UIControl: UIView { public struct Event: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let touchUpInside = Event(rawValue: 1); public static let editingChanged = Event(rawValue: 2) }; public struct State: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue } }
    public var isEnabled = true; public func addTarget(_ target: Any?, action: Selector, for event: Event) {} }
public class UIButton: UIControl { public enum ButtonType { case system }; public convenience init(type: ButtonType) { self.init() }; public var titleLabel: UILabel? { return nil }; public func setTitle(_ t: String?, for: State) {}; public func setTitleColor(_ c: UIColor?, for: State) {} }
public protocol UITextFieldDelegate: AnyObject { func textFieldShouldReturn(_ textField: UITextField) -> Bool }
public enum UITextAutocapitalizationType { case allCharacters }; public enum UITextAutocorrectionType { case no }; public enum UITextSpellCheckingType { case no }; public enum UIKeyboardType { case asciiCapable }; public enum UIKeyboardAppearance { case light }; public enum UIReturnKeyType { case done }
public class UITextField: UIControl { public var font: UIFont?; public var textColor: UIColor?; public var textAlignment: NSTextAlignment = .left; public var text: String?; public var attributedPlaceholder: NSAttributedString?; public weak var delegate: UITextFieldDelegate?
    public var autocapitalizationType = UITextAutocapitalizationType.allCharacters; public var autocorrectionType = UITextAutocorrectionType.no; public var spellCheckingType = UITextSpellCheckingType.no; public var keyboardType = UIKeyboardType.asciiCapable; public var keyboardAppearance = UIKeyboardAppearance.light; public var returnKeyType = UIReturnKeyType.done }
public class UIActivityIndicatorView: UIView { public enum Style { case medium }; public convenience init(style: Style) { self.init() }; public var color: UIColor!; public func startAnimating() {}; public func stopAnimating() {} }
public extension NSAttributedString.Key { static let font = NSAttributedString.Key("f"); static let foregroundColor = NSAttributedString.Key("c") }
