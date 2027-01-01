import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import AccountContext
import TelegramCore
import PromptUI
import PresentationDataUtils

// Flashgram: one kind of list for all the Flashgram screens. A screen describes its rows; they are built again after
// every change of the local data.

struct FlashgramMenuRow {
    enum Kind: Equatable {
        case header
        case text
        case toggle(Bool)
        case link(String)
        case button
        case destructive
        case check(Bool)
        case movable(isRevealed: Bool)
    }

    let id: String
    let section: Int32
    let kind: Kind
    let title: String
    let action: () -> Void
    let toggled: (Bool) -> Void
}

/// Collects the rows of a screen; a header starts a new section.
final class FlashgramMenuRows {
    private(set) var rows: [FlashgramMenuRow] = []
    private var section: Int32 = 0

    private func add(_ id: String, _ kind: FlashgramMenuRow.Kind, _ title: String, action: @escaping () -> Void = {}, toggled: @escaping (Bool) -> Void = { _ in }) {
        self.rows.append(FlashgramMenuRow(id: id, section: self.section, kind: kind, title: title, action: action, toggled: toggled))
    }

    func header(_ title: String) {
        self.section += 1
        self.add("header\(self.section)", .header, title.uppercased())
    }

    func text(_ id: String, _ title: String) {
        self.add(id, .text, title)
    }

    func toggle(_ id: String, _ title: String, _ value: Bool, _ toggled: @escaping (Bool) -> Void) {
        self.add(id, .toggle(value), title, toggled: toggled)
    }

    func link(_ id: String, _ title: String, _ label: String = "", _ action: @escaping () -> Void) {
        self.add(id, .link(label), title, action: action)
    }

    func button(_ id: String, _ title: String, _ action: @escaping () -> Void) {
        self.add(id, .button, title, action: action)
    }

    func destructive(_ id: String, _ title: String, _ action: @escaping () -> Void) {
        self.add(id, .destructive, title, action: action)
    }

    func check(_ id: String, _ title: String, _ value: Bool, _ action: @escaping () -> Void) {
        self.add(id, .check(value), title, action: action)
    }

    /// Rows the user drags into an order and deletes; `removed` also gets the tap on Delete.
    func movable(_ host: FlashgramMenuHost, _ items: [(id: String, title: String)], moved: @escaping ([String]) -> Void, removed: @escaping (String) -> Void) {
        var items = items
        if let order = host.order {
            var places: [String: Int] = [:]
            for (index, id) in order.enumerated() {
                places[id] = index
            }
            items.sort(by: { (places[$0.id] ?? Int.max) < (places[$1.id] ?? Int.max) })
        }
        host.moved = moved
        for item in items {
            self.add(item.id, .movable(isRevealed: host.revealedId == item.id), item.title, action: {
                removed(item.id)
            })
        }
    }
}

private struct FlashgramMenuEntry: ItemListNodeEntry {
    let index: Int
    let row: FlashgramMenuRow

    var section: ItemListSectionId {
        return self.row.section
    }

    var stableId: String {
        return self.row.id
    }

    static func ==(lhs: FlashgramMenuEntry, rhs: FlashgramMenuEntry) -> Bool {
        return lhs.index == rhs.index && lhs.row.id == rhs.row.id && lhs.row.section == rhs.row.section && lhs.row.kind == rhs.row.kind && lhs.row.title == rhs.row.title
    }

    static func <(lhs: FlashgramMenuEntry, rhs: FlashgramMenuEntry) -> Bool {
        return lhs.index < rhs.index
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let row = self.row
        // The list keeps an unchanged row with its old closures, so a tap asks the screen for the row of now.
        let current: () -> FlashgramMenuRow = { [weak host = arguments as? FlashgramMenuHost] in
            return host?.rows[row.id] ?? row
        }
        switch row.kind {
        case .header:
            return ItemListSectionHeaderItem(presentationData: presentationData, text: row.title, sectionId: self.section)
        case .text:
            return ItemListTextItem(presentationData: presentationData, text: .plain(row.title), sectionId: self.section)
        case let .toggle(value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: row.title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                current().toggled(value)
            })
        case let .link(label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: row.title, label: label, sectionId: self.section, style: .blocks, action: {
                current().action()
            })
        case .button, .destructive:
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: row.title, kind: row.kind == .destructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                current().action()
            })
        case let .check(value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: row.title, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                current().action()
            })
        case let .movable(isRevealed):
            // The row of the folder list: it has both the handle to drag and the button to delete.
            let host = arguments as! FlashgramMenuHost
            return ChatListFilterPresetListItem(context: host.context, presentationData: presentationData, systemStyle: .glass, preset: .allChats, title: ChatFolderTitle(text: row.title, entities: [], enableAnimations: false), label: "", tagColor: nil, editing: ChatListFilterPresetListItemEditing(editable: true, editing: true, revealed: isRevealed), canBeReordered: true, canBeDeleted: true, isAllChats: false, isDisabled: false, sectionId: self.section, action: {}, setItemWithRevealedOptions: { [weak host] value, _ in
                host?.setRevealed(row.id, value != nil)
            }, remove: {
                current().action()
            })
        }
    }
}

/// What the rows of a screen act through: the screen itself, its dialogs and its one request at a time.
final class FlashgramMenuHost {
    let context: AccountContext
    fileprivate weak var controller: ViewController?
    fileprivate let refreshPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    private let disposable = MetaDisposable()
    private(set) var status: String = ""
    // The rows of now by id.
    fileprivate var rows: [String: FlashgramMenuRow] = [:]
    // The order of the movable rows while one is dragged, and the one that shows its Delete button.
    fileprivate(set) var order: [String]?
    fileprivate(set) var revealedId: String?
    fileprivate var moved: (([String]) -> Void)?

    init(context: AccountContext) {
        self.context = context
    }

    deinit {
        self.disposable.dispose()
    }

    /// Shows the dialogs on a screen that is not one of Flashgram's.
    func attach(_ controller: ViewController) {
        self.controller = controller
    }

    var accountPeerId: EnginePeer.Id {
        return self.context.account.peerId
    }

    func refresh() {
        self.refreshPromise.set(0)
    }

    fileprivate func setRevealed(_ id: String, _ value: Bool) {
        if value {
            self.revealedId = id
        } else if self.revealedId == id {
            self.revealedId = nil
        } else {
            return
        }
        self.refresh()
    }

    fileprivate func move(from fromIndex: Int, to toIndex: Int, in entries: [FlashgramMenuEntry]) -> Bool {
        guard fromIndex < entries.count, toIndex < entries.count, case .movable = entries[fromIndex].row.kind else {
            return false
        }
        let current = entries.compactMap { entry -> String? in
            if case .movable = entry.row.kind {
                return entry.row.id
            }
            return nil
        }
        let order = flashgramMovedOrder(current, id: entries[fromIndex].row.id, to: entries[toIndex].row.id, isDown: fromIndex < toIndex)
        if order == current {
            return false
        }
        self.order = order
        self.refresh()
        return true
    }

    fileprivate func finishMoving() {
        guard let order = self.order else {
            return
        }
        self.order = nil
        self.moved?(order)
        self.refresh()
    }

    func setStatus(_ status: String) {
        self.status = status
        self.refresh()
    }

    func run<T>(_ signal: Signal<T, NoError>, next: @escaping (T) -> Void) {
        self.disposable.set((signal
        |> deliverOnMainQueue).start(next: next))
    }

    /// For changes of several steps: they go on to the end even when the screen is closed.
    func finish<T>(_ signal: Signal<T, NoError>, next: @escaping (T) -> Void) {
        let _ = (signal
        |> deliverOnMainQueue).start(next: next)
    }

    func push(_ controller: ViewController) {
        (self.controller?.navigationController as? NavigationController)?.pushViewController(controller)
    }

    func openProfile(_ peer: EnginePeer) {
        let context = self.context
        let _ = Task { @MainActor [weak self] in
            if let controller = await context.sharedContext.makePeerInfoController(context: context, updatedPresentationData: nil, peer: peer, mode: peer.id == context.account.peerId ? .myProfile : .generic, avatarInitiallyExpanded: false, fromChat: false, requestsContext: nil) {
                self?.push(controller)
            }
        }
    }

    func present(_ controller: ViewController) {
        self.controller?.present(controller, in: .window(.root))
    }

    func close() {
        self.controller?.dismiss()
    }

    /// Closes the screen, then does something on the one under it.
    func close(then action: @escaping () -> Void) {
        self.close()
        Queue.mainQueue().after(0.6, action)
    }

    func message(_ text: String) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.present(textAlertController(context: self.context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
    }

    func confirm(_ text: String, _ actionTitle: String, _ action: @escaping () -> Void) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        self.present(textAlertController(context: self.context, title: nil, text: text, actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: actionTitle, action: action)
        ]))
    }

    /// Asks for a text. `apply` returns what is wrong with it, or nil when it is saved.
    func edit(_ title: String, _ subtitle: String, value: String, placeholder: String, limit: Int = 200, apply: @escaping (String) -> String?) {
        self.present(promptController(context: self.context, text: title, titleFont: .bold, subtitle: subtitle, value: value, placeholder: placeholder, characterLimit: limit, apply: { [weak self] text in
            guard let self, let text else {
                return
            }
            if let problem = apply(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                self.message(problem)
            } else {
                self.refresh()
            }
        }))
    }

    func choose(_ title: String, _ options: [(title: String, isDestructive: Bool, action: () -> Void)]) {
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: title)]
        for option in options {
            items.append(ActionSheetButtonItem(title: option.title, color: option.isDestructive ? .destructive : .accent, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                option.action()
            }))
        }
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, color: .accent, font: .bold, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        self.present(actionSheet)
    }

    /// A person or a channel, from the chats or by @username, link or ID.
    func pickPeer(_ title: String, filter: ChatListNodePeersFilter = [], _ completion: @escaping (EnginePeer) -> Void) {
        self.choose(title, [
            (title: "Выбрать из чатов", isDestructive: false, action: { [weak self] in
                guard let self else {
                    return
                }
                let controller = self.context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: self.context, filter: filter, title: title))
                controller.peerSelected = { [weak controller] peer, _ in
                    controller?.dismiss()
                    completion(peer)
                }
                self.push(controller)
            }),
            (title: "Ввести @юзернейм или ID", isDestructive: false, action: { [weak self] in
                self?.edit(title, "Юзернейм, ссылка t.me или ID человека из твоих чатов.", value: "", placeholder: "@username", apply: { [weak self] text in
                    let name = flashgramCleanUsername(text)
                    if name.isEmpty {
                        return "Укажи юзернейм или ID."
                    }
                    self?.findPeer(name, completion)
                    return nil
                })
            })
        ])
    }

    func findPeer(_ name: String, _ completion: @escaping (EnginePeer) -> Void) {
        let signal: Signal<EnginePeer?, NoError>
        if let value = Int64(name), value > 0 {
            let peerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(value))
            signal = self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        } else {
            signal = flashgramTimed(self.context.engine.peers.resolvePeerByName(name: name, referrer: nil)
            |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
                guard case let .result(peer) = result else {
                    return .complete()
                }
                return .single(peer)
            }
            |> take(1), nil)
        }
        self.run(signal, next: { [weak self] peer in
            if let peer {
                completion(peer)
            } else {
                self?.message("Не нашёл «\(name)». Проверь юзернейм и интернет, а для ID сначала открой чат с этим человеком.")
            }
        })
    }
}

/// The answer of a request, or `fallback` when Telegram is silent: without a connection it waits for one forever.
func flashgramTimed<T>(_ signal: Signal<T, NoError>, _ fallback: T) -> Signal<T, NoError> {
    return signal
    |> timeout(20.0, queue: Queue.mainQueue(), alternate: .single(fallback))
}

func flashgramMenuController(context: AccountContext, title: String, rows: @escaping (FlashgramMenuHost, FlashgramMenuRows) -> Void) -> ViewController {
    let host = FlashgramMenuHost(context: context)
    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        flashgramLocalDataUpdates(),
        host.refreshPromise.get()
    )
    |> map { presentationData, _, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let menuRows = FlashgramMenuRows()
        rows(host, menuRows)
        host.rows = Dictionary(menuRows.rows.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let entries = menuRows.rows.enumerated().map { FlashgramMenuEntry(index: $0.offset, row: $0.element) }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, host))
    }
    let controller = ItemListController(context: context, state: signal)
    host.controller = controller
    controller.setReorderEntry({ (fromIndex: Int, toIndex: Int, entries: [FlashgramMenuEntry]) -> Signal<Bool, NoError> in
        return .single(host.move(from: fromIndex, to: toIndex, in: entries))
    })
    controller.setReorderCompleted({ (_: [FlashgramMenuEntry]) -> Void in
        host.finishMoving()
    })
    return controller
}

/// The order after `id` is dragged to the place of `target`; a target that is not in the order is above or below all.
func flashgramMovedOrder(_ order: [String], id: String, to target: String, isDown: Bool) -> [String] {
    var order = order
    guard let index = order.firstIndex(of: id) else {
        return order
    }
    order.remove(at: index)
    if let targetIndex = order.firstIndex(of: target) {
        order.insert(id, at: isDown ? targetIndex + 1 : targetIndex)
    } else {
        order.insert(id, at: isDown ? order.count : 0)
    }
    return order
}

// MARK: - Texts

/// The text without spaces, an @ or a t.me link around a username.
func flashgramCleanUsername(_ text: String) -> String {
    var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let range = value.range(of: "t.me/") {
        value = String(value[range.upperBound...])
    }
    return value.replacingOccurrences(of: "@", with: "")
}

/// The words of a text, whatever separates them.
func flashgramWords(_ text: String) -> [String] {
    return text.components(separatedBy: CharacterSet(charactersIn: " ,;\n\t")).filter { !$0.isEmpty }
}

private func flashgramDateFormatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    formatter.isLenient = false
    return formatter
}

func flashgramNow() -> Int32 {
    return Int32(Date().timeIntervalSince1970)
}

func flashgramDateText(_ date: Int32) -> String {
    return flashgramDateFormatter("dd.MM.yyyy HH:mm").string(from: Date(timeIntervalSince1970: Double(date)))
}

/// A number of seconds from "30", "30с", "10м", "2ч" or "1д".
func flashgramParseInterval(_ text: String) -> Int32? {
    var digits = text.lowercased().replacingOccurrences(of: " ", with: "")
    var unit: Int64 = 1
    if let last = digits.last {
        switch last {
        case "с", "s":
            digits.removeLast()
        case "м", "m":
            unit = 60
            digits.removeLast()
        case "ч", "h":
            unit = 60 * 60
            digits.removeLast()
        case "д", "d":
            unit = 24 * 60 * 60
            digits.removeLast()
        default:
            break
        }
    }
    guard let value = Int64(digits), value >= 0, value <= 1_000_000, value * unit <= 366 * 24 * 60 * 60 else {
        return nil
    }
    return Int32(value * unit)
}

/// "31.12.2026 18:30", with or without seconds, or a delay from now such as "+10м".
func flashgramParseDate(_ text: String) -> Int32? {
    if text.hasPrefix("+") {
        return flashgramParseInterval(String(text.dropFirst())).flatMap { flashgramNow() + $0 }
    }
    for format in ["dd.MM.yyyy HH:mm:ss", "dd.MM.yyyy HH:mm", "dd.MM.yyyy"] {
        if let date = flashgramDateFormatter(format).date(from: text) {
            let value = date.timeIntervalSince1970
            if value > 0.0 && value < Double(Int32.max) {
                return Int32(value)
            }
        }
    }
    return nil
}

let flashgramDateHint = "Например 31.12.2026 18:30, или +10м, +2ч, +1д от этого момента."

private let flashgramNanoPerGram: Int64 = 1_000_000_000

/// "1,5" or "1.5" GRAM as nanotons, up to nine decimals; nil when it is not such a number.
func flashgramParseGram(_ text: String) -> Int64? {
    let parts = text.replacingOccurrences(of: ",", with: ".").components(separatedBy: ".")
    guard parts.count <= 2, let whole = Int64(parts[0]), whole >= 0, whole <= 1_000_000_000 else {
        return nil
    }
    var fraction: Int64 = 0
    if parts.count == 2 {
        let digits = parts[1]
        guard !digits.isEmpty, digits.count <= 9, digits.allSatisfy({ "0123456789".contains($0) }), let value = Int64(digits + String(repeating: "0", count: 9 - digits.count)) else {
            return nil
        }
        fraction = value
    }
    return whole * flashgramNanoPerGram + fraction
}

func flashgramGramText(_ nano: Int64) -> String {
    let magnitude = abs(nano)
    let whole = magnitude / flashgramNanoPerGram
    var fraction = String(magnitude % flashgramNanoPerGram)
    fraction = String(repeating: "0", count: 9 - fraction.count) + fraction
    while fraction.hasSuffix("0") {
        fraction.removeLast()
    }
    return (nano < 0 ? "-" : "") + (fraction.isEmpty ? "\(whole)" : "\(whole),\(fraction)")
}
