import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// The column of saved things, and saying of many blanks at once that nothing belongs there.
extension WindowTests {
  /// A form that is read by the real engine, and somebody whose details are saved and lie open beside it.
  private func withForm(
    _ size: CGSize = Hand.usualSize, _ movement: Movement = .moves, isOpen: Bool = true,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop(movement) {
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: Engines.nora))))
      defer { hand.close() }
      hand.window.setContentSize(size)
      let file = FileManager.default.temporaryDirectory.appending(path: "form-\(UUID().uuidString).pdf")
      try Papers.form().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      #expect(hand.wait(20) { hand.model.waitingCount > 3 && hand.desk.margin.notes.count > 3 })
      #expect(!hand.model.yoursIsOpen, "it waits until somebody asks for it")
      if isOpen { hand.model.switchYours() }
      hand.settle(0.3)
      try work(hand)
    }
  }

  @Test("The column opens from the View menu between the pages and the paper, and lies over nothing")
  func yoursBesideAForm() async throws {
    try await withForm(isOpen: false) { hand in
      let model = hand.model
      let stage = try #require(hand.desk.scrollView.superview as? DocumentStage)
      #expect(stage.left == PagesSize.usual.strip)
      #expect(hand.choose("Show Yours") && hand.wait { stage.left > PagesSize.usual.strip })
      #expect(model.yoursIsOpen && !hand.choose("Show Yours"), "now it would close it")
      #expect(
        stage.left == PagesSize.usual.strip + SavedColumn.width && hand.desk.scrollView.frame.minX == stage.left)
      // The paper has room between the column and the margin.
      let sheet = hand.desk.currentLayout.sheets[0].frame
      #expect(sheet.minX >= 0 && sheet.maxX + Measure.margin <= hand.desk.scrollView.frame.width + 1)
      #expect(hand.press("Hide Yours"))
      #expect(hand.wait { stage.left == PagesSize.usual.strip } && !model.yoursIsOpen)
    }
  }

  @Test(
    "The column comes and goes softly, the paper slides beside it, and both can be turned round halfway",
    arguments: Movement.allCases)
  func yoursMovesSoftly(_ movement: Movement) async throws {
    try await withForm(Hand.usualSize, movement) { hand in
      let model = hand.model
      let stage = try #require(hand.desk.scrollView.superview as? DocumentStage)
      let paper = try #require(hand.desk.scrollView.layer)
      @MainActor func slides() -> Int { paper.animationKeys()?.count ?? 0 }
      hand.settle(0.5)
      let (size, still) = (hand.desk.currentLayout.zoom, slides())
      model.switchYours()
      #expect(hand.wait { stage.left == PagesSize.usual.strip }, "everything has its place at once")
      #expect((slides() > still) == (movement == .moves) || hand.desk.currentLayout.zoom != size)
      #expect(hand.frame(of: "Hide Yours") != nil, "it is still seen going")
      model.switchYours()
      #expect(hand.wait { slides() == still } && hand.frame(of: "Hide Yours") != nil)
      model.switchYours()
      #expect(hand.wait { slides() == still && hand.frame(of: "Hide Yours") == nil })
      model.switchYours()
      #expect(hand.wait { stage.left > PagesSize.usual.strip } && hand.press("Hide Yours"))
      #expect(hand.wait { !model.yoursIsOpen })
    }
  }

  @Test("In a small window it takes the place of the pages, and the paper fits and gets its size back")
  func yoursInASmallWindow() async throws {
    try await withForm(CGSize(width: 900, height: 700), isOpen: false) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let stage = try #require(desk.scrollView.superview as? DocumentStage)
      #expect(!model.yoursIsOpen && stage.left == PagesSize.usual.strip)
      let before = desk.currentLayout.zoom
      model.switchYours()
      #expect(hand.wait { stage.left == SavedColumn.width })
      let sheet = desk.currentLayout.sheets[0].frame
      #expect(desk.currentLayout.zoom < before && sheet.maxX + Measure.margin <= desk.scrollView.frame.width + 1)
      model.switchYours()
      #expect(hand.wait { stage.left == PagesSize.usual.strip && abs(desk.currentLayout.zoom - before) < 0.001 })
    }
  }

  @Test("It opens at its top, wherever it was scrolled to or whatever blank was in hand while it was closed")
  func opensAtItsTop() async throws {
    try await withForm(CGSize(width: 1100, height: 600), isOpen: false) { hand in
      let model = hand.model
      let today = "Today, " + TodaysDate.spoken()
      model.switchYours()
      #expect(hand.wait { hand.frame(of: today) != nil })
      hand.settle(0.4)
      let top = try #require(hand.frame(of: today)).minY
      hand.scroll(400, at: CGPoint(x: PagesSize.usual.strip + 100, y: 400))
      hand.settle(0.4)
      #expect(hand.frame(of: today).map { $0.minY < top - 20 } ?? true, "there is something to scroll")
      model.switchYours()
      hand.settle(0.4)
      let email = try #require(model.allBlanks.last { $0.blank.detail != nil }).place
      model.goToBlank(email, isInView: true)
      hand.settle(0.3)
      model.endTyping()
      model.switchYours()
      hand.settle(0.5)
      #expect(hand.frame(of: today)?.minY == top)
    }
  }

  @Test("Before anything is kept it says what it is for, and both ways to begin are there")
  func nothingKeptYet() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      let files = try SampleFiles()
      defer {
        hand.close()
        files.delete()
      }
      #expect(hand.open(files.statement))
      let model = hand.model
      model.switchYours()
      #expect(hand.wait { hand.frame(of: "Add your signature") != nil && hand.frame(of: "Add your details") != nil })
      #expect(hand.frame(of: "Stamps, PAID") == nil)
      #expect(hand.press("Add your signature") && model.sheet == .signature(nil))
    }
  }

  @Test("What is dragged goes where it is let go of, and words from another app are never taken for it")
  func dragging() async throws {
    try await withForm { hand in
      let (model, page) = (hand.model, hand.model.packet.pages[0].id)
      let city = try #require(model.savedThings.first { $0.name == "City" })
      let blank = try #require(model.allBlanks.first { $0.blank.name == "City" })
      let place = hand.onPage(0, blank.blank.area.midX, 792 - blank.blank.area.midY)
      // Let go of outside of the window, which nothing here hears of.
      model.dragged = city.id
      #expect(!hand.hold(words: "Something else", isFromHere: false, over: place, drops: true))
      #expect(!hand.hold(words: city.value, isFromHere: true, over: CGPoint(x: 600, y: 64), drops: true))
      #expect(model.page(page)?.marks.isEmpty == true && model.pointedNote == nil)
      #expect(hand.hold(words: city.value, isFromHere: true, over: place))
      #expect(model.pointedNote == .blank(blank.place), "the blank it would go into is lit")
      #expect(hand.hold(words: city.value, isFromHere: true, over: place, drops: true))
      #expect(model.answer(in: blank.place)?.answer?.value == "Port Ellery" && model.dragged == nil)
    }
  }

  @Test("What is carried lights the blanks it could go into, and Escape gives back what was in hand")
  func carrying() async throws {
    try await withForm { hand in
      let (model, page) = (hand.model, hand.model.packet.pages[0].id)
      let city = try #require(model.savedThings.first { $0.name == "City" }).id
      let lit = hand.desk.litBlanks(on: page).count
      #expect(model.tool == .fill && lit > 5)
      model.takeSaved(city)
      #expect(model.tool == nil && hand.desk.litBlanks(on: page).count == lit)
      model.takeSaved("stamp PAID")
      #expect(hand.desk.litBlanks(on: page).isEmpty, "a stamp goes anywhere")
      hand.press(.escape)
      #expect(model.carried == nil && model.tool == .fill && hand.desk.litBlanks(on: page).count == lit)
      model.takeSaved(city)
      model.takeSaved(city)
      #expect(model.carried == nil && model.tool == .fill)
    }
  }

  @Test("The first signature comes where it was asked for, and the size in the toolbar is the one that is written with")
  func placesStay() async throws {
    try await withForm { hand in
      let model = hand.model
      #expect(hand.wait { hand.frame(of: "Add your signature") != nil })
      let today = try #require(hand.frame(of: "Today, " + TodaysDate.spoken())).midY
      #expect(today < hand.frame(of: "Add your signature")?.midY ?? 0)
      model.person.add(Writing.signature.strokes)
      hand.settle(0.3)
      #expect(hand.frame(of: "Today, " + TodaysDate.spoken())?.midY == today)

      hand.press(.tab)
      let size = model.options.text.size
      hand.type("Nora")
      #expect(model.typing != nil && model.options.text.size == size)
    }
  }

  @Test("A saved thing that has no room in the blank stays where it is, and so does the person")
  func refusedThing() async throws {
    try await withForm { hand in
      let model = hand.model
      let long = String(repeating: "Port Ellery by the Sea ", count: 9)
      model.person.save(long, as: .city)
      let thing = try #require(model.savedThings.first { $0.value == long })
      let place = try #require(model.allBlanks.first { $0.blank.name == "City" }).place
      model.goToBlank(place)
      model.takeSaved(thing.id)
      #expect(model.activeBlank == place && model.answer(in: place) == nil)
      #expect(model.message?.title == "There is no more room here.")
      hand.press(.escape)
      model.takeSaved(thing.id)
      model.goToBlank(place)
      hand.press(.enter)
      #expect(model.activeBlank == place && model.answer(in: place) == nil && model.carried == nil)
    }
  }

  @Test("Many notes are chosen at once and go together, and come back together")
  func choosingNotes() async throws {
    try await withForm { hand in
      let (model, margin) = (hand.model, hand.desk.margin)
      let places = model.noteFacts.compactMap { if case .blank(let place) = $0.target { place } else { nil } }
      let count = model.waitingCount
      model.chooseNote(places[0], isRange: false)
      #expect(margin.head.title == "One blank chosen" && margin.chosen.count == 1)
      model.chooseNote(places[2], isRange: true)
      #expect(
        margin.chosen.count == 3 && margin.head.offers.map(\.title) == ["Mark as not needed", "Choose all", "Cancel"])
      #expect(margin.head.title == "Three blanks chosen" && margin.head.detail == "They won’t be counted any more.")
      // One of them is let go of again.
      model.chooseNote(places[1], isRange: false)
      #expect(model.chosenBlanks == [places[0], places[2]])
      hand.press(.escape)
      #expect(margin.chosen.isEmpty && model.waitingCount == count)

      model.chooseNote(places[1], isRange: false)
      model.chooseNote(places[0], isRange: true)
      #expect(hand.press("Mark as not needed"))
      #expect(model.waitingCount == count - 2 && margin.chosen.isEmpty)
      #expect(model.message == nil, "one sees that their notes are gone")
      hand.command("z")
      #expect(model.waitingCount == count)

      // It was as if nothing had been done, and it can be done again.
      let words = { (hand.model.packet.undoName, hand.model.packet.redoName) }
      #expect(words() == (nil, "Not Needed"))
      hand.command("Z", .shift)
      #expect(model.waitingCount == count - 2 && words() == ("Not Needed", nil))
      hand.command("z")
      #expect(model.waitingCount == count && words() == (nil, "Not Needed"))

      model.chooseNote(places[0], isRange: false)
      #expect(hand.press("Choose all"))
      #expect(model.chosenBlanks.count == places.count)
      model.desk?.takeKeyboard()
      hand.press(.delete)
      #expect(model.waitingCount == 0 && model.chosenNotes.isEmpty)
    }
  }
}
