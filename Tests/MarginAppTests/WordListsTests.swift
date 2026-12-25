import Foundation
import Testing

@testable import MarginApp

@Suite("Find private, the words it knows")
struct WordListsTests {
  @Test("No name of the papers that the finder is measured on is in the list of first names")
  func firstNamesAreNotTakenFromThePapers() throws {
    var theirs: Set<String> = []
    for name in try TestPaper.names(in: TestPaper.folder, areScans: false) {
      for place in try TestPaper(name).places where place.kind == "name" {
        let words = place.text.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map { Token.small(String($0)) }
        theirs.formUnion(words.filter { $0.count > 2 })
      }
    }
    #expect(theirs.count > 200)
    #expect(theirs.filter { FirstNames.all[$0] != nil }.sorted() == [])
  }

  @Test("The list says which names are words as well, and has no others twice")
  func firstNames() {
    #expect(FirstNames.all.count > 1_500 && FirstNames.all.count < 2_100)
    #expect(FirstNames.kind("sophie") == .name && FirstNames.kind("joy") == .alsoWord)
    #expect(FirstNames.kind(of: Token("Sophie-Lena", in: .zero, line: 0)) == .name)
    #expect(FirstNames.kind("invoice") == nil)
    #expect(FirstNames.all.keys.allSatisfy { $0 == Token.small($0) })
  }

  /// If this fails, macOS doesn't have the list any more. *Find private* works without it, and finds about three times as
  /// much for nothing.
  @Test("The Mac has its old list of words")
  func theListIsThere() {
    #expect(!OldWords.words.isMissing && !OldWords.names.isMissing)
    #expect(OldWords.words.entry("table") == .init(isSmall: true, isLarge: false))
    #expect(OldWords.words.entry("italian") == .init(isSmall: false, isLarge: true))
    #expect(OldWords.words.entry("qvarn") == .init() && OldWords.words.entry("") == .init())
    // The first and the last line of the file, where a search goes wrong first.
    #expect(OldWords.words.entry("a").isSmall && OldWords.words.entry("zythum").isSmall)
  }

  @Test("It knows words with an ending, and those that are newer than the list")
  func commonWords() {
    for word in ["fields", "agreed", "stopped", "living", "copies", "quickly", "email", "laptops", "website"] {
      #expect(OldWords.words.hasCommon(word), "\(word)")
    }
    for word in ["qvarn", "zelbrod", "italian", "ozturk"] { #expect(!OldWords.words.hasCommon(word), "\(word)") }
  }

  @Test("Many threads can ask at once and get the same answers")
  func manyThreads() async {
    let words = ["table", "italian", "qvarn", "fields", "zythum", "a", "email", "stopped", "ellis", "aardvark"]
    func ask() -> [Bool] { words.map(OldWords.words.hasCommon) + words.map { OldWords.words.entry($0).isLarge } }
    let alone = ask()
    let together = await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<16 { group.addTask { (0..<20).allSatisfy { _ in ask() == alone } } }
      return await group.reduce(true) { $0 && $1 }
    }
    #expect(together)
  }

  @Test("Without the lists everything private is found all the same")
  func withoutTheLists() async throws {
    let missing = OldWords("a list that no Mac has")
    #expect(missing.isMissing && !missing.hasCommon("table"))
    let reader = try LinesOfText([
      ["Name: Nora Ellis", "Dear Ms Ellis,", "please call Tom Ellis on 555-010-4477."]
    ])
    let found = try await OldWords.$words.withValue(missing) {
      try await OldWords.$names.withValue(missing) { try await reader.found() }
    }
    #expect(found.isSuperset(of: ["name Nora Ellis", "name Ms Ellis", "name Tom Ellis", "phone 555-010-4477"]))
  }

  @Test("A list that is empty, cut off or no text at all says nothing, and stops nobody")
  func damagedLists() {
    let all: [Data] = [
      Data(), Data("\n".utf8), Data("\n\n\n".utf8), Data("table".utf8), Data("able\ntab".utf8),
      Data([0xFF, 0x0A, 0xC3]),
      Data((0..<5_000).map { UInt8(truncatingIfNeeded: $0 * 31) }),
    ]
    for (index, file) in all.enumerated() {
      let list = OldWords(file)
      for word in ["table", "a", "zythum", "", "é", "able"] {
        #expect(
          !list.hasCommon(word) || index == 3 && word == "table" || index == 4 && word == "able", "\(index) \(word)")
      }
    }
  }
}

extension [String] {
  fileprivate func isSuperset(of others: [String]) -> Bool { others.allSatisfy(contains) }
}
