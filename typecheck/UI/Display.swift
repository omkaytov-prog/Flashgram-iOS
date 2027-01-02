import Foundation
import UIKit
public enum PresentationContextType { case current; case window(PresentationSurfaceLevel) }
public enum PresentationSurfaceLevel { case root; case passcode }
public protocol ContainableController: AnyObject {}
public class NavigationBarPresentationData {}
public enum StatusBarStyle { case Black }
public final class StatusBar { public var statusBarStyle: StatusBarStyle = .Black }
public final class ASDisplayNode { public var backgroundColor: UIColor?; public var view: UIView { return UIView() } }
public struct ViewControllerSupportedOrientations { public init(regularSize: Mask, compactSize: Mask) {}; public enum Mask { case all; case portrait } }
public struct ContainerViewLayout { public var size: CGSize; public var intrinsicInsets: UIEdgeInsets; public var safeInsets: UIEdgeInsets; public var statusBarHeight: CGFloat?; public var inputHeight: CGFloat? }
public enum ContainedViewLayoutTransition { case immediate; public func updateFrame(view: UIView, frame: CGRect) {} }
public enum Font { public static func bold(_ s: CGFloat) -> UIFont { return UIFont() }; public static func regular(_ s: CGFloat) -> UIFont { return UIFont() }; public static func semibold(_ s: CGFloat) -> UIFont { return UIFont() }; public static func monospace(_ s: CGFloat) -> UIFont { return UIFont() } }
public class Window1 { public var viewController: ContainableController?; public func present(_ controller: ContainableController, on level: PresentationSurfaceLevel, blockInteraction: Bool = false, completion: @escaping () -> Void = {}) {} }
open class ViewController: UIViewController, ContainableController {
    public init(navigationBarPresentationData: NavigationBarPresentationData?) { super.init() }; public required init(coder aDecoder: NSCoder) { super.init(coder: aDecoder) }; public convenience override init() { self.init(navigationBarPresentationData: nil) }
    public let statusBar = StatusBar(); public var displayNode: ASDisplayNode { return ASDisplayNode() }; public var supportedOrientations = ViewControllerSupportedOrientations(regularSize: .all, compactSize: .portrait)
    open func displayNodeDidLoad() {}; open func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {}
    open func present(_ controller: ViewController, in context: PresentationContextType, with arguments: Any? = nil, blockInteraction: Bool = false, completion: @escaping () -> Void = {}) {}
    open func dismiss(completion: (() -> Void)? = nil) {}
}
open class NavigationController: UINavigationController, ContainableController { public func pushViewController(_ controller: ViewController) {} }
public protocol ListViewItem {}
public protocol ActionSheetItem {}
public enum ActionSheetButtonColor { case accent; case destructive; case disabled }
public enum ActionSheetButtonFont { case `default`; case bold }
public class ActionSheetButtonItem: ActionSheetItem { public init(title: String, color: ActionSheetButtonColor = .accent, font: ActionSheetButtonFont = .default, enabled: Bool = true, action: @escaping () -> Void) {} }
public class ActionSheetTextItem: ActionSheetItem { public enum Font { case `default` }; public init(title: String, font: Font = .default, parseMarkdown: Bool = true) {} }
public final class ActionSheetItemGroup { public init(items: [ActionSheetItem], leadingVisibleNodeCount: CGFloat? = nil) {} }
open class ActionSheetController: ViewController { public func dismissAnimated() {}; public func setItemGroups(_ groups: [ActionSheetItemGroup]) {} }
public enum TextAlertActionType { case genericAction; case defaultAction; case destructiveAction; case defaultDestructiveAction }
public struct TextAlertAction { public init(type: TextAlertActionType, title: String, action: @escaping () -> Void) {} }

public enum TextAlertContentActionLayout { case horizontal; case vertical }
