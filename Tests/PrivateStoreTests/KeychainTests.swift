import CryptoKit
import Foundation
import Testing

@testable import PrivateStore

/// These use the real login Keychain, with an item of their own that they delete. They only run when
/// asked to, because a locked Keychain would put a question on the screen of whoever runs the tests.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["TEST_LOGIN_KEYCHAIN"] != nil))
struct KeychainTests {
  let keychain = LoginKeychain(service: "store-tests.\(UUID().uuidString)", label: "store-tests")

  @Test func keepsOneKeyUntilItIsDeleted() throws {
    defer { try? keychain.delete() }
    #expect(try keychain.load() == nil)
    let made = try keychain.create()
    #expect(made.bitCount == 256)
    #expect(try keychain.load() == made)
    // A second one is never made, whoever asks.
    #expect(try keychain.create() == made)
    try keychain.delete()
    #expect(try keychain.load() == nil)
    try keychain.delete()
    #expect(try keychain.create() != made)
  }

  @Test func putsTheKeyBackWhenItIsGone() async throws {
    defer { try? keychain.delete() }
    let made = try keychain.create()
    #expect(try !keychain.putBack(made))
    try keychain.delete()
    #expect(try keychain.putBack(made))
    #expect(try keychain.load() == made)
    // Never over another one.
    #expect(try !keychain.putBack(SymmetricKey(size: .bits256)))
    #expect(try keychain.load() == made)
  }

  @Test func worksForAStore() async throws {
    let folder = try TemporaryFolder()
    defer { try? keychain.delete() }
    try await PrivateStore.manual(folder, keychain).changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let store = try await PrivateStore.manual(folder, keychain)
    #expect(try await store.details()[.fullName] == "Ada")
    try await store.forgetEverything()
    #expect(try keychain.load() == nil)
  }
}
