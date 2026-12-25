import CryptoKit
import Foundation
import Security
import Testing

@testable import PrivateStore

// Each of these says how it should be.

/// A Keychain in memory that answers as the real one does, and can be stopped between two steps.
private final class Drawer: Sendable {
  private struct Item {
    var key: Data
    var number: Data?
  }
  private let state = Guarded<(item: Item?, isStopped: Bool)>((nil, false))

  /// The app is stopped, or the Keychain is locked, before the next one is added.
  func stopAdding(_ isStopped: Bool) { state.use { $0.isStopped = isStopped } }
  func exchange(for key: Data) { state.use { $0.item = Item(key: key, number: nil) } }
  func exchangeNumbered(for key: Data) {
    state.use { $0.item = Item(key: key, number: StoreKey(SymmetricKey(data: key)).id) }
  }
  var key: Data? { state.use { $0.item?.key } }

  var keychain: LoginKeychain {
    LoginKeychain(
      service: "only for this test", label: "test",
      calls: LoginKeychain.Calls(
        find: { [state] query in
          guard let item = state.use({ $0.item }) else { return (errSecItemNotFound, nil) }
          if query[kSecReturnData] != nil { return (errSecSuccess, item.key as CFData) }
          let facts: [String: Any] = item.number.map { [kSecAttrGeneric as String: $0] } ?? [:]
          return (errSecSuccess, facts as CFDictionary)
        },
        add: { [state] attributes in
          guard let key = attributes[kSecValueData] as? Data else { return errSecParam }
          let number = attributes[kSecAttrGeneric] as? Data
          return state.use { state in
            guard !state.isStopped else { return errSecNotAvailable }
            guard state.item == nil else { return errSecDuplicateItem }
            state.item = Item(key: key, number: number)
            return errSecSuccess
          }
        },
        delete: { [state] _ in
          state.use { state in
            guard state.item != nil else { return errSecItemNotFound }
            state.item = nil
            return errSecSuccess
          }
        },
        update: { [state] _, new in
          guard let key = new[kSecValueData] as? Data else { return errSecParam }
          let number = new[kSecAttrGeneric] as? Data
          return state.use { state in
            guard !state.isStopped else { return errSecNotAvailable }
            guard state.item != nil else { return errSecItemNotFound }
            state.item = Item(key: key, number: number)
            return errSecSuccess
          }
        }))
  }
}

struct KeepingSecondAttackTests {
  private func open(_ place: Place, _ keys: any KeyKeeper) async throws -> PrivateStore {
    var options = PrivateStore.Options()
    options.saveDelay = .seconds(3600)
    return try await PrivateStore.open(at: place.store, keys: keys, options: options)
  }

  /// *Put the key back* deletes the other key first. If the app ends just then, there is none at all.
  @Test("second: Stopped while the key is put back, the store can still be opened")
  func secondStoppedWhilePuttingTheKeyBack() async throws {
    let place = try Place()
    let file = try place.pdf("a.pdf", "a")
    let drawer = Drawer()
    let store = try await open(place, drawer.keychain)
    try await store.keep("mine", on: file)
    drawer.exchangeNumbered(for: Data(repeating: 9, count: 32))
    await #expect(throws: StoreProblem.keyDoesNotFit) { try await store.keep("more", on: file) }
    drawer.stopAdding(true)
    _ = try? await store.putKeyBack()
    drawer.stopAdding(false)
    print("SECOND key: \(drawer.key == nil ? "none is left" : "one is there")")
    #expect(drawer.key != nil, "neither of the two is in the Keychain")
  }

  /// The owner's present key has no number.
  @Test("second: A key without a number goes on being used, and saving works with it")
  func secondKeyWithoutNumber() async throws {
    let place = try Place()
    let file = try place.pdf("a.pdf", "a")
    let drawer = Drawer()
    drawer.exchange(for: Data(repeating: 7, count: 32))
    let store = try await open(place, drawer.keychain)
    try await store.keep("mine", on: file)
    let again = try await open(place, drawer.keychain)
    #expect(try await again.shown(for: file) == "mine")
    try await again.keep("more", on: try place.pdf("b.pdf", "b"))
    #expect(try await open(place, drawer.keychain).documents().count == 2)
  }

  /// Opening writes the same state again. That isn't a change, whoever does it.
  @Test("second: Work that may be older stays marked when it is opened and closed, in any copy of the app")
  func secondMarkStays() async throws {
    let place = try Place()
    let file = try place.pdf("a.pdf", "a")
    try await place.open().keep("mine", on: file)
    try FileManager.default.removeItem(at: place.index)
    let store = try await place.open()
    for _ in 0..<2 {
      #expect(try await store.documents().map(\.mayBeOlder) == [true])
      #expect(try await store.shown(for: file) == "mine")
    }
    let other = try await place.open()
    #expect(try await other.documents().map(\.mayBeOlder) == [true])
    _ = try await store.documents()
    #expect(try await other.shown(for: file) == "mine")
    #expect(try await store.documents().map(\.mayBeOlder) == [true])
  }

  /// One copy of the app brings work to a new version, and the other one is opened and looks around meanwhile.
  @Test("second: Another copy of the app leaves what is being brought alone")
  func secondBringingInTwoCopies() async throws {
    let place = try Place()
    let file = try place.pdf("a.pdf", "a")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Work.self)
    let added = try await work.attach(Data("photo".utf8), named: "photo.jpg")
    work.update(Work(text: "mine"))
    try await work.close()
    let new = try place.pdf("a.pdf", "a, changed")
    let copy = try await store.begin(opened(new), copying: work.document, as: Work.self)
    let other = try await place.open()
    #expect(try await other.documents().count == 1, "nothing of it counts yet")
    copy.update(Work(text: "mine, fitted"))
    try await copy.flush()
    #expect(try await copy.attachment(added).contents == Data("photo".utf8))
    #expect(try await other.documents().count == 2)
    await #expect(throws: StoreProblem.openElsewhere) { try await other.forget([work.document, copy.document]) }
    #expect(try await other.documents().count == 2, "all of it or nothing")
    try await copy.close()
    try await other.forget([work.document, copy.document])
    #expect(try await store.documents().isEmpty && place.names("records").isEmpty)
  }
}
