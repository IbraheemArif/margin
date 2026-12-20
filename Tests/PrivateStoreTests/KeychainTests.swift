import CryptoKit
import Foundation
import Security
import Testing

@testable import PrivateStore

/// What the store asks of the login Keychain and makes of its answers, with something else in the place of the real one.
struct LoginKeychainTests {
  /// Answers the way Apple describes for items of this kind: one for each service and account, whose attributes can
  /// be read by everybody.
  private final class StandIn: Sendable {
    struct Item: Sendable {
      var service: String
      var account: String
      var number: Data?
      var key: Data
    }

    struct State: Sendable {
      var items: [Item] = []
      /// How often somebody wanted a key itself, about which macOS could ask the person.
      var readings = 0
      var answer = errSecSuccess
    }

    let state = Guarded(State())
    var items: [Item] { state.use { $0.items } }
    var readings: Int { state.use { $0.readings } }

    var calls: LoginKeychain.Calls {
      LoginKeychain.Calls(
        find: { [state] query in
          let (service, account) = Self.place(query)
          let wantsKey = query[kSecReturnData] as? Bool == true
          let found = state.use { state -> (OSStatus, Item?) in
            if wantsKey { state.readings += 1 }
            guard state.answer == errSecSuccess else { return (state.answer, nil) }
            let item = state.items.first { $0.service == service && $0.account == account }
            return (item == nil ? errSecItemNotFound : errSecSuccess, item)
          }
          guard let item = found.1 else { return (found.0, nil) }
          if wantsKey { return (found.0, item.key as CFData) }
          var attributes: [CFString: Any] = [kSecAttrService: item.service, kSecAttrAccount: item.account]
          attributes[kSecAttrGeneric] = item.number
          return (found.0, attributes as CFDictionary)
        },
        add: { [state] new in
          let (service, account) = Self.place(new)
          let number = new[kSecAttrGeneric] as? Data
          guard let key = new[kSecValueData] as? Data else { return errSecParam }
          return state.use { state in
            guard !state.items.contains(where: { $0.service == service && $0.account == account }) else {
              return errSecDuplicateItem
            }
            state.items.append(Item(service: service, account: account, number: number, key: key))
            return errSecSuccess
          }
        },
        delete: { [state] query in
          let (service, account) = Self.place(query)
          return state.use { state in
            let before = state.items.count
            state.items.removeAll { $0.service == service && $0.account == account }
            return state.items.count == before ? errSecItemNotFound : errSecSuccess
          }
        },
        update: { [state] query, new in
          let (service, account) = Self.place(query)
          guard let key = new[kSecValueData] as? Data else { return errSecParam }
          let number = new[kSecAttrGeneric] as? Data
          return state.use { state in
            guard let index = state.items.firstIndex(where: { $0.service == service && $0.account == account }) else {
              return errSecItemNotFound
            }
            state.items[index] = Item(service: service, account: account, number: number, key: key)
            return errSecSuccess
          }
        })
    }

    private static func place(_ query: [CFString: Any]) -> (service: String, account: String) {
      (query[kSecAttrService] as? String ?? "", query[kSecAttrAccount] as? String ?? "")
    }
  }

  private let mac = StandIn()
  private var keychain: LoginKeychain { LoginKeychain(service: "org.example.app", label: "app", calls: mac.calls) }

  @Test func oneKeyTakesThePlaceOfAnotherInOneStep() throws {
    let other = try keychain.create()
    let own = SymmetricKey(size: .bits256)
    #expect(throws: StoreProblem.keyDoesNotFit) { try keychain.putBack(own) }
    try keychain.exchange(with: own)
    #expect(try keychain.load() == own && mac.items.count == 1 && mac.items[0].number == StoreKey(own).id)
    #expect(try keychain.load() != other)
    // With none there at all it is simply kept.
    try keychain.delete()
    try keychain.exchange(with: own)
    #expect(try keychain.load() == own)
  }

  @Test func aKeyCarriesTheNumberThatIsInEveryRecord() throws {
    let made = try keychain.create()
    #expect(mac.items.map(\.number) == [StoreKey(made).id])
    #expect(try keychain.create() == made, "a second one is never made")
    #expect(try !keychain.putBack(made))
    try keychain.delete()
    #expect(try keychain.load() == nil && keychain.putBack(made) && keychain.load() == made)
  }

  /// It may open something else, and somebody may have meant it.
  @Test func anotherKeyInItsPlaceIsNoticedWithoutReadingItAndStays() throws {
    let made = try keychain.create()
    try keychain.delete()
    let other = try keychain.create()
    let readings = mac.readings
    #expect(throws: StoreProblem.keyDoesNotFit) { _ = try keychain.putBack(made) }
    #expect(mac.readings == readings, "macOS could ask about it with every save")
    #expect(try keychain.load() == other)
  }

  /// The first version gave them none, and the present one has to go on with those.
  @Test func aKeyWithoutANumberIsUsedAsItIs() async throws {
    let folder = try TemporaryFolder()
    let bytes = Data(repeating: 5, count: 32)
    mac.state.use { $0.items = [.init(service: "org.example.app", account: "private store", key: bytes)] }
    for text in ["one", "two"] {
      let store = try await PrivateStore.manual(folder, keychain)
      try await store.changeDetails { $0.list.append(Detail(.own, text)) }
    }
    #expect(try await PrivateStore.manual(folder, keychain).details().list.map(\.value) == ["one", "two"])
    #expect(mac.items.map(\.key) == [bytes] && mac.items.map(\.number) == [nil])
  }

  /// It may be locked for a moment. The store has the key, and the item is most likely still there.
  @Test func aKeychainThatCannotSayDoesNotStopASave() async throws {
    let folder = try TemporaryFolder()
    let store = try await PrivateStore.manual(folder, keychain)
    try await store.changeDetails { $0.list = [Detail(.own, "one")] }
    mac.state.use { $0.answer = errSecInteractionNotAllowed }
    try await store.changeDetails { $0.list = [Detail(.own, "two")] }
    await #expect(throws: StoreProblem.keyRefused) { _ = try await PrivateStore.manual(folder, keychain) }
    mac.state.use { $0.answer = errSecSuccess }
    #expect(try await PrivateStore.manual(folder, keychain).details()[.own] == "two")
  }
}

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
    #expect(throws: StoreProblem.keyDoesNotFit) { _ = try keychain.putBack(SymmetricKey(size: .bits256)) }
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
