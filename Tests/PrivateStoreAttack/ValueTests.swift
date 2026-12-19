import Foundation
import Testing

@testable import PrivateStore

/// What people can type and draw has to come back exactly.
struct ValueTests {
  let place: Place
  init() throws { place = try Place() }

  static let texts = [
    "$null", "", " ", "\0", "a\0b", "\u{FEFF}start", "\u{FFFE}", "\u{FFFF}", "e\u{301}", "\u{E9}", "\r\n",
    "\u{1F469}\u{200D}\u{1F469}",
    "<plist>", "bplist00", "\u{2028}", "\u{7F}", "\u{80}", "\u{202E}abc",
  ]

  struct Field: Codable, Equatable, Sendable {
    var text: String
    var note: String?
  }

  @Test(arguments: texts) func textInTheStateComesBack(_ text: String) async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let state = Field(text: text, note: text)
    let work = try await store.begin(opened(file), as: Field.self)
    work.update(state)
    try await work.close()
    await #expect(throws: Never.self) {
      let found = try await store.resume(work.document, in: opened(file), as: Field.self)
      #expect(found.restored.map { Array($0.text.unicodeScalars) } == Array(text.unicodeScalars))
      #expect(found.restored?.note.map { Array($0.unicodeScalars) } == Array(text.unicodeScalars))
      try await found.close()
    }
  }

  /// The same where the state allows for no text at all. Then it doesn't fail, and the text is gone.
  @Test func textThatLooksLikeNothingIsNotLost() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Field.self)
    work.update(Field(text: "a", note: "$null"))
    try await work.close()
    #expect(try await store.resume(work.document, in: opened(file), as: Field.self).restored?.note == "$null")
  }

  @Test(arguments: texts) func textInTheDetailsComesBack(_ text: String) async throws {
    let store = try await place.open()
    try await store.changeDetails { $0.list = [Detail(.own, text, label: text)] }
    let found = try await place.open().details().list.first
    #expect(found.map { Array($0.value.unicodeScalars) } == Array(text.unicodeScalars))
  }

  struct Numbers: Codable, Equatable, Sendable {
    var doubles: [Double] = [.infinity, -.infinity, .greatestFiniteMagnitude, .leastNonzeroMagnitude, -0.0, 0.1, .pi]
    var large = UInt64.max
    var small = Int64.min
    var float = Float.pi
    var date = Date(timeIntervalSinceReferenceDate: 0.123456789)
    var decimal = Decimal(string: "0.1234567890123456789012345678901234567")
    var byID = [UUID(): 1, UUID(): 2]
    var byNumber = [1: "a", 2: "b"]
    var nothing: Int?
    var deep: [[[Int]]] = [[[]], [], [[1]]]
  }

  @Test func numbersInTheStateComeBack() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let state = Numbers()
    let work = try await store.begin(opened(file), as: Numbers.self)
    work.update(state)
    try await work.close()
    #expect(try await store.resume(work.document, in: opened(file), as: Numbers.self).restored == state)
  }
}
