import Foundation
import Display
import AccountContext
public final class QrCodeScanScreen: ViewController { public enum Subject { case peer; case customValidated(info: String, validate: (String) -> Bool) }
    public var completion: (String?) -> Void = { _ in }; public init(context: AccountContext, subject: QrCodeScanScreen.Subject) { super.init(navigationBarPresentationData: nil) }; required public init(coder aDecoder: NSCoder) { fatalError() } }
