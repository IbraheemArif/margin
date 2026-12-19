import CryptoKit
import Foundation
import PrivateStore
import Security

/// One step of Scripts/check-keychain.sh. It prints what happened and never the key.
func checkKeychain(_ action: String, service: String) async throws {
  (NoQuestions.self as any AsksNothing.Type).turnOffQuestions()
  let keychain = LoginKeychain(service: service, label: "store-check")
  switch action {
  case "where":
    say(NSHomeDirectory().contains("/Containers/") ? "in the sandbox" : "not in the sandbox")
  case "create":
    say("create: " + outcome { try print(of: keychain.create()) })
  case "load":
    say("load: " + outcome { try keychain.load().map(print(of:)) ?? "no key" })
  case "look":
    // What the store does with every save: only the attributes, so that nobody is asked for permission.
    let item: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnAttributes: true,
    ]
    say("look: \(SecItemCopyMatching(item as CFDictionary, nil))")
  case "put-back":
    // Another key, which must never replace the one that is there.
    say("put-back: " + outcome { try keychain.putBack(SymmetricKey(size: .bits256)) ? "it was gone" : "it is there" })
  case "delete":
    say(
      "delete: "
        + outcome {
          try keychain.delete(); return "done"
        })
  case "store":
    // The whole store, where the app will have it: in its own part of the Library folder.
    let folder = URL.applicationSupportDirectory.appending(path: "StoreCheck")
    let file = URL.temporaryDirectory.appending(path: "any.pdf")
    try Data("any".utf8).write(to: file)
    let first = try await PrivateStore.open(at: folder, keys: keychain)
    let work = try await first.begin(opened(file.path()), as: CheckState.self)
    work.update(CheckState(number: 7))
    try await work.close()
    let second = try await PrivateStore.open(at: folder, keys: keychain)
    guard case .same(let document) = try await second.find(opened(file.path())) else { fail("Not found") }
    let found = try await second.resume(document.id, in: opened(file.path()), as: CheckState.self).restored
    say("store: saved and found \(found?.number ?? 0), its file can be found again: \(document.locate() != nil)")
    try await second.forgetEverything()
    try FileManager.default.removeItem(at: folder)
  case "data-protection":
    // The other Keychain, asked directly, to show why it isn't used.
    var item: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecUseDataProtectionKeychain: true,
    ]
    let looked = SecItemCopyMatching(item as CFDictionary, nil)
    item[kSecValueData] = Data(repeating: 0, count: 32)
    let added = SecItemAdd(item as CFDictionary, nil)
    if added == errSecSuccess { SecItemDelete(item as CFDictionary) }
    say("data protection Keychain: looking gives \(looked), adding gives \(added)")
  default: fail("No such action")
  }
}

private func outcome(_ body: () throws -> String) -> String {
  do { return try body() } catch { return "\(error)" }
}

/// Enough to tell two keys apart and nothing more.
private func print(of key: SymmetricKey) -> String {
  let digest = key.withUnsafeBytes { SHA256.hash(data: $0) }
  return "a key (" + digest.prefix(3).map { String(format: "%02x", $0) }.joined() + ")"
}

/// Without this, macOS would put a window on the screen and wait for someone to answer it. There is no
/// replacement for this old call that works for the login Keychain, and going through a protocol is
/// the way to use one without a warning in every build.
private protocol AsksNothing {
  static func turnOffQuestions()
}

private enum NoQuestions: AsksNothing {
  @available(macOS, deprecated: 10.10)
  static func turnOffQuestions() { SecKeychainSetUserInteractionAllowed(false) }
}
