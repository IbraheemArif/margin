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
    /// Who had a place when it was left out.
    var leftOut: [Int: [Int]] = [:]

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
      for place in black { leftOut[place] = nil }
    }
    mutating func take(only details: Range<Int>) {
      for detail in taken.indices { taken[detail] = details.contains(detail) ? places(of: detail) : [] }
      for place in black { leftOut[place] = nil }
    }
    mutating func toggle(place: Int) {
      let owners = taken.indices.filter { places(of: $0).contains(place) }
      if black.contains(place) {
        leftOut[place] = owners.filter { taken[$0].contains(place) }
        for detail in owners { taken[detail].remove(place) }
      } else {
        let had = owners.filter { leftOut[place]?.contains($0) == true }
        let elsewhere = owners.filter { !taken[$0].isEmpty }
        let usual = owners.filter { findings.details[$0].beginsOn }
        let now = !had.isEmpty ? had : !elsewhere.isEmpty ? elsewhere : !usual.isEmpty ? usual : owners
        for detail in now { taken[detail].insert(place) }
        leftOut[place] = nil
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
        let going = all.intersection(black)
        #expect(choice.going[detail] == going.count)
        #expect(choice.tick(of: detail) == (taken == all ? .all : going.isEmpty ? .none : .some))
      }
      let ticks = Set(details.map(choice.tick))
      #expect(choice.tick(of: kind) == (ticks == [.none] ? .none : ticks == [.all] ? .all : .some))
      let going = details.map { fresh.places(of: $0).intersection(black).count }
      #expect(choice.goingCount(of: kind) == going.reduce(0, +))
      let left = zip(details, going).count { $1 < fresh.places(of: $0).count }
      if left > 0 {
        let isAll = going.allSatisfy { $0 == 0 } && (left > 1 || !kind.isUsuallyPrivate)
        staying.append(.init(kind, count: isAll ? nil : left))
      }
    }
    // The head and the button.
    let ticked = findings.details.indices.filter { !fresh.places(of: $0).isDisjoint(with: black) }
    let isWhole = ticked.allSatisfy { fresh.taken[$0] == fresh.places(of: $0) }
    #expect(chosen.details == ticked.count && chosen.places == black.count && chosen.isWhole == isWhole)
    #expect(chosen.staying == staying)
    let said = words.chosen(chosen.details, chosen.places).filter { $0.isNumber || $0 == " " }.split(separator: " ")
    #expect(said.compactMap { Int($0) } == (ticked.isEmpty ? [] : [ticked.count, black.count]))
    let button = isWhole ? words.hide(chosen.details) : words.hidePlaces(chosen.places)
    #expect(Int(button.filter(\.isNumber)) ?? 0 == (isWhole ? ticked.count : black.count))
    // The sentence is empty of kinds if really nothing of what was found stays, and only then.
    let isAllBlack = black.count == findings.places.count
    let sentence = words.stays(chosen.staying, [])[0]
    #expect((sentence == "Nothing that was found stays readable.") == staying.isEmpty)
    #expect(staying.isEmpty == isAllBlack)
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
        if Int.random(in: 0..<4, using: &random) == 0 {
          choice.take(only: kind)
          fresh.take(only: findings.kinds[kind] ?? 0..<0)
        } else {
          choice.toggle(kind: kind)
          fresh.toggle(Array(findings.kinds[kind] ?? 0..<0))
        }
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

  @Test("Whoever only wants the account numbers gone gets nothing else covered, and reads what stays")
  func onlyOneKind() {
    let findings = PrivateFindings(
      [
        PrivateDetail(kind: .number, text: "000-417", places: [Self.place(0, 1, "000-417")], beginsOn: true),
        PrivateDetail(kind: .name, text: "Nora", places: [Self.place(0, 2, "Nora")], beginsOn: true),
        PrivateDetail(kind: .date, text: "3 May", places: [Self.place(0, 3, "3 May")], beginsOn: false),
      ], on: Self.pages)
    var choice = PrivateChoice(findings)
    choice.take(only: .number)
    #expect(choice.covered.map(\.place.text) == ["000-417"] && choice.tick(of: .number) == .all)
    #expect(Words.current.hiding.stays(choice.chosen.staying, [])[0] == "1 name and dates stay readable.")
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

  @Test("What is black already isn't found once more, and a second look ticks nothing that was left on purpose")
  func blackAndDates() {
    let date = PrivateDetail(kind: .date, text: "3 May", places: [Self.place(0, 1, "3 May")], beginsOn: false)
    let name = PrivateDetail(kind: .name, text: "Nora", places: [Self.place(0, 2, "Nora")], beginsOn: true)
    let black = [Self.pages[0]: [CGRect(x: 60, y: 40, width: 120, height: 25)]]
    let findings = PrivateFindings([date, name], on: Self.pages, black: black)
    #expect(findings.details.map(\.text) == ["3 May"])
    #expect(PrivateChoice(findings).chosen.details == 0)
    // If nothing but dates was ever found, they are what somebody came for.
    #expect(PrivateChoice(PrivateFindings([date], on: Self.pages, black: black)).chosen.details == 1)
  }

  @Test("What stays readable is said as a sentence, and gets shorter before it would be cut off")
  func staying() {
    let words = Words.current.hiding
    #expect(
      words.stays([.init(.company, count: nil), .init(.date, count: nil), .init(.amount, count: nil)], [])[0]
        == "Companies, dates and amounts stay readable.")
    #expect(
      words.stays([.init(.name, count: 1), .init(.date, count: nil)], [])[0] == "1 name and dates stay readable.")
    #expect(words.stays([.init(.phone, count: 1)], []) == ["1 phone number stays readable."])
    #expect(words.stays([], [.init(.name, count: 1)]) == ["1 name in the watermark stays readable."])
    #expect(
      words.stays([.init(.date, count: nil)], [.init(.name, count: 1), .init(.phone, count: 2)])[0]
        == "Dates stay readable, and 1 name and 2 phone numbers in the watermark.")
    let all = words.stays(PrivateKind.allCases.map { Words.Staying($0, count: 2) }, [])
    #expect(all.contains("2 identity numbers, 2 account numbers and 8 more kinds stay readable."), "\(all)")
  }

  @MainActor
  @Test("What goes with something else in one box has a dash, and isn't said to stay")
  func oneBox() async throws {
    func look(_ text: String) async throws -> (CoverDesk, PrivateChoice) {
      let desk = try CoverDesk(
        CoverDesk.pdf([[("Dear Ms Nora Ellis,", 72, 700), ("The heating was mended.", 72, 660)]]))
      let page = desk.page(0)
      desk.model.add(.text(text, at: CGPoint(x: 220, y: 300), on: page, size: 14), to: page.id)
      desk.model.beginHiding()
      try await desk.until("the list") { desk.model.hiding?.choice != nil }
      return (desk, try #require(desk.model.hiding?.choice))
    }
    let (desk, choice) = try await look("Nora Ellis, 12 March 2026")
    let date = try #require(choice.findings.details.indices.first { choice.findings.details[$0].kind == .date })
    #expect(choice.tick(of: date) == .some && choice.tick(of: .date) == .some)
    #expect(choice.chosen.staying == [])
    // Two presses on the box lead back to where they began.
    let box = try #require(choice.findings.places.indices.first { choice.findings.places[$0].place.mark != nil })
    desk.model.toggleHiding(at: box)
    #expect(desk.model.hiding?.choice?.tick(of: date) == PrivateList.Tick.none)
    desk.model.toggleHiding(at: box)
    #expect(desk.model.hiding?.choice == choice)
    await desk.close()

    // Without the tick of a name she still goes with her address.
    let (other, all) = try await look("Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5")
    let name = try #require(all.findings.details.indices.first { all.findings.details[$0].kind == .name })
    other.model.toggleHiding(detail: name)
    let now = try #require(other.model.hiding?.choice)
    #expect(now.tick(of: name) == .some && now.going[name] == 1)
    #expect(now.chosen.staying == [.init(.name, count: 1)])
    #expect(now.chosen.isWhole == false && now.chosen.places == 1)
    await other.close()
  }

  @Test("A family name that two have goes back to the one who had it")
  func sharedPlace() {
    let shared = Self.place(1, 1, "Ellis")
    let findings = PrivateFindings(
      [
        PrivateDetail(
          kind: .name, text: "Nora Ellis", places: [Self.place(0, 1, "Nora Ellis"), shared], beginsOn: true),
        PrivateDetail(kind: .name, text: "Tom Ellis", places: [Self.place(0, 2, "Tom Ellis"), shared], beginsOn: true),
      ], on: Self.pages)
    var choice = PrivateChoice(findings)
    let nora = findings.details.firstIndex { $0.text == "Nora Ellis" } ?? 0
    let tom = 1 - nora
    choice.toggle(detail: nora)
    #expect(choice.tick(of: nora) == .some && choice.tick(of: tom) == .all, "the family name goes with Tom")
    let before = choice
    let place = findings.places.indices.first { findings.places[$0].place.text == "Ellis" } ?? 0
    choice.toggle(place: place)
    #expect(!choice.isCovered(place))
    choice.toggle(place: place)
    #expect(choice == before && choice.chosen == before.chosen)
    choice.toggle(detail: tom)
    #expect(!choice.isCovered(place), "nobody who has a tick has it")
  }

  @MainActor
  @Test("The head says how many details are black only as long as that is so, and otherwise how many areas")
  func countsAfterBlackOut() async throws {
    let words = Words.current.hiding
    let lines = [
      ("Ottilie Qvarn", 700), ("22 Quill Street", 686), ("Port Ellery", 672),
      ("My account number is 8835 2210 4471", 600),
      ("Write to ottilie.qvarn@example.com", 560),
    ]
    let desk = try CoverDesk(CoverDesk.pdf([lines.map { ($0.0, 72, CGFloat($0.1)) }]))
    let model = desk.model
    func blackOut(toggling text: String? = nil) async throws {
      model.beginHiding()
      try await desk.until("the list") { model.hiding?.choice != nil }
      let details = try #require(model.hiding?.choice?.findings.details)
      if let index = details.indices.first(where: { index in text.map { details[index].text.contains($0) } == true }) {
        model.toggleHiding(detail: index)
      }
      model.hideWhatWasFound()
      try await desk.settle()
    }
    try await blackOut(toggling: "example.com")
    #expect(model.head.detail == "3 details blacked out in 3 places. Some can be missed.")
    #expect(model.heldDetailCount == 4, "an address over two lines")
    // One is put back, and something else is blacked out by hand, so that there are as many as before.
    let name = try #require(desk.page(0).marks.first { $0.blackout?.kind == .name })
    _ = model.change { $0.delete(marks: [name.id]) }
    #expect(model.head.detail == "Three areas are black. Some can be missed.")
    model.blackOut([Cover(area: CGRect(x: 300, y: 300, width: 60, height: 20))], on: desk.page(0).id)
    #expect(model.head.detail == words.areBlack(4))
    model.undo()
    model.undo()
    #expect(model.head.detail == words.doneMeans(3, 3), "all of it is as it was")
    // A second look has the address that was left, and it is ticked by hand. What is black belongs to four details now, and
    // nobody counts that.
    try await blackOut(toggling: "example.com")
    #expect(model.head.detail == "Five areas are black. Some can be missed.")
    model.send(aim: .save)
    try await desk.until("the last look") { model.sheet != nil && model.sheet != .lastLook(.working) }
    guard case .lastLook(let state) = model.sheet else {
      Issue.record("no last look")
      return
    }
    let rows: [LookRow] =
      switch state {
      case .attention(let rows, _, _), .ready(let rows): rows
      default: []
      }
    #expect(rows.first { $0.label == "Blacked out" }?.value == "5 areas, gone and checked", "\(rows)")
    model.leaveSheet()
    await desk.close()
  }
}
