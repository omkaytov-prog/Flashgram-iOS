import Foundation
import SwiftSignalKit
public final class PostboxDecoder {}
public final class PostboxEncoder {}
public protocol PostboxCoding { }
public struct PeerId: Hashable, Codable, Comparable {
    public struct Namespace: Hashable, Codable { public static func _internalFromInt32Value(_ value: Int32) -> Namespace { return Namespace() } }
    public struct Id: Hashable, Codable { public static func _internalFromInt64Value(_ value: Int64) -> Id { return Id() }; public func _internalGetInt64Value() -> Int64 { return 0 } }
    public let namespace: Namespace
    public let id: Id
    public init(namespace: Namespace, id: Id) { self.namespace = namespace; self.id = id }
    public init(_ n: Int64) { self.namespace = Namespace(); self.id = Id() }
    public func toInt64() -> Int64 { return 0 }
    public static func <(lhs: PeerId, rhs: PeerId) -> Bool { return false }
}
public struct MessageId: Hashable, Codable, PostboxCoding {
    public typealias Namespace = Int32
    public typealias Id = Int32
    public let peerId: PeerId
    public let namespace: Namespace
    public let id: Id
    public init(peerId: PeerId, namespace: Namespace, id: Id) { self.peerId = peerId; self.namespace = namespace; self.id = id }
}
public struct MediaId: Hashable, Codable { public let namespace: Int32; public let id: Int64 }
public protocol Peer: AnyObject, PostboxCoding { var id: PeerId { get } }
public protocol Media: AnyObject, PostboxCoding {}
public protocol MessageAttribute: AnyObject, PostboxCoding {}
public protocol CachedPeerData: AnyObject, PostboxCoding {}
public struct MessageFlags: OptionSet { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let Incoming = MessageFlags(rawValue: 4) }
public struct StoreMessageFlags: OptionSet { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public init() { self.rawValue = 0 }; public init(_ flags: MessageFlags) { self.rawValue = 0 }; public static let Incoming = StoreMessageFlags(rawValue: 4) }
public struct MessageTags: OptionSet { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public struct GlobalMessageTags: OptionSet { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public struct LocalMessageTags: OptionSet { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public struct MessageForwardInfo {}
public struct StoreMessageForwardInfo {
    public init(authorId: PeerId?, sourceId: PeerId?) {}
    public init(_ info: MessageForwardInfo) {}
}
public final class Message {
    public let id: MessageId; public let globallyUniqueId: Int64?; public let groupingKey: Int64?; public let threadId: Int64?; public let timestamp: Int32; public let flags: MessageFlags
    public let tags: MessageTags; public let globalTags: GlobalMessageTags; public let localTags: LocalMessageTags; public let forwardInfo: MessageForwardInfo?; public let author: Peer?; public let text: String; public let attributes: [MessageAttribute]; public let media: [Media]
    init() { fatalError() }
    public func withUpdatedAttributes(_ attributes: [MessageAttribute]) -> Message { return self }
}
public final class StoreMessage {
    public init(id: MessageId, customStableId: UInt32?, globallyUniqueId: Int64?, groupingKey: Int64?, threadId: Int64?, timestamp: Int32, flags: StoreMessageFlags, tags: MessageTags, globalTags: GlobalMessageTags, localTags: LocalMessageTags, forwardInfo: StoreMessageForwardInfo?, authorId: PeerId?, text: String, attributes: [MessageAttribute], media: [Media]) {}
}
public enum PostboxUpdateMessage { case update(StoreMessage); case skip }
public enum AddMessagesLocation: Equatable { case Random; case UpperHistoryBlock }
public final class Transaction {
    public func addMessages(_ messages: [StoreMessage], location: AddMessagesLocation) -> [Int64: MessageId] { return [:] }
    public func getPeer(_ id: PeerId) -> Peer? { return nil }
    public func updateMessage(_ id: MessageId, update: (Message) -> PostboxUpdateMessage) {}
    public func deleteMessages(_ messageIds: [MessageId], forEachMedia: ((Media) -> Void)?) {}
}
public final class Postbox {
    public func transaction<T>(userInteractive: Bool = false, ignoreDisabled: Bool = false, _ f: @escaping(Transaction) -> T, file: String = #file, line: Int = #line) -> Signal<T, NoError> { fatalError() }
}
