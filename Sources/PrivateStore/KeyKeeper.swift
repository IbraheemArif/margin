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

  /// Makes sure that this key can be found the next time, before anything counts as saved. Keeps it if there is none
  /// any more, and says whether there was none. Throws `keyDoesNotFit` if there is another one, and leaves that where
  /// it is, because it may open something else.
  ///
  /// It is called with every save, so it should not need to read the key. Without it, a key that something deletes
  /// while the app is running stops saving with `keyMissing`.
  func putBack(_ key: SymmetricKey) throws -> Bool
  /// Puts this key in the place of another one, in one step: if the app ends in the middle, one of the two is there.
  func exchange(with key: SymmetricKey) throws
  /// True if there can only be a key because a store made one. A key without a store then means that
  /// the store was deleted. False for a key that is handed over before there is anything to open.
  var isOnlyMadeByAStore: Bool { get }
}

extension KeyKeeper {
  public func putBack(_ key: SymmetricKey) throws -> Bool {
    guard let kept = try load() else { throw StoreProblem.keyMissing }
    guard kept == key else { throw StoreProblem.keyDoesNotFit }
    return false
  }

  public func exchange(with key: SymmetricKey) throws {
    try delete()
    _ = try putBack(key)
  }

  public var isOnlyMadeByAStore: Bool { true }
}

/// Keeps the key in the login Keychain, which is the one that works both for a Developer ID app and
/// for one built on this Mac without a certificate. docs/storage/PROTECTION.md has the reasons and the limits.
public struct LoginKeychain: KeyKeeper {
  /// Everything it asks of macOS. The tests put something else here, so that they never touch a real Keychain.
  package struct Calls: Sendable {
    package var find: @Sendable ([CFString: Any]) -> (status: OSStatus, found: CFTypeRef?)
    package var add: @Sendable ([CFString: Any]) -> OSStatus
    package var delete: @Sendable ([CFString: Any]) -> OSStatus
    /// What is looked for, and what it has from then on.
    package var update: @Sendable (_ item: [CFString: Any], _ new: [CFString: Any]) -> OSStatus

    package init(
      find: @escaping @Sendable ([CFString: Any]) -> (status: OSStatus, found: CFTypeRef?),
      add: @escaping @Sendable ([CFString: Any]) -> OSStatus,
      delete: @escaping @Sendable ([CFString: Any]) -> OSStatus,
      update: @escaping @Sendable (_ item: [CFString: Any], _ new: [CFString: Any]) -> OSStatus
    ) {
      (self.find, self.add, self.delete, self.update) = (find, add, delete, update)
    }

    package static let toThisMac = Calls(
      find: { query in
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        return (status, found)
      },
      add: { SecItemAdd($0 as CFDictionary, nil) },
      delete: { SecItemDelete($0 as CFDictionary) },
      update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) })
  }

  private let service: String
  private let label: String
  private let calls: Calls

  /// - Parameters:
  ///   - service: The app's bundle identifier. Changing it later loses the key.
  ///   - label: The name people see in Keychain Access and when macOS asks for permission.
  public init(service: String, label: String) { self.init(service: service, label: label, calls: .toThisMac) }

  package init(service: String, label: String, calls: Calls) {
    (self.service, self.label, self.calls) = (service, label, calls)
  }

  private var item: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "private store"]
  }

  public func load() throws -> SymmetricKey? {
    var query = item
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    let (status, found) = calls.find(query)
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
    // Not encrypted there, so `putBack` can read it without asking anyone. Each record has it in the clear too.
    attributes[kSecAttrGeneric] = StoreKey(key).id
    attributes[kSecValueData] = key.withUnsafeBytes { Data($0) }
    let status = calls.add(attributes)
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
    // macOS ask the person for permission.
    var query = item
    query[kSecReturnAttributes] = true
    // Twice, because another process may put one there just after the first look.
    for _ in 0..<2 {
      let (status, found) = calls.find(query)
      if status == errSecItemNotFound {
        if try add(key) { return true }
        continue
      }
      // Keys from before they were given a number say nothing about themselves. The store has read this one when it was
      // opened. And if the Keychain can't say, the key is most likely still there.
      let number = (found as? [String: Any])?[kSecAttrGeneric as String] as? Data ?? Data()
      guard status != errSecSuccess || number.isEmpty || number == StoreKey(key).id else {
        throw StoreProblem.keyDoesNotFit
      }
      return false
    }
    return false
  }

  public func exchange(with key: SymmetricKey) throws {
    let new: [CFString: Any] = [
      kSecAttrGeneric: StoreKey(key).id, kSecValueData: key.withUnsafeBytes { Data($0) },
    ]
    let status = calls.update(item, new)
    // It was deleted meanwhile, so there is nothing to lose.
    guard status == errSecSuccess || status == errSecItemNotFound else { throw StoreProblem(keychain: status) }
    _ = try putBack(key)
  }

  public func delete() throws {
    // More than one Keychain can be searched, and each call may only remove from one of them.
    for _ in 0..<8 {
      let status = calls.delete(item)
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

  package func putBack(_ key: SymmetricKey) throws -> Bool {
    try self.key.use { kept in
      guard let there = kept else {
        kept = key
        return true
      }
      guard there == key else { throw StoreProblem.keyDoesNotFit }
      return false
    }
  }

  /// Something else puts another key in its place.
  package func exchange(for bytes: Data) { key.use { $0 = SymmetricKey(data: bytes) } }
}
