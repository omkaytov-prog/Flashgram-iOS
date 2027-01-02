import Foundation
import Display
import UIKit
public final class PresentationStrings { public var Common_OK: String { return "" }; public var Common_Cancel: String { return "" }; public var Common_Back: String { return "" } }
public final class PresentationData { public let strings = PresentationStrings(); public let theme = PresentationTheme() }
public extension ActionSheetController { convenience init(presentationData: PresentationData) { self.init() } }

public final class PresentationTheme { public let list = PresentationThemeList(); public let rootController = PresentationThemeRootController() }
public final class PresentationInputFieldTheme { public let backgroundColor = UIColor() }
public final class PresentationThemeFillStrokeForeground { public let fillColor = UIColor(); public let foregroundColor = UIColor() }
public final class PresentationThemeList { public let plainBackgroundColor = UIColor(), itemPrimaryTextColor = UIColor(), itemSecondaryTextColor = UIColor(), itemDestructiveColor = UIColor(), itemAccentColor = UIColor(), itemPlaceholderTextColor = UIColor(); public let itemInputField = PresentationInputFieldTheme(); public let itemCheckColors = PresentationThemeFillStrokeForeground() }
public enum PresentationThemeStatusBarStyle { case black; public var style: StatusBarStyle { return .Black } }
public enum PresentationThemeKeyboardColor { case light; public var keyboardAppearance: UIKeyboardAppearance { return .light } }
public final class PresentationThemeRootController { public let statusBarStyle = PresentationThemeStatusBarStyle.black; public let keyboardColor = PresentationThemeKeyboardColor.light }
