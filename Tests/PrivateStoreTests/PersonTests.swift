import Foundation
import Testing

@testable import PrivateStore

struct PersonTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()

  init() throws { folder = try TemporaryFolder() }

  @Test func remembersDetails() async throws {
    let wanted = Details([
      Detail(.fullName, "Ada Example"), Detail(.phone, "1", label: "home"), Detail(.phone, "2", label: "work"),
      Detail(.own, "77-31", label: "Library card"), Detail(.city, "Z\u{fc}rich \u{1F3D4}\u{FE0F} \u{0627}\u{0628}"),
      Detail(.street, "1 First Street\nBack door"),
    ])
    let store = try await PrivateStore.manual(folder, keys)
    #expect(try await store.details() == Details())
    try await store.changeDetails { $0 = wanted }
    #expect(try await store.details() == wanted)

    let again = try await PrivateStore.manual(folder, keys)
    let details = try await again.details()
    #expect(details == wanted)
    #expect(details[.phone] == "1")
    #expect(details[.email] == nil)
  }

  /// A kind that only a newer version knows must survive being saved by this one.
  @Test func keepsKindsItDoesNotKnow() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let unknown = Detail(Detail.Kind(rawValue: "taxOffice"), "North")
    try await store.changeDetails { $0.list = [unknown] }
    try await store.changeDetails { $0.list.append(Detail(.email, "a@example.com")) }
    #expect(try await store.details().list.first == unknown)
  }

  @Test func remembersSignaturesExactly() async throws {
    let signature = Signature(strokes: [
      [.init(x: 0.1, y: 1 / 3, pressure: 0.123456789012345), .init(x: -5e-12, y: 1e9)], [.init(x: 2, y: 3)], [],
    ])
    let store = try await PrivateStore.manual(folder, keys)
    try await store.changeSignatures { $0 = [signature, Signature(strokes: [])] }
    let again = try await PrivateStore.manual(folder, keys)
    let found = try await again.signatures()
    #expect(found.count == 2)
    #expect(found.first == signature)
  }

  @Test func refusesWhatDoesNotFitAndKeepsWhatWasThere() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let before = try Inside(folder).snapshot()
    await #expect(throws: StoreProblem.tooLarge) {
      try await store.changeDetails { $0.list[0].value = String(repeating: "x", count: 10_001) }
    }
    await #expect(throws: StoreProblem.tooLarge) {
      try await store.changeDetails { $0.list = Array(repeating: Detail(.own, "x"), count: 501) }
    }
    for bad in [Double.nan, .infinity] {
      await #expect(throws: StoreProblem.tooLarge) {
        try await store.changeSignatures { $0 = [Signature(strokes: [[.init(x: bad, y: 0)]])] }
      }
    }
    #expect(try Inside(folder).snapshot() == before)
  }

  @Test func aChangeThatThrowsChangesNothing() async throws {
    struct Stop: Error {}
    let store = try await PrivateStore.manual(folder, keys)
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    await #expect(throws: Stop.self) {
      try await store.changeDetails {
        $0.list = []
        throw Stop()
      }
    }
    #expect(try await store.details()[.fullName] == "Ada")
  }
}
