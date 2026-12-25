import TestSupport
import Testing

@testable import MarginCore

@Suite("Looking for many details on one page")
struct SoughtDetailsTests {
  private func name(_ given: String, _ family: String) -> Hidden.Word {
    Hidden.Word(name: "\(given) \(family)", [.init(given, .paired), .init(family, .alone)])
  }
  private func words(_ line: String) -> [String] { line.split(separator: " ").map(String.init) }

  @Test("Each is found in the passage it stands in, however it is written, and says which one it is")
  func passages() {
    let sought = SoughtDetails([name("Nora", "Qvarn"), Hidden.Word("7731 0052"), name("Tom", "Zelbrod")])
    let found = sought.places(among: [
      words("we told QVARN that 77310052 is paid"), words("nothing here"), words("7731-0052, for Nora Qvarn"),
    ])
    #expect(found.map { $0.map(\.word) } == [[0, 1], [], [0, 1]])
    #expect(found[0].map(\.words) == [2..<3, 4..<5])
    #expect(found[2].map(\.words) == [2..<4, 0..<1])
  }

  @Test("What goes on in another passage isn't one")
  func passagesArePartedFromEachOther() {
    let sought = SoughtDetails([Hidden.Word("7731 0052")])
    #expect(sought.places(among: [["7731"], ["0052"]]) == [[], []])
    #expect(sought.places(among: [["7731", "0052"]])[0].map(\.words) == [0..<2])
  }

  @Test("A word with a dash counts as one word of the page")
  func dashes() {
    let sought = SoughtDetails([name("Nora", "Qvarn")])
    #expect(sought.places(among: [["at", "Qvarn-Zelbrod's", "house"]])[0].map(\.words) == [1..<2])
  }

  @Test("Nothing is found if nothing is looked for, or nothing stands there")
  func nothing() {
    #expect(SoughtDetails([]).isEmpty && SoughtDetails([]).places(among: [["Qvarn"]]) == [[]])
    #expect(SoughtDetails([name("Nora", "Qvarn")]).places(among: []) == [])
  }

  /// Everything that can be looked for: names, numbers, dates in all their orders, and what is only looked for as it stands.
  private static let all: [Hidden.Word] = [
    Hidden.Word(name: "Nora Qvarn", [.init("Nora", .paired), .init("Qvarn", .alone)]),
    Hidden.Word(name: "Grace Young", [.init("Grace", .paired), .init("Young", .paired)]),
    Hidden.Word(
      name: "Ana de la Paz",
      [.init("Ana", .paired), .init("de", .between), .init("la", .between), .init("Paz", .alone)]),
    Hidden.Word(name: "O'Brien", [.init("O'Brien", .alone)]), Hidden.Word(name: "Wu", [.init("Wu", .alone)]),
    Hidden.Word(name: "Zoë Strauß", [.init("Zoë", .paired), .init("Strauß", .alone)]), Hidden.Word("AB 7731 0052"),
    Hidden.Word("12 High Street, Hexham"), Hidden.Word(asItStands: "12 High Street"),
    Hidden.Word(asItStands: "12 2nd Street"),
    Hidden.Word("9 June 1994", others: ["9 June 1994", "June 9, 1994", "1994-06-09", "09/06/1994"]),
    Hidden.Word("4417 1234 5678 9113 04/28"), Hidden.Word("nora.qvarn@example.com"),
    Hidden.Word(name: "王小明", [.init("王小明", .alone)]),
  ]
  private static let pages = [
    "we told QVARN that N. Qvarn and Qvarn, Nora are one", "N O R A  Q V A R N",
    "Ms Young, Young Grace and Grace M. Young",
    "Ana Paz and PAZ", "o’brien, O'BRIEN and OBrien", "Mr Wu and wu", "Strauss, STRAUß and Zoe Strauss",
    "7731-0052 and AB77310052",
    "at 12 High Street.", "12 HIGH STREET", "(12 High Street)", "he lives at 12 High Street, Hexham NE46 9ZZ",
    "at 12 2nd Street",
    "born June 9, 1994", "1994-06-09", "09/06/1994", "4417 1234 5678 9113", "4417123456789113",
    "NORA.QVARN@EXAMPLE.COM", "王 小 明",
    "nothing of anybody is on this page",
  ]

  @Test("It finds the same as the last look does, whatever is looked for", arguments: all.indices)
  func findsTheSame(index: Int) {
    let word = Self.all[index]
    var count = 0
    for page in Self.pages {
      let words = words(page)
      let held = LastLook.places(of: [HeldText(word)], on: Page.ID(), among: words.map { FoundWord($0, in: .zero) })
      let found = SoughtDetails([word]).places(among: [words])[0]
      #expect(found.count == held.count, "\(word.text) on: \(page)")
      #expect(found.map { words[$0.words].joined(separator: " ") } == held.map(\.said))
      count += held.count
    }
    #expect(count > 0, "\(word.text) stands on none of the pages, so this says nothing")
  }

  // MARK: Many at once

  private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state ^ (state >> 31)
    }
  }

  @Test("The table finds the same as asking for each by itself, also for few letters and for many", arguments: 1...20)
  func table(seed: UInt64) {
    var random = Seeded(state: seed &* 7_919)
    // So few letters that much of it begins alike.
    func letters(_ count: ClosedRange<Int>) -> String {
      String((0..<Int.random(in: count, using: &random)).map { _ in "ab1ж".randomElement(using: &random) ?? "a" })
    }
    let wanted = (0..<60).map { _ in (0..<Int.random(in: 0...3, using: &random)).map { _ in letters(1...14) } }
    let table = SoughtTable(wanted)
    for _ in 0..<60 {
      let text = letters(0...40)
      let said = HeldText.Said(text)
      #expect(said.joined == text)
      #expect(table.here(in: text) == wanted.indices.filter { wanted[$0].contains(where: said.has) }, "\(text)")
    }
  }

  @Test("Fifty thousand numbers are looked for on a hundred pages at once")
  func manyNumbers() {
    let numbers = (0..<50_000).map { String(1_000_000_000 + $0 * 104_729) }
    let sought = SoughtDetails(numbers.map { Hidden.Word($0) })
    var found = 0
    let time = Pace.work {
      for page in 0..<100 {
        let line = (0..<50).map { numbers[page * 500 + $0] }
        found += sought.places(among: line.map { [$0, "bracket", "for", "a", "shelf"] }).joined().count
      }
    }
    #expect(found == 5_000)
    // Asking each page for each of them takes half a minute.
    #expect(time < Pace.limit(.seconds(5)), "\(time)")
  }
}
