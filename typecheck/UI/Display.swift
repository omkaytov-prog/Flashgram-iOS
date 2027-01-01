import Foundation
import UIKit
public enum PresentationContextType { case current; case window(PresentationSurfaceLevel) }
public enum PresentationSurfaceLevel { case root }
open class ViewController: UIViewController {
    open func present(_ controller: ViewController, in context: PresentationContextType, with arguments: Any? = nil, blockInteraction: Bool = false, completion: @escaping () -> Void = {}) {}
    open func dismiss(completion: (() -> Void)? = nil) {}
}
open class NavigationController: UINavigationController { public func pushViewController(_ controller: ViewController) {} }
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
