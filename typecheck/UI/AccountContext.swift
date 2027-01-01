import Foundation
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
public struct ChatListNodePeersFilter: OptionSet { public var rawValue: Int32; public init(rawValue: Int32) { self.rawValue = rawValue }
    public static let onlyWriteable = ChatListNodePeersFilter(rawValue: 1); public static let onlyPrivateChats = ChatListNodePeersFilter(rawValue: 2); public static let onlyChannels = ChatListNodePeersFilter(rawValue: 8) }
public final class PeerSelectionControllerParams { public init(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>)? = nil, filter: ChatListNodePeersFilter = [.onlyWriteable], hasFilters: Bool = false, title: String? = nil) {} }
public protocol PeerSelectionController: ViewController { var peerSelected: ((EnginePeer, Int64?) -> Void)? { get set } }
public final class TelegramApplicationBindings { public let openUrl: (String) -> Void = { _ in } }
public protocol SharedAccountContext: AnyObject {
    var currentPresentationData: Atomic<PresentationData> { get }; var presentationData: Signal<PresentationData, NoError> { get }; var applicationBindings: TelegramApplicationBindings { get }
    func makePeerSelectionController(_ params: PeerSelectionControllerParams) -> PeerSelectionController }
public protocol AccountContext: AnyObject { var sharedContext: SharedAccountContext { get }; var account: Account { get }; var engine: TelegramEngine { get }; var starsContext: StarsContext? { get }; var tonContext: StarsContext? { get } }
