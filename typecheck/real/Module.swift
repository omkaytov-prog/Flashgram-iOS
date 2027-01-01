// Stand-ins for what the screens use from their own module.
import Foundation
import UIKit
import Display
import AccountContext
import TelegramCore
import TelegramPresentationData
import ItemListUI
struct ChatListFilterPresetListItemEditing: Equatable { let editable: Bool; let editing: Bool; let revealed: Bool }
final class ChatListFilterPresetListItem: ListViewItem {
    init(context: AccountContext, presentationData: ItemListPresentationData, systemStyle: ItemListSystemStyle, preset: ChatListFilter, title: ChatFolderTitle, label: String, tagColor: UIColor?, editing: ChatListFilterPresetListItemEditing, canBeReordered: Bool, canBeDeleted: Bool, isAllChats: Bool, isDisabled: Bool, sectionId: ItemListSectionId, action: @escaping () -> Void, setItemWithRevealedOptions: @escaping (Int32?, Int32?) -> Void, remove: @escaping () -> Void) {}
}
