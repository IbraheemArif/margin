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
}
