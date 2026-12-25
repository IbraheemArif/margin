import CoreGraphics
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// Whoever looks a second time has read the list once. What they left then is left on purpose, and so is what they put back.
@MainActor
@Suite("What was left readable begins without a tick in every later look")
struct LeftReadableTests {
  /// Two pages of a bank: whoever has the account, somebody else who is named, and the box and the number of the bank.
  private static let statement: [[CoverDesk.Print]] = (0..<2).map { page in
    [
      ("PO Box 7741, Port Ellery, ON M4C 1B5", 72, 720), ("Account number: 8835 2210 4471", 72, 690),
      ("Routing number: 242076591", 72, 670), ("Ms Ottilie Qvarn", 72, 640),
      ("Sep \(page + 4)  Zelle to Peder Zelbrod", 72, 600), ("Ottilie Qvarn pays the rent.", 72, 570),
    ]
  }

  private struct Row: Equatable, CustomStringConvertible {
    var text: String
    var ticked, places: Int
    var description: String { "\(text) \(ticked) of \(places)" }
  }

  /// Looks once more, and says what is in the list with how many of its places are ticked.
  @discardableResult
  private func look(_ desk: CoverDesk) async throws -> [Row] {
    desk.model.endHiding()
    desk.model.beginHiding()
    try await desk.until("the list") { desk.model.hiding == nil || desk.model.hiding?.choice != nil }
    return rows(desk)
  }

  private func rows(_ desk: CoverDesk) -> [Row] {
    guard let choice = desk.model.hiding?.choice else { return [] }
    return choice.findings.details.indices.filter { choice.findings.details[$0].beginsOn }.map { index in
      Row(
        text: choice.findings.details[index].text, ticked: choice.takenCount(of: index),
        places: choice.findings.entries(of: index).count)
    }
  }

  private func toggle(_ text: String, in desk: CoverDesk) throws {
    let details = try #require(desk.model.hiding?.choice?.findings.details)
    desk.model.toggleHiding(detail: try #require(details.firstIndex { $0.text.contains(text) }, "\(text)"))
  }

  private func blackOut(_ desk: CoverDesk) async throws {
    desk.model.hideWhatWasFound()
    try await desk.settle()
  }

  /// The black over some words, from the list.
  private func black(_ words: String, on index: Int, in desk: CoverDesk) throws -> Mark.ID {
    try #require(desk.page(index).marks.first { $0.blackout?.text?.contains(words) == true }?.id, "\(words)")
  }

  /// Adds a page behind the others.
  private func add(_ lines: [String], to desk: CoverDesk) async throws {
    let file = desk.folder.appending(path: "More.pdf")
    try CoverDesk.pdf([lines.enumerated().map { ($1, 72, 700 - CGFloat($0) * 30) }]).write(to: file)
    let count = desk.model.packet.pages.count
    await desk.model.insert([file], at: count).value
    #expect(desk.model.packet.pages.count == count + 1)
  }

  @Test(
    "A detail that was unticked at Black out isn't ticked in a second or a third look, also on a page that was turned")
  func details() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let first = try await look(desk)
    #expect(first.allSatisfy { $0.ticked == $0.places } && first.count == 5, "\(first)")
    try toggle("Zelbrod", in: desk)
    try toggle("PO Box", in: desk)
    try await blackOut(desk)
    let left = first.filter { $0.text.contains("Zelbrod") || $0.text.contains("PO Box") }
      .map { Row(text: $0.text, ticked: 0, places: $0.places) }
    #expect(left.count == 2)
    #expect(try await look(desk) == left)
    #expect(desk.model.hiding?.choice?.coveredCount == 0)
    desk.model.endHiding()
    desk.model.turnPages([desk.page(0).id])
    #expect(try await look(desk) == left)
    await desk.close()
  }

  @Test("What was left as a whole stays unticked on a page that is added, and everything else there begins as always")
  func newPage() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    try await look(desk)
    try toggle("Zelbrod", in: desk)
    try await blackOut(desk)
    try await add(["Dear Mr Peder Zelbrod,", "Ottilie Qvarn pays the rent.", "Dear Ms Nora Ellis,"], to: desk)
    let rows = try await look(desk)
    #expect(rows.first { $0.text.contains("Zelbrod") }.map { [$0.ticked, $0.places] } == [0, 3], "\(rows)")
    #expect(
      rows.filter { !$0.text.contains("Zelbrod") }.map { [$0.ticked, $0.places] } == [[1, 1], [1, 1]], "\(rows)")
    await desk.close()
  }

  @Test("A single place that was left out isn't ticked, and Undo brings back the ticks of all others")
  func places() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let first = try await look(desk)
    let name = try #require(first.first { $0.text.contains("Qvarn") })
    let there = try #require(desk.model.hiding?.found)
    let place = try #require(
      there.indices.last { there[$0].place.text.contains("Ottilie Qvarn") && there[$0].place.page == desk.page(0).id })
    desk.model.toggleHiding(at: place)
    try await blackOut(desk)
    #expect(try await look(desk) == [Row(text: name.text, ticked: 0, places: 1)])
    desk.model.endHiding()
    desk.model.undo()
    try await desk.settle()
    // All of it can be read again, and the list is as it was when the button was pressed.
    let again = try await look(desk)
    #expect(again.map(\.places) == first.map(\.places))
    #expect(
      again.map(\.ticked) == first.map { $0.text == name.text ? $0.places - 1 : $0.places }, "\(again)")
    #expect(desk.model.hiding?.isCovered(place) == false)
    await desk.close()
  }

  @Test("If some of it is black, only the places that were left or put back stay unticked, and not one on another page")
  func newPlace() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let model = desk.model
    try await look(desk)
    let there = try #require(model.hiding?.found)
    let place = try #require(there.indices.first { there[$0].place.text.contains("Peder Zelbrod") })
    model.toggleHiding(at: place)
    try await blackOut(desk)
    model.putBack(try black("8835 2210 4471", on: 1, in: desk))
    try await add(["Dear Mr Peder Zelbrod,", "Account number: 8835 2210 4471"], to: desk)
    let rows = try await look(desk)
    #expect(rows.map { [$0.ticked, $0.places] } == [[1, 2], [1, 2]], "\(rows)")
    let added = desk.page(2).id
    #expect(model.hiding?.covered.map(\.place.page) == [added, added])
    await desk.close()
  }

  @Test("What was put back altogether was left as a whole, also on a page that is added")
  func putBackAltogether() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let model = desk.model
    try await look(desk)
    try await blackOut(desk)
    for page in 0..<2 { model.putBack(try black("242076591", on: page, in: desk)) }
    try await add(["Routing number: 242076591", "Ottilie Qvarn pays the rent."], to: desk)
    let rows = try await look(desk)
    #expect(rows.map { [$0.ticked, $0.places] } == [[0, 3], [1, 1]], "\(rows)")
    await desk.close()
  }

  @Test(
    "A place is known again after its page was turned or cropped, beside others that say the same",
    arguments: [true, false])
  func turnedAndCropped(_ isPutBack: Bool) async throws {
    let lines = (0..<4).map { ("Ottilie Qvarn pays the rent.", 72, CGFloat(700 - $0 * 60)) as CoverDesk.Print }
    let desk = try CoverDesk(CoverDesk.pdf([lines]))
    let (model, id) = (desk.model, desk.page(0).id)
    try await look(desk)
    if !isPutBack { model.toggleHiding(at: 2) }
    try await blackOut(desk)
    if isPutBack {
      model.putBack(try #require(desk.page(0).marks.first { abs($0.frame.midY - 584) < 8 }).id)
    }
    #expect(desk.page(0).blackoutCount == 3)
    for turn in 0..<4 {
      if turn > 0 { model.turnPages([id]) }
      #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[0, 1]], "turned \(turn) times")
      model.endHiding()
    }
    model.turnPages([id])
    // The first line is cut off, so that the third one is the second.
    #expect(model.change { try $0.crop([id: CGRect(x: 40, y: 300, width: 500, height: 370)]) })
    #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[0, 1]], "cropped")
    // One that can't be black any more and was to be is ticked beside it.
    model.endHiding()
    let mark = try #require(desk.page(0).marks.first)
    _ = model.change { $0.delete(marks: [mark.id]) }
    #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[1, 2]])
    await desk.close()
  }

  @Test("What was put back isn't ticked, whichever way it was", arguments: ["the note", "the Delete key"])
  func putBack(_ way: String) async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let model = desk.model
    try await look(desk)
    try await blackOut(desk)
    #expect(try await look(desk) == [])
    let mark = try black("242076591", on: 0, in: desk)
    if way == "the note" { model.putBack(mark) } else { model.delete([mark]) }
    let left = [Row(text: "242076591", ticked: 0, places: 1)]
    #expect(try await look(desk) == left, "\(rows(desk))")
    // Undo makes it black again, and Redo puts it back.
    model.endHiding()
    model.undo()
    #expect(try await look(desk) == [])
    model.endHiding()
    model.redo()
    #expect(try await look(desk) == left, "\(rows(desk))")
    // Without that and without the black it was never put back.
    model.endHiding()
    model.undo()
    model.undo()
    let all = try await look(desk)
    #expect(all.allSatisfy { $0.ticked == $0.places } && all.count == 5, "\(all)")
    await desk.close()
  }

  @Test("A tick given by hand counts from then on, and one that was taken away only if Black out was pressed")
  func byHand() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    try await look(desk)
    try toggle("Zelbrod", in: desk)
    // The list is closed without Black out.
    #expect(try await look(desk).allSatisfy { $0.ticked == $0.places })
    try toggle("Zelbrod", in: desk)
    try await blackOut(desk)
    #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[0, 2]])
    try toggle("Zelbrod", in: desk)
    #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[2, 2]])
    try await blackOut(desk)
    try await add(["Dear Mr Peder Zelbrod,"], to: desk)
    #expect(try await look(desk).map { [$0.ticked, $0.places] } == [[1, 1]])
    await desk.close()
  }

  @Test("If nothing could be blacked out nothing was left either")
  func failed() async throws {
    let desk = try CoverDesk(CoverDesk.pdf(Self.statement))
    let last = desk.page(1).id
    _ = desk.model.change { packet in
      for _ in 0..<Limits.marksPerPage {
        try packet.add(.box(CGRect(x: 300, y: 300, width: 40, height: 40)), to: last)
      }
    }
    try await look(desk)
    try toggle("Zelbrod", in: desk)
    desk.model.hideWhatWasFound()
    try await desk.until("it is said") { desk.model.message?.title == Words.current.hiding.failed }
    #expect(try await look(desk).allSatisfy { $0.ticked == $0.places })
    await desk.close()
  }

  @Test("In each of the twenty papers every second look begins without a tick, whatever was left or put back")
  func papers() async throws {
    for paper in try TestPaper.names(in: TestPaper.folder, areScans: false) {
      let desk = try CoverDesk(Data(contentsOf: TestPaper(paper).pdf))
      let model = desk.model
      let count = try await look(desk).count
      let findings = try #require(model.hiding?.choice?.findings)
      // Every third detail, and every fifth place.
      for detail in stride(from: 0, to: count, by: 3) { model.toggleHiding(detail: detail) }
      for place in stride(from: 1, to: findings.places.count, by: 5) where model.hiding?.isCovered(place) == true {
        model.toggleHiding(at: place)
      }
      try await blackOut(desk)
      let left = try await look(desk)
      #expect(left.allSatisfy { $0.ticked == 0 } && !left.isEmpty, "\(paper): \(left)")
      model.endHiding()
      let black = model.packet.pages.flatMap(\.marks).filter(\.isBlackout).map(\.id)
      for index in stride(from: 0, to: black.count, by: 2) { model.putBack(black[index]) }
      let back = try await look(desk)
      #expect(back.allSatisfy { $0.ticked == 0 }, "\(paper), put back: \(back)")
      let (before, now) = (left.reduce(0) { $0 + $1.places }, back.reduce(0) { $0 + $1.places })
      #expect(now > before, "\(paper)")
      await desk.close()
    }
  }

  // MARK: Who is who

  private nonisolated static let pages = (0..<4).map { _ in Page.ID() }

  private nonisolated static func detail(_ kind: PrivateKind, _ text: String, _ places: [(Int, String)])
    -> PrivateDetail
  {
    PrivateDetail(
      kind: kind, text: text,
      places: places.enumerated().map { row, place in
        let area = CGRect(x: 72, y: 700 - CGFloat(row) * 20 - CGFloat(text.count), width: 90, height: 11)
        var found = FoundPlace(page: pages[place.0], areas: [area], text: place.1)
        found.order = row
        return found
      }, beginsOn: kind.isUsuallyPrivate)
  }

  /// What is ticked in a second list, after a first one in which some were unticked.
  private nonisolated func second(
    _ first: [PrivateDetail], without left: [String], _ then: [PrivateDetail], black: [Page.ID: [CGRect]] = [:]
  ) -> [String] {
    var choice = PrivateChoice(PrivateFindings(first, on: Self.pages))
    for (index, detail) in choice.findings.details.enumerated() where left.contains(detail.text) {
      choice.toggle(detail: index)
    }
    var memory = LeftReadable()
    memory.follow(choice, on: [:])
    let findings = PrivateFindings(then, on: Self.pages, black: black)
    let next = PrivateChoice(findings, known: memory.known(in: findings, on: [:]) { _ in false })
    return next.findings.details.indices.filter { next.takenCount(of: $0) > 0 }.map { next.findings.details[$0].text }
  }

  @Test("Another one of the family is somebody else, and a name that is written in more ways is the same")
  nonisolated func families() {
    let ada = Self.detail(.name, "Ada Ellis", [(0, "Ada Ellis"), (0, "Ellis")])
    let tom = Self.detail(.name, "Tom Ellis", [(1, "Tom Ellis"), (1, "Ellis")])
    #expect(second([ada], without: ["Ada Ellis"], [ada, tom]) == ["Tom Ellis"])
    let more = Self.detail(.name, "Ada Mary Ellis", [(0, "ADA ELLIS"), (0, "Ellis"), (2, "Ada Mary Ellis")])
    #expect(second([ada], without: ["Ada Ellis"], [more, tom]) == ["Tom Ellis"])
    #expect(second([ada, tom], without: [], [more, tom]).count == 2)
  }

  @Test("A number is known by its digits, and what begins off stays off once something else was blacked out")
  nonisolated func numbers() {
    let account = Self.detail(.number, "8835 2210 4471", [(0, "8835 2210 4471")])
    let same = Self.detail(.number, "8835-2210-4471", [(2, "8835-2210-4471")])
    let other = Self.detail(.number, "8835 2210 4479", [(2, "8835 2210 4479")])
    #expect(second([account], without: ["8835 2210 4471"], [same, other]) == ["8835 2210 4479"])
    // The page with the number is gone, and nothing but a date is left.
    let date = Self.detail(.date, "3 May", [(1, "3 May")])
    #expect(second([account, date], without: [], [date]) == [])
    // If they came for dates, one that was left stays left.
    let later = Self.detail(.date, "9 June", [(1, "9 June")])
    #expect(second([date, later], without: ["9 June"], [date, later]) == ["3 May"])
  }
}
