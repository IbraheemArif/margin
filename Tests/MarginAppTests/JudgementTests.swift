import Foundation
import MarginUI
import Testing

@testable import MarginApp

/// What a document says about somebody is put together here, from reasons that are written down by hand.
@Suite("Find private, how it judges")
struct JudgementTests {
  private func sighting(
    _ subject: Sighting.Subject, _ text: String, _ reasons: [(Reason.Source, PrivateKind?, Reason.Weight)],
    page: Int = 0, isOfOffice: Bool = false
  ) -> Sighting {
    Sighting(
      subject: subject, text: text, page: page, tokens: 0..<1,
      reasons: reasons.map { Reason($0.0, $0.1, $0.2, page: page) }, isOfOffice: isOfOffice)
  }
  private func person(
    _ given: String, _ family: String, _ reasons: [(Reason.Source, PrivateKind?, Reason.Weight)], page: Int = 0
  ) -> Sighting {
    let words = (given + " " + family).split(separator: " ").map(String.init)
    let name =
      given.isEmpty
      ? PersonName(words) : PersonName(given: given.split(separator: " ").map(String.init), family: [family])
    return sighting(.person(name), words.joined(separator: " "), reasons, page: page)
  }
  private func judge(_ sightings: [Sighting]) -> [Judgement.Verdict] {
    Judgement(sightings) { ["rose", "mark", "field"].contains($0) }.verdicts
  }

  // MARK: Kinds and weights

  @Test("One strong reason is enough, two that are fair are as well, and one of them isn't")
  func weights() {
    func isFound(_ weights: Reason.Weight...) -> Bool {
      let sources: [Reason.Source] = [.firstName, .recogniser, .wayOfWriting]
      let reasons = zip(sources, weights).map { ($0, PrivateKind?.some(.name), $1) }
      return !judge([person("Nora", "Ellis", reasons)]).isEmpty
    }
    #expect(isFound(.strong) && isFound(.fair, .fair) && isFound(.fair, .weak, .weak))
    #expect(!isFound(.fair) && !isFound(.fair, .weak))
  }

  @Test("However often a source says the same, it counts once")
  func sourcesCountOnce() {
    let seen = (0..<9).map { person("Nora", "Ellis", [(.firstName, .name, .fair)], page: $0) }
    #expect(judge(seen).isEmpty)
    #expect(judge(seen + [person("Nora", "Ellis", [(.wayOfWriting, .name, .fair)], page: 9)]).count == 1)
  }

  @Test("The kind is the one that most speaks for. Of two that are equal a label decides, and then what does more harm")
  func kinds() {
    func kind(_ reasons: [(Reason.Source, PrivateKind?, Reason.Weight)]) -> PrivateKind? {
      judge([sighting(.number("046454286"), "046 454 286", reasons)]).first?.kind
    }
    #expect(kind([(.phoneShape, .phone, .strong), (.label, .number, .certain)]) == .number)
    #expect(kind([(.shape, .tax, .certain), (.label, .number, .certain)]) == .number)
    #expect(kind([(.phoneShape, .phone, .strong), (.shape, .tax, .strong)]) == .tax)
    #expect(kind([(.longNumber, .number, .strong), (.notPrivateLabel, nil, .certain)]) == nil)
    // It has a label on one page, and on another it stands beside something else.
    let two = [
      sighting(.number("20418844"), "20418844", [(.longNumber, .number, .weak), (.notPrivateLabel, nil, .certain)]),
      sighting(.number("20418844"), "20418844", [(.label, .number, .strong)], page: 3),
    ]
    #expect(judge(two).map(\.kind) == [.number])
  }

  @Test("A detail keeps why it was found, the strongest first, and on which page")
  func reasonsAreKept() throws {
    let found = judge([
      person("Nora", "Ellis", [(.firstName, .name, .weak)], page: 1),
      person("Nora", "Ellis", [(.title, .name, .strong), (.firstName, .name, .fair)], page: 4),
    ])
    let reasons = try #require(found.first).reasons
    #expect(reasons.map(\.source) == [.title, .firstName] && reasons.map(\.weight) == [.strong, .fair])
    #expect(reasons.map(\.page) == [4, 4] && reasons.allSatisfy { $0.kind == .name })
  }

  // MARK: What belongs together

  @Test("A number is one detail however it is grouped, with its country and with letters before it")
  func numbersBelongTogether() {
    let reasons: [(Reason.Source, PrivateKind?, Reason.Weight)] = [(.label, .number, .certain)]
    let found = judge([
      sighting(.number("447700900318"), "+44 7700 900318", [(.phoneShape, .phone, .certain)]),
      sighting(.number("07700900318"), "07700 900318", [(.phoneShape, .phone, .strong)]),
      sighting(.number("PA77310052"), "PA 77310052", reasons), sighting(.number("77310052"), "77310052", reasons),
      sighting(.number("0052"), "0052", reasons),
    ])
    #expect(found.map(\.sightings) == [[0, 1], [2, 3], [4]])
    #expect(found.map(\.text) == ["+44 7700 900318", "PA 77310052", "0052"])
    // *0052* is in the other one, and in many more.
    #expect(found.map(\.sought.isEmpty) == [false, false, true])
  }

  @Test("Somebody is one detail with all ways of writing them, and the family alone goes with each of the family")
  func peopleBelongTogether() {
    let sure: [(Reason.Source, PrivateKind?, Reason.Weight)] = [(.title, .name, .strong)]
    let found = judge([
      person("", "Ellis", sure), person("Nora Jane", "Ellis", sure), person("N.", "Ellis", sure),
      person("Tom", "Ellis", sure), person("Nora", "Ellis", sure),
    ])
    #expect(found.map(\.text) == ["Nora Jane Ellis", "Tom Ellis"])
    #expect(found.map { $0.sightings.sorted() } == [[0, 1, 2, 4], [0, 3]])
  }

  @Test("What speaks against a word in one place takes nobody away who is named in another")
  func objectionsStayWhereTheyAre() {
    let found = judge([
      person("", "Ellis", [(.firstName, .name, .weak), (.placeWord, nil, .strong)]),
      person("Nora", "Ellis", [(.title, .name, .strong)], page: 1),
    ])
    #expect(found.map(\.text) == ["Nora Ellis"] && found.map(\.sightings) == [[1]])
  }

  @Test("Whose name is a word as well isn't looked for by that word alone")
  func everydayNames() throws {
    let found = judge([person("Rose", "Field", [(.title, .name, .strong)])])
    let sought = try #require(found.first).sought
    #expect(found[0].everydayNames == ["rose", "field"])
    #expect(sought.map(\.text).sorted() == ["R Field", "Rose Field"])
  }

  @Test("The number of an office begins off, unless a label says somewhere that it is somebody's")
  func officePhones() {
    let shape: [(Reason.Source, PrivateKind?, Reason.Weight)] = [(.phoneShape, .phone, .strong)]
    let head = sighting(.number("5550100177"), "555-010-0177", shape, isOfOffice: true)
    let label = sighting(.number("5550100177"), "555-010-0177", shape + [(.label, .phone, .certain)], page: 1)
    #expect(judge([head]).map(\.beginsOn) == [false])
    #expect(judge([head, label]).map(\.beginsOn) == [true])
  }

  // MARK: Names

  @Test(
    "Two ways of writing can be one person",
    arguments: [
      ("N. Ellis", "Nora Ellis", true), ("Ellis", "Nora Ellis", true), ("Nora Ellis", "Nora Jane Ellis", true),
      ("Jane Ellis", "Nora Jane Ellis", false), ("Tom Ellis", "Nora Ellis", false), ("T. Ellis", "Nora Ellis", false),
      ("Nora Ellis", "N. J. Ellis", true), ("NORA ELLIS", "Nora Ellis", true), ("Zoé Ellis", "Zoe Ellis", true),
      ("Nora Ellis", "Nora Ellis-Hart", true), ("Nora Hart", "Nora Ellis", false), ("N.", "Nora Ellis", false),
    ])
  func namesFit(short: String, long: String, isOne: Bool) {
    func name(_ said: String) -> PersonName {
      let words = said.split(separator: " ").map(String.init)
      return words.count == 1
        ? PersonName(words) : PersonName(given: words.dropLast(), family: [words[words.count - 1]])
    }
    #expect(name(short).fits(into: name(long)) == isOne)
  }

  @Test("In any order they fit if nobody can say which is the family")
  func unorderedNamesFit() {
    let whole = PersonName(given: ["Nora"], family: ["Ellis"])
    #expect(PersonName(["ELLIS", "NORA"]).fits(into: whole))
    #expect(PersonName(given: ["María"], family: ["de", "la", "Cruz"]).saying.map(\.letters) == ["maria", "cruz"])
  }
}
