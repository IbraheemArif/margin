import CryptoKit
import Foundation
import Security

/// Where the one key lives. The app uses `LoginKeychain`; tests keep it in memory.
public protocol KeyKeeper: Sendable {
  /// Returns nil only when it is certain that there is no key. Anything that merely stops the key
  /// from being read has to be thrown, because the store may make a new key when it gets nil.
  func load() throws -> SymmetricKey?
  /// Makes and keeps a new key, or returns the one another process made a moment earlier.
  func create() throws -> SymmetricKey
  /// Succeeds if there was nothing to delete.
  func delete() throws

  /// Keeps this key if there is none any more, and says whether there was none. It is called with every
  /// save, so it should not need to read the key. Without it, a key that something deletes while the
  /// app is running stops saving with `keyMissing`.
  func putBack(_ key: SymmetricKey) throws -> Bool
  /// True if there can only be a key because a store made one. A key without a store then means that
  /// the store was deleted. False for a key that is handed over before there is anything to open.
  var isOnlyMadeByAStore: Bool { get }
}

extension KeyKeeper {
  public func putBack(_ key: SymmetricKey) throws -> Bool {
    if try load() == nil { throw StoreProblem.keyMissing }
    return false
  }

  public var isOnlyMadeByAStore: Bool { true }
}

/// Keeps the key in the login Keychain, which is the one that works both for a Developer ID app and
/// for one built on this Mac without a certificate. docs/PROTECTION.md has the reasons and the limits.
public struct LoginKeychain: KeyKeeper {
  private let service: String
  private let label: String

  /// - Parameters:
  ///   - service: The app's bundle identifier. Changing it later loses the key.
  ///   - label: The name people see in Keychain Access and when macOS asks for permission.
  public init(service: String, label: String) {
    self.service = service
    self.label = label
  }

  private var item: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "private store"]
  }

  public func load() throws -> SymmetricKey? {
    var query = item
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var found: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &found)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw StoreProblem(keychain: status) }
    guard let data = found as? Data, data.count == StoreKey.byteCount else { throw StoreProblem.keyDoesNotFit }
    return SymmetricKey(data: data)
  }

  /// Returns false if there is one already, which then stays.
  private func add(_ key: SymmetricKey) throws -> Bool {
    var attributes = item
    attributes[kSecAttrLabel] = label
    attributes[kSecAttrDescription] = "encryption key"
    attributes[kSecValueData] = key.withUnsafeBytes { Data($0) }
    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess || status == errSecDuplicateItem else { throw StoreProblem(keychain: status) }
    return status == errSecSuccess
  }

  public func create() throws -> SymmetricKey {
    _ = try add(SymmetricKey(size: .bits256))
    // Reading it back settles which key won if two processes got here together, and proves that it
    // can be read before anything depends on it.
    guard let kept = try load() else { throw StoreProblem(keychain: errSecItemNotFound) }
    return kept
  }

  public func putBack(_ key: SymmetricKey) throws -> Bool {
    // Only its attributes, which aren't encrypted. Asking for the key itself with every save could make
    // macOS ask the person for permission. If the Keychain can't say, the key is most likely still there.
    var query = item
    query[kSecReturnAttributes] = true
    guard SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound else { return false }
    return try add(key)
  }

  public func delete() throws {
    // More than one Keychain can be searched, and each call may only remove from one of them.
    for _ in 0..<8 {
      let status = SecItemDelete(item as CFDictionary)
      if status == errSecItemNotFound { return }
      guard status == errSecSuccess else { throw StoreProblem(keychain: status) }
    }
    guard try load() == nil else { throw StoreProblem.keychainFailed(errSecDuplicateItem) }
  }
}

extension StoreProblem {
  init(keychain status: OSStatus) {
    switch status {
    case errSecAuthFailed, errSecUserCanceled, errSecInteractionNotAllowed: self = .keyRefused
    default: self = .keychainFailed(status)
    }
  }
}

/// A key that is gone when the process ends. For tests and tools.
package final class KeyInMemory: KeyKeeper {
  private let key: Guarded<SymmetricKey?>
  package let isOnlyMadeByAStore: Bool

  package init(_ bytes: Data? = nil) {
    key = Guarded(bytes.map { SymmetricKey(data: $0) })
    isOnlyMadeByAStore = bytes == nil
  }

  package func load() -> SymmetricKey? { key.use { $0 } }

  package func create() -> SymmetricKey {
    key.use { key in
      let made = key ?? SymmetricKey(size: .bits256)
      key = made
      return made
    }
  }

  package func delete() { key.use { $0 = nil } }

  package func putBack(_ key: SymmetricKey) -> Bool {
    self.key.use { kept in
      guard kept == nil else { return false }
      kept = key
      return true
    }
  }
}
