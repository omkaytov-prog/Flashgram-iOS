import Foundation
public final class ThreadPoolTaskState { public let cancelled = Atomic<Bool>(value: false) }
public final class ThreadPoolTask { public init(_ action: @escaping (ThreadPoolTaskState) -> ()) {}; func cancel() {} }
public final class ThreadPoolQueue { public func addTask(_ task: ThreadPoolTask) {} }
public final class ThreadPool { public func addTask(_ task: ThreadPoolTask) {}; public func nextQueue() -> ThreadPoolQueue { return ThreadPoolQueue() } }
