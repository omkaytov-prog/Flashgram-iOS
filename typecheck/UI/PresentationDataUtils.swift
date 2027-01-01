import Foundation
import Display
import AccountContext
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
public extension ItemListController { convenience init<ItemGenerationArguments>(context: AccountContext, state: Signal<(ItemListControllerState, (ItemListNodeState, ItemGenerationArguments)), NoError>, hideNavigationBarBackground: Bool = false) { self.init() } }
public func textAlertController(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>)? = nil, title: String?, text: String, actions: [TextAlertAction], actionLayout: TextAlertContentActionLayout = .horizontal, allowInputInset: Bool = true) -> ViewController { fatalError() }
