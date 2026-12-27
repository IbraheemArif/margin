import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Blanks that are known for each page, whatever the rules that find blanks become. Their areas are measured the way the
/// file measures.
struct GivenForm: FormReading {
  let pages: [[FormBlank]]

  /// The ten blanks of each page of `Papers.longForm`.
  static func long(_ count: Int) -> GivenForm {
    let kinds: [DetailKind?] = [
      .name, .givenName, .familyName, .phone, .email, .address, .city, .postcode, .cityAndPostcode, nil,
    ]
    let page = zip(Papers.longFormNames, kinds).enumerated().map { row, named in
      let line = Papers.longFormLine(row)
      var blank = FormBlank(
        id: "row \(row)", kind: .line, area: CGRect(x: line.minX, y: 792 - line.maxY, width: line.width, height: 22),
        name: named.0, detail: named.1)
      if named.1 == nil { blank.date = DateAsked(label: named.0, printed: "") }
      return blank
    }
    return GivenForm(pages: Array(repeating: page, count: count))
  }

  static let details = Engines.nora.merging([.email: "nora@example.com"]) { first, _ in first }

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    guard let (_, index) = page.source, pages.indices.contains(index) else { return FormPage([]) }
    return FormPage(
      pages[index].map { blank in
        var blank = blank
        blank.area = blank.area.applying(page.fromFile)
        return blank
      }, isClearlyForm: true)
  }

  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

/// Going through a form where something is proposed in nearly every blank, and only what is likely to be the person's own.
/// What it stops at besides, and how it ends, is in `TheWalkTests`.
extension WindowTests {
  /// A made-up form with every trap, read the way any PDF is.
  private func traps(_ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await opened(Papers.traps(), .real(Keeper(WorkInMemory(details: Engines.nora))), .moves, work)
  }

  /// Thirty blanks on three pages, each of them with something to propose.
  private func longForm(
    _ movement: Movement = .moves, size: CGSize = Hand.usualSize, _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await given(.long(3), movement, size: size, work)
  }

  private func given(
    _ form: GivenForm, _ movement: Movement = .moves, size: CGSize = Hand.usualSize,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    var engines = Engines.standIns(Keeper(WorkInMemory(details: GivenForm.details)))
    engines.forms = form
    try await opened(Papers.longForm(form.pages.count), engines, movement, size: size, work)
  }

  private func opened(
    _ paper: Data, _ engines: Engines, _ movement: Movement = .moves, size: CGSize = Hand.usualSize,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop(movement) {
      let file = FileManager.default.temporaryDirectory.appending(path: "form-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: engines, size: size)
      defer { hand.close() }
      #expect(hand.open(file))
      hand.model.choose(.fill)
      #expect(hand.wait(20) { hand.model.packet.pages.allSatisfy { hand.model.blanks[$0.id] != nil } })
      hand.settle(0.3)
      try work(hand)
    }
  }

  /// Which page each proposal is on, and the name of its blank.
  private func proposed(_ model: DocumentModel) -> [String] {
    model.fillable.compactMap { place, _ in
      model.blank(at: place).map { "\((model.packet.index(of: place.page) ?? 0) + 1) \($0.name)" }
    }
  }

  @Test("On a form full of traps only the applicant's own blanks are proposed, and the dates are left to signing")
  func traps() async throws {
    try await traps { hand in
      let model = hand.model
      // Before, the former addresses, the employer, the emergency contact and the second applicant got them too.
      #expect(proposed(model) == ["1 Your name", "1 Phone", "1 Address", "1 City", "1 Postcode", "2 Name"])
      let address = try #require(model.fillable.first { model.blank(at: $0.place)?.name == "Address" })
      #expect(model.blank(at: address.place)?.area.midY ?? 0 > 600, "the one under About you")
      #expect(
        model.datesWithLines.count == 2 && model.stopsLeft == model.waitingCount - 4, "not the lines nor their dates")
      #expect(model.headOffers.first?.title == "Go through \(model.stopsLeft + 1) blanks" && model.stopsLeft > 6)
      #expect(model.datesToSign.isEmpty, "nobody knows yet which of the two applicants this is")
    }
  }

  @Test("A value is proposed once unless two blanks are named alike, and never in two rows of a table")
  func proposedOnce() async throws {
    func blank(_ id: String, _ name: String, _ kind: DetailKind, y: CGFloat) -> FormBlank {
      FormBlank(id: id, kind: .line, area: CGRect(x: 72, y: y, width: 300, height: 22), name: name, detail: kind)
    }
    let first = [
      blank("name", "Your name", .name, y: 700), blank("address", "Address", .address, y: 640),
      blank("letters", "Address for letters", .address, y: 580),
      blank("row 1", "Name", .name, y: 500), blank("row 2", "Name", .name, y: 474),
    ]
    let second = [blank("print", "Print name", .name, y: 700), blank("home", "Home address", .address, y: 640)]
    try await given(GivenForm(pages: [first, second])) { hand in
      let model = hand.model
      let values = model.fillable.map { "\($0.place.blank) \($0.value)" }
      #expect(
        values == [
          "name Nora Ellis", "address 14 Alder Lane, Apartment 3", "row 1 Nora Ellis", "print Nora Ellis",
          "home 14 Alder Lane, Apartment 3",
        ])
      // What is left empty where it was proposed may be meant for the next one that asks for it.
      model.take(.fillIn)
      hand.press(.enter)
      #expect(model.activeBlank?.blank == "address")
      hand.press(.delete)
      #expect(model.activeBlank?.blank == "letters" && model.proposalInHand?.value == "14 Alder Lane, Apartment 3")
      #expect(model.goingThrough?.position == 3 && model.goingThrough?.count == 7)
    }
  }

  @Test(
    "The whole note of each blank lies under the head of the margin, however high the window is, and under that of a crooked page",
    arguments: [600, 720, 900], [false, true])
  func allOfTheNoteIsSeen(height: CGFloat, isCrooked: Bool) async throws {
    try await given(GivenForm.long(3), size: CGSize(width: 1_280, height: height)) { hand in
      let model = hand.model
      if isCrooked {
        for page in model.packet.pages { model.texts.read(page) }
        try #require(hand.wait(30) { model.packet.pages.allSatisfy(model.texts.isRead) })
        for page in model.packet.pages { model.crooked[page.id] = page.look }
      }
      let crooked = isCrooked ? 30 + Measure.noteSpacing : 0
      model.take(.fillIn)
      for index in 0..<30 {
        guard let place = model.activeBlank else {
          Issue.record("nothing is proposed at \(index)")
          return
        }
        hand.settle(0.7)
        let note = try self.noteUnderTheHead(NoteTarget.blank(place).id, hand)
        // Beside the very top of the document it lies a little lower than its blank instead.
        if hand.desk.place.scroll + hand.desk.place.paperTop > 0.5 {
          #expect(note.top >= note.head + crooked - 1, "\(index): \(note)")
        }
        #expect(note.top + note.height < hand.desk.viewport.height, "\(index): \(note)")
        hand.press(.enter)
      }
    }
  }

  @Test("Thirty blanks with three that aren't needed are done with Return and Delete alone, one key for each")
  func thirtyWithKeys() async throws {
    try await longForm { hand in
      let model = hand.model
      #expect(model.head.next?.title == "Go through 30 blanks")
      // The third, fourth and fifth on the second page are somebody else's.
      let wrong: Set<Int> = [15, 16, 17]
      var presses = 1
      hand.press(.enter)
      #expect(model.goingThrough != nil && model.packet.pages.allSatisfy { $0.marks.isEmpty })
      for index in 0..<30 {
        #expect(model.goingThrough?.position == index + 1 && model.goingThrough?.count == 30, "at \(index)")
        // One Delete right after another only takes back a word.
        if wrong.contains(index - 1), wrong.contains(index) { hand.settle(1.1) }
        hand.press(wrong.contains(index) ? .delete : .enter)
        presses += 1
      }
      #expect(model.goingThrough == nil && model.activeBlank == nil && presses == 31)
      let written = model.packet.pages.map { $0.marks.compactMap(\.answer?.blank) }
      #expect(written.map(\.count) == [10, 7, 10])
      #expect(Set(written[1]).isDisjoint(with: ["row 5", "row 6", "row 7"]))
      #expect(model.waitingCount == 0, "what was left empty isn't needed")
      #expect(hand.desk.accessibility.said == "Ready to send. Filled in, three left empty.")
    }
  }

  /// The note of a blank that is done goes from the very place where the next one comes.
  @Test(
    "The same is done with the pointer alone: one click on Go through, and one on Use or Leave empty for each",
    arguments: Movement.allCases)
  func thirtyWithThePointer(_ movement: Movement) async throws {
    try await longForm(movement) { hand in
      let model = hand.model
      let words = Words.current.margin
      let wrong: Set<Int> = [15, 16, 17]
      var clicks = 1
      #expect(hand.press("Go through 30 blanks"))
      for index in 0..<30 {
        guard let place = model.activeBlank, let name = model.blank(at: place)?.name,
          let value = model.proposalInHand?.value
        else {
          Issue.record("nothing is proposed at \(index)")
          return
        }
        #expect(hand.press(wrong.contains(index) ? words.leaveEmptyNamed(name) : words.useNamed(value, name)))
        #expect(model.activeBlank != place, "the click for \(name) at \(index) is taken")
        clicks += 1
      }
      #expect(model.goingThrough == nil && clicks == 31)
      #expect(model.packet.pages.map { $0.marks.count } == [10, 7, 10])
    }
  }

  @Test("Nothing is written before Use. Typing counts as done, Tab leaves a blank, and each Use is one step of undo")
  func goingThrough() async throws {
    try await longForm { hand in
      let (model, desk) = (hand.model, hand.desk)
      model.take(.fillIn)
      let first = try #require(model.activeBlank)
      #expect(model.proposalInHand?.value == "Nora Ellis" && model.packet.pages.allSatisfy { $0.marks.isEmpty })
      #expect(desk.pageLayers[first.page]?.live.sublayers?.contains { $0.opacity == 0.4 } == true, "it stands pale")
      #expect(
        desk.accessibility.said
          == "Your name, page 1, 1 of 30, Nora Ellis. Return uses it. Tab goes on without it. Delete leaves it empty.")
      #expect(desk.margin.notes.contains { $0.kind == .stop(.proposal("Nora Ellis")) })
      #expect(model.head.title == "1 of 30" && model.head.detail == "Return uses it. Tab goes on without it.")

      hand.press(.enter)
      #expect(model.answer(in: first)?.answer?.value == "Nora Ellis" && model.goingThrough?.position == 2)
      #expect(desk.pageLayers[first.page]?.live.sublayers?.contains { $0.opacity == 0.4 } == true, "the next one")
      model.undo()
      #expect(
        model.answer(in: first) == nil && model.activeBlank == first, "one Use is one step, and the hand goes back")
      #expect(model.goingThrough?.position == 1 && model.proposalInHand?.value == "Nora Ellis", "and it waits again")
      model.redo()
      #expect(model.answer(in: first)?.answer?.value == "Nora Ellis" && model.activeBlank == first)
      hand.press(.enter)

      // Something else is typed over what is proposed, and Return goes on with it.
      let second = try #require(model.activeBlank)
      hand.type("Nell")
      #expect(model.proposalInHand == nil && model.answer(in: second)?.answer?.value == "Nell")
      hand.press(.enter)
      #expect(model.answer(in: second)?.answer?.value == "Nell" && model.goingThrough?.position == 3)
      // Tab leaves one as it is.
      let third = try #require(model.activeBlank)
      hand.press(.tab)
      #expect(model.answer(in: third) == nil && model.goingThrough?.position == 4)

      // Escape stops where it is, and what was done stays done.
      hand.press(.escape)
      #expect(model.goingThrough == nil && model.activeBlank == nil && model.packet.pages[0].marks.count == 2)
      #expect(model.head.next?.title == "Go through 28 blanks", "what was left as it is still waits")

      // All the rest goes in at once, as one step.
      model.take(.fillIn)
      #expect(model.activeBlank == third, "what was left before is proposed again")
      model.take(.useTheRest)
      model.hurry()
      #expect(model.goingThrough == nil && model.packet.pages.map { $0.marks.count } == [10, 10, 10])
      model.undo()
      #expect(model.packet.pages.map { $0.marks.count } == [2, 0, 0])
    }
  }

  @Test("In a small window each blank comes into view with its note, and Stop in the head ends it")
  func smallWindow() async throws {
    try await longForm(size: CGSize(width: 900, height: 600)) { hand in
      let (model, desk) = (hand.model, hand.desk)
      model.take(.fillIn)
      for index in 0..<13 {
        hand.settle(0.6)
        let place = try #require(model.activeBlank)
        let blank = try #require(model.blank(at: place))
        // The end of a long line may lie out of view, but not where somebody begins to write.
        let start = CGRect(origin: blank.area.origin, size: CGSize(width: 200, height: blank.area.height))
        let area = try #require(desk.sheet(of: place.page)).onDesk(start)
        #expect(desk.visible.contains(area), "blank \(index) is in view")
        let use = Words.current.margin.useNamed(model.proposalInHand?.value ?? "", blank.name)
        let button = try #require(hand.frame(of: use), "its note is there")
        #expect(CGRect(origin: .zero, size: hand.window.frame.size).contains(button))
        hand.press(.enter)
      }
      #expect(model.goingThrough?.position == 14)
      #expect(hand.press(Words.current.margin.stop))
      #expect(model.goingThrough == nil && model.packet.pages.flatMap(\.marks).count == 13)
    }
  }
}
