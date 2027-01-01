import Foundation
import Display
import AccountContext
import SwiftSignalKit
import TelegramPresentationData
public enum PromptControllerTitleFont { case regular; case bold }
public func promptController(context: AccountContext, updatedPresentationData: (initial: PresentationData, signal: Signal<PresentationData, NoError>)? = nil, text: String, titleFont: PromptControllerTitleFont = .regular, subtitle: String? = nil, value: String?, placeholder: String? = nil, characterLimit: Int = 1000, displayCharacterLimit: Bool = false, apply: @escaping (String?) -> Void, dismissed: @escaping () -> Void = {}) -> ViewController { fatalError() }
