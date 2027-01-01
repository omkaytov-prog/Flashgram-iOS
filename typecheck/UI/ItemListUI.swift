import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
public typealias ItemListSectionId = Int32
public protocol ItemListItemTag { func isEqual(to other: ItemListItemTag) -> Bool }
public protocol Identifiable { associatedtype T: Hashable; var stableId: T { get } }
public final class ItemListPresentationData: Equatable { public init(_ data: PresentationData) {}; public static func ==(a: ItemListPresentationData, b: ItemListPresentationData) -> Bool { return true } }
public protocol ItemListNodeAnyEntry { var anyId: AnyHashable { get }; var tag: ItemListItemTag? { get }; func isLessThan(_ rhs: ItemListNodeAnyEntry) -> Bool; func isEqual(_ rhs: ItemListNodeAnyEntry) -> Bool; func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem }
public protocol ItemListNodeEntry: Comparable, Identifiable, ItemListNodeAnyEntry { var section: ItemListSectionId { get } }
public extension ItemListNodeEntry { var anyId: AnyHashable { return self.stableId }; func isLessThan(_ rhs: ItemListNodeAnyEntry) -> Bool { return self < (rhs as! Self) }; func isEqual(_ rhs: ItemListNodeAnyEntry) -> Bool { return self == (rhs as! Self) } }
public extension ItemListNodeEntry { var tag: ItemListItemTag? { return nil } }
public enum ItemListSystemStyle { case legacy; case glass }
public enum ItemListStyle { case plain; case blocks }
public enum ItemListTextItemText { case plain(String); case markdown(String) }
public enum ItemListActionKind { case generic; case destructive; case neutral; case disabled }
public enum ItemListActionAlignment { case natural; case center }
public class ItemListSectionHeaderItem: ListViewItem { public init(presentationData: ItemListPresentationData, text: String, badge: String? = nil, multiline: Bool = false, sectionId: ItemListSectionId, tag: ItemListItemTag? = nil) {} }
public class ItemListTextItem: ListViewItem { public init(presentationData: ItemListPresentationData, text: ItemListTextItemText, sectionId: ItemListSectionId, style: ItemListStyle = .blocks) {} }
public class ItemListSwitchItem: ListViewItem { public init(presentationData: ItemListPresentationData, systemStyle: ItemListSystemStyle = .legacy, icon: UIImage? = nil, title: String, text: String? = nil, value: Bool, enabled: Bool = true, sectionId: ItemListSectionId, style: ItemListStyle, updated: @escaping (Bool) -> Void, activatedWhileDisabled: @escaping () -> Void = {}, action: (() -> Void)? = nil, tag: ItemListItemTag? = nil) {} }
public class ItemListActionItem: ListViewItem { public init(presentationData: ItemListPresentationData, systemStyle: ItemListSystemStyle = .legacy, title: String, kind: ItemListActionKind, alignment: ItemListActionAlignment, sectionId: ItemListSectionId, style: ItemListStyle, action: @escaping () -> Void, longTapAction: (() -> Void)? = nil, clearHighlightAutomatically: Bool = true, tag: Any? = nil) {} }
public class ItemListDisclosureItem: ListViewItem { public init(presentationData: ItemListPresentationData, systemStyle: ItemListSystemStyle = .legacy, icon: UIImage? = nil, title: String, enabled: Bool = true, label: String, sectionId: ItemListSectionId, style: ItemListStyle, action: (() -> Void)?, clearHighlightAutomatically: Bool = true, tag: ItemListItemTag? = nil) {} }
public final class UIImage {}
public struct ItemListBackButton: Equatable { public init(title: String) {} }
public struct ItemListNavigationButton {}
public enum ItemListControllerTitle: Equatable { case text(String) }
public struct ItemListControllerState { public init(presentationData: ItemListPresentationData, title: ItemListControllerTitle, leftNavigationButton: ItemListNavigationButton?, rightNavigationButton: ItemListNavigationButton?, secondaryRightNavigationButton: ItemListNavigationButton? = nil, backNavigationButton: ItemListBackButton?, animateChanges: Bool = true) {} }
public final class ItemListNodeState { public init<T: ItemListNodeEntry>(presentationData: ItemListPresentationData, entries: [T], style: ItemListStyle, crossfadeState: Bool = false, animateChanges: Bool = true, scrollEnabled: Bool = true) {} }
open class ItemListController: ViewController {
    public func setReorderEntry<T: ItemListNodeEntry>(_ f: @escaping (Int, Int, [T]) -> Signal<Bool, NoError>) {}
    public func setReorderCompleted<T: ItemListNodeEntry>(_ f: @escaping ([T]) -> Void) {}
}
public enum ItemListCheckboxItemStyle { case left; case right }
public enum ItemListCheckboxItemColor { case accent; case secondary }
public class ItemListCheckboxItem: ListViewItem { public enum IconPlacement { case `default`; case check }; public enum TextColor { case primary; case accent }
    public init(presentationData: ItemListPresentationData, systemStyle: ItemListSystemStyle = .legacy, icon: UIImage? = nil, iconSize: CGSize? = nil, iconPlacement: IconPlacement = .default, title: String, subtitle: String? = nil, style: ItemListCheckboxItemStyle, color: ItemListCheckboxItemColor = .accent, textColor: TextColor = .primary, checked: Bool, enabled: Bool = true, zeroSeparatorInsets: Bool, sectionId: ItemListSectionId, action: @escaping () -> Void, deleteAction: (() -> Void)? = nil, tag: Any? = nil) {} }
