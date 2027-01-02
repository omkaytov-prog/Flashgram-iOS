import Foundation
public typealias CFDictionary = [String: Any]; public typealias CFTypeRef = AnyObject
public let kSecClass = "", kSecClassGenericPassword = "", kSecAttrService = "", kSecAttrAccount = "", kSecReturnData = "", kSecValueData = "", kSecAttrAccessible = "", kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly = ""
public let errSecSuccess: Int32 = 0
public func SecItemCopyMatching(_ q: CFDictionary, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> Int32 { return 1 }
public func SecItemAdd(_ q: CFDictionary, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> Int32 { return 0 }
