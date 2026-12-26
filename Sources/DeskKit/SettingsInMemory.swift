import Foundation

/// Settings that are gone with whoever made them. Those that macOS keeps under a name leave a file in the Preferences of
/// this Mac, also when they are emptied, and a process that is killed can't tidy up.
final class SettingsInMemory: UserDefaults {
  private let lock = NSLock()
  private nonisolated(unsafe) var values: [String: Any] = [:]
  /// All of them, for whoever looks for something that must not be there.
  var everything: [String: Any] { lock.withLock { values } }

  override func object(forKey key: String) -> Any? { lock.withLock { values[key] } }
  override func set(_ value: Any?, forKey key: String) { lock.withLock { values[key] = value } }
  override func removeObject(forKey key: String) { set(nil, forKey: key) }

  // `UserDefaults` doesn't promise that these go through the ones above.
  override func string(forKey key: String) -> String? { object(forKey: key) as? String }
  override func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
  override func array(forKey key: String) -> [Any]? { object(forKey: key) as? [Any] }
  override func dictionary(forKey key: String) -> [String: Any]? { object(forKey: key) as? [String: Any] }
  override func stringArray(forKey key: String) -> [String]? { object(forKey: key) as? [String] }
  override func bool(forKey key: String) -> Bool { object(forKey: key) as? Bool ?? false }
  override func integer(forKey key: String) -> Int { object(forKey: key) as? Int ?? 0 }
  override func double(forKey key: String) -> Double { object(forKey: key) as? Double ?? 0 }
  override func float(forKey key: String) -> Float { object(forKey: key) as? Float ?? 0 }
  override func set(_ value: Bool, forKey key: String) { set(value as Any?, forKey: key) }
  override func set(_ value: Int, forKey key: String) { set(value as Any?, forKey: key) }
  override func set(_ value: Double, forKey key: String) { set(value as Any?, forKey: key) }
  override func set(_ value: Float, forKey key: String) { set(value as Any?, forKey: key) }
}
