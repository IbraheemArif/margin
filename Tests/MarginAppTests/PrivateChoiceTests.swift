import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What the head of the list, its lines, the sentence over the button and the button say.
@Suite("What is ticked in the list of private details")
struct PrivateChoiceTests {
  private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state ^ (state >> 31)
    }
  }

  private static let pages = (0..<6).map { _ in Page.ID() }

  private static func place(_ page: Int, _ row: Int, _ text: String) -> FoundPlace {
    var place = FoundPlace(
      page: pages[page], areas: [CGRect(x: 72, y: 20 + row * 14, width: 80, height: 11)], text: text)
    place.order = row
    return place
  }

  /// Details of all kinds, some of which begin off, and families whose name alone belongs to each of them.
  private static func details(_ random: inout Seeded) -> [PrivateDetail] {
    var row = 0
    func somewhere(_ text: String) -> FoundPlace {
      row += 1
      return place(Int.random(in: 0..<pages.count, using: &random), row, text)
    }
    var all: [PrivateDetail] = []
    for number in 0..<Int.random(in: 1...30, using: &random) {
      let kind = PrivateKind.allCases.randomElement(using: &random) ?? .name
      let places = (0..<Int.random(in: 1...7, using: &random)).map { _ in somewhere("\(kind) \(number)") }
      let beginsOn = kind.isUsuallyPrivate && Int.random(in: 0..<8, using: &random) > 0
      all.append(PrivateDetail(kind: kind, text: "\(kind) \(number)", places: places, beginsOn: beginsOn))
    }
    for family in 0..<Int.random(in: 0...2, using: &random) {
      let shared = (0..<3).map { _ in somewhere("Family \(family)") }
      for person in 0..<Int.random(in: 2...3, using: &random) {
        let own = [somewhere("Person \(person) Family \(family)")]
        all.append(
          PrivateDetail(kind: .name, text: "Person \(person) Family \(family)", places: own + shared, beginsOn: true))
      }
    }
    return all
  }

  /// The same, counted from the beginning after every tick, and in the plainest way.
  private struct Fresh {
    let findings: PrivateFindings
    /// The places that each detail takes.
    var taken: [Set<Int>]

    init(_ findings: PrivateFindings, _ choice: PrivateChoice) {
      self.findings = findings
      let isAll = !findings.details.contains { $0.beginsOn }
      taken = findings.details.indices.map { index in
        isAll || findings.details[index].beginsOn ? Self.places(of: index, findings) : []
      }
    }

    static func places(of detail: Int, _ findings: PrivateFindings) -> Set<Int> {
      Set(findings.entries(of: detail).map(findings.place))
    }
    func places(of detail: Int) -> Set<Int> { Self.places(of: detail, findings) }
    var black: Set<Int> { taken.reduce(into: []) { $0.formUnion($1) } }

    mutating func toggle(_ details: [Int]) {
      let isAll = details.allSatisfy { taken[$0] == places(of: $0) }
      for detail in details { taken[detail] = isAll ? [] : places(of: detail) }
    }
    mutating func toggle(place: Int) {
      let isBlack = black.contains(place)
      for detail in taken.indices where places(of: detail).contains(place) {
        if isBlack { taken[detail].remove(place) } else { taken[detail].insert(place) }
      }
    }
  }

  private func check(_ choice: PrivateChoice, _ fresh: Fresh) {
    let (findings, words, chosen) = (choice.findings, Words.current.hiding, choice.chosen)
    let black = fresh.black
    // On the pages.
    #expect(findings.places.indices.filter(choice.isCovered) == black.sorted())
    #expect(choice.covered.count == black.count)
    // The lines.
    var staying: [Words.Staying] = []
    for kind in PrivateKind.allCases {
      guard let details = findings.kinds[kind] else { continue }
      for detail in details {
        let (taken, all) = (fresh.taken[detail], fresh.places(of: detail))
        #expect(choice.taken[detail] == taken.count)
        #expect(choice.tick(of: detail) == (taken.isEmpty ? .none : taken == all ? .all : .some))
      }
      let ticks = Set(details.map(choice.tick))
      #expect(choice.tick(of: kind) == (ticks == [.none] ? .none : ticks == [.all] ? .all : .some))
      let left = details.count { fresh.taken[$0] != fresh.places(of: $0) }
      if left > 0 {
        let isAll = details.allSatisfy { fresh.taken[$0].isEmpty } && (left > 1 || !kind.isUsuallyPrivate)
        staying.append(.init(kind, count: isAll ? nil : left))
      }
    }
    // The head and the button.
    let ticked = findings.details.indices.filter { !fresh.taken[$0].isEmpty }
    let isWhole = ticked.allSatisfy { fresh.taken[$0] == fresh.places(of: $0) }
    #expect(chosen.details == ticked.count && chosen.places == black.count && chosen.isWhole == isWhole)
    #expect(chosen.staying == staying)
    let said = words.chosen(chosen.details, chosen.places).filter { $0.isNumber || $0 == " " }.split(separator: " ")
    #expect(said.compactMap { Int($0) } == (ticked.isEmpty ? [] : [ticked.count, black.count]))
    let button = isWhole ? words.hide(chosen.details) : words.hidePlaces(chosen.places)
    #expect(Int(button.filter(\.isNumber)) ?? 0 == (isWhole ? ticked.count : black.count))
    // The sentence is only empty of kinds if really nothing of what was found stays.
    let isAllBlack = black.count == findings.places.count
    let sentence = words.stays(chosen.staying)[0]
    #expect((sentence == "Nothing that was found stays readable.") == staying.isEmpty)
    #expect(!staying.isEmpty || isAllBlack)
  }

  @Test(
    "Whatever is ticked, the head, the lines, the sentence and the button say the same as a fresh count",
    arguments: 1...40)
  func neverDisagree(seed: UInt64) {
    var random = Seeded(state: seed &* 7_919)
    let findings = PrivateFindings(Self.details(&random), on: Self.pages)
    var choice = PrivateChoice(findings)
    var fresh = Fresh(findings, choice)
    check(choice, fresh)
    for _ in 0..<120 {
      switch Int.random(in: 0..<10, using: &random) {
      case 0, 1:
        guard let kind = findings.kinds.keys.sorted(by: { $0.rawValue < $1.rawValue }).randomElement(using: &random)
        else { continue }
        choice.toggle(kind: kind)
        fresh.toggle(Array(findings.kinds[kind] ?? 0..<0))
      case 2...5:
        guard let detail = findings.details.indices.randomElement(using: &random) else { continue }
        choice.toggle(detail: detail)
        fresh.toggle([detail])
      default:
        guard let place = findings.places.indices.randomElement(using: &random) else { continue }
        choice.toggle(place: place)
        fresh.toggle(place: place)
      }
      check(choice, fresh)
    }
  }

  @Test("The worst kind comes first, what stands there most often before the others, and each place once")
  func order() {
    let details = [
      PrivateDetail(kind: .date, text: "3 May", places: [Self.place(0, 1, "3 May")], beginsOn: false),
      PrivateDetail(kind: .name, text: "Nora", places: [Self.place(0, 2, "Nora")], beginsOn: true),
      PrivateDetail(
        kind: .name, text: "Olive", places: [Self.place(1, 3, "Olive"), Self.place(0, 9, "Olive")], beginsOn: true),
      PrivateDetail(kind: .name, text: "Ada", places: [Self.place(0, 1, "Ada")], beginsOn: true),
      PrivateDetail(
        kind: .number, text: "000-417", label: "BSB", places: [Self.place(2, 4, "000-417")], beginsOn: true),
    ]
    let findings = PrivateFindings(details, on: Self.pages)
    #expect(findings.details.indices.map(findings.words) == ["BSB 000-417", "Olive", "Ada", "Nora", "3 May"])
    #expect(
      findings.places.map(\.place.text) == ["3 May", "Nora", "Olive", "Olive", "000-417"], "one spot is one place")
    #expect(findings.onPage[Self.pages[0]] == 0..<3 && findings.onPage[Self.pages[1]] == 3..<4)
  }

  @Test("What is black already isn't found once more, and if only dates were found they are ticked")
  func blackAndDates() {
    let date = PrivateDetail(kind: .date, text: "3 May", places: [Self.place(0, 1, "3 May")], beginsOn: false)
    let name = PrivateDetail(kind: .name, text: "Nora", places: [Self.place(0, 2, "Nora")], beginsOn: true)
    let black = [Self.pages[0]: [CGRect(x: 60, y: 40, width: 120, height: 25)]]
    let findings = PrivateFindings([date, name], on: Self.pages, black: black)
    #expect(findings.details.map(\.text) == ["3 May"])
    #expect(PrivateChoice(findings).chosen.details == 1)
  }

  @Test("What stays readable is said as a sentence, and gets shorter before it would be cut off")
  func staying() {
    let words = Words.current.hiding
    #expect(
      words.stays([.init(.company, count: nil), .init(.date, count: nil), .init(.amount, count: nil)])[0]
        == "Companies, dates and amounts stay readable.")
    #expect(words.stays([.init(.name, count: 1), .init(.date, count: nil)])[0] == "1 name and dates stay readable.")
    #expect(words.stays([.init(.phone, count: 1)]) == ["1 phone number stays readable."])
    let all = words.stays(PrivateKind.allCases.map { Words.Staying($0, count: 2) })
    #expect(all.contains("2 identity numbers, 2 account numbers and 8 more kinds stay readable."), "\(all)")
  }
}
