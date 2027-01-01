import Foundation
struct os_unfair_lock { init() {} }
func os_unfair_lock_lock(_ l: UnsafeMutablePointer<os_unfair_lock>) {}
func os_unfair_lock_unlock(_ l: UnsafeMutablePointer<os_unfair_lock>) {}
func CFAbsoluteTimeGetCurrent() -> Double { return Date().timeIntervalSinceReferenceDate }
