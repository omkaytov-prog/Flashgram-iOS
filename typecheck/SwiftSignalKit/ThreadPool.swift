import Foundation
public final class ThreadPoolTask { public init(_ action: @escaping (ThreadPoolTaskState) -> ()) {} }
public final class ThreadPoolTaskState { public let cancelled = Atomic<Bool>(value: false) }
public final class ThreadPool { public func addTask(_ task: ThreadPoolTask) {} }
