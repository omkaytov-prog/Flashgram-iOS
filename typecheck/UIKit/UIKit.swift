import Foundation
open class UIViewController: NSObject { public var navigationController: UINavigationController? { return nil } }
open class UINavigationController: UIViewController {}

public final class UIPasteboard { public static let general = UIPasteboard(); public var string: String? }
public class UIColor: NSObject {}
