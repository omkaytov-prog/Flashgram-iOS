import Foundation
import Display
public final class PresentationStrings { public var Common_OK: String { return "" }; public var Common_Cancel: String { return "" }; public var Common_Back: String { return "" } }
public final class PresentationData { public let strings = PresentationStrings() }
public extension ActionSheetController { convenience init(presentationData: PresentationData) { self.init() } }
