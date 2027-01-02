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
public enum FlashgramGiftAction { case transfer; case sell }
public enum FlashgramScreen { case transfer(address: String?, openReal: (() -> Void)?); case operation(uid: String); case gift(uid: String); case money; case craft }
public struct AppConfiguration {}
public enum PeerInfoControllerMode { case generic; case myProfile }
public final class PeerInvitationImportersContext {}
public struct StarsSubscriptionConfiguration { public let tonUsdRate: Double = 1.0; public let usdWithdrawRate: Int64 = 1200; public static func with(appConfiguration: AppConfiguration) -> StarsSubscriptionConfiguration { return StarsSubscriptionConfiguration() } }
public protocol WalletContextStub: AnyObject { var stateValue: WalletStateStub { get } }
public struct WalletStateStub { public let walletAddress: String? = nil }
public struct ChatLocation { public var peerId: EnginePeer.Id? { return nil } }
public protocol ChatController: ViewController { var chatLocation: ChatLocation { get } }
public final class NavigateToChatControllerParams { public enum Location { case peer(EnginePeer) }; public init(navigationController: NavigationController, context: AccountContext, chatLocation: Location) {} }
public struct AccountRecordId: Equatable {}
public final class UnauthorizedAccount {}
public protocol SharedAccountContext: AnyObject {
    var activeAccountContexts: Signal<(primary: AccountContext?, accounts: [(AccountRecordId, AccountContext, Int32)], currentAuth: UnauthorizedAccount?), NoError> { get }
    func switchToAccount(id: AccountRecordId, fromSettingsController settingsController: ViewController?, withChatListController chatListController: ViewController?); func beginNewAuth(testingEnvironment: Bool); func navigateToChatController(_ params: NavigateToChatControllerParams)
    func makeFlashgramScreen(context: AccountContext, screen: FlashgramScreen) -> ViewController; func makeWalletScreen(context: AccountContext, opensCollectibles: Bool) -> ViewController
    func makeWalletReceiveScreen(context: AccountContext, address: String) -> ViewController
    var currentPresentationData: Atomic<PresentationData> { get }; var presentationData: Signal<PresentationData, NoError> { get }; var applicationBindings: TelegramApplicationBindings { get }
    func makePeerInfoController(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>)?, peer: EnginePeer, mode: PeerInfoControllerMode, avatarInitiallyExpanded: Bool, fromChat: Bool, requestsContext: PeerInvitationImportersContext?) async -> ViewController?
    func makePeerSelectionController(_ params: PeerSelectionControllerParams) -> PeerSelectionController }
public protocol AccountContext: AnyObject { var sharedContext: SharedAccountContext { get }; var account: Account { get }; var engine: TelegramEngine { get }; var starsContext: StarsContext? { get }; var tonContext: StarsContext? { get }; var walletContext: WalletContextStub? { get }; var currentAppConfiguration: Atomic<AppConfiguration> { get } }
