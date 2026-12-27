import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing
import os

@testable import MarginApp

/// Blacking out by hand: what is taken, what is said about it, and what is offered.
extension WindowTests {
  private func texts(_ desk: Desk, _ page: Int = 0) -> [String?] {
    desk.marks(page).compactMap(\.blackout).map(\.text)
  }

  private func cover(_ desk: Desk, _ x: ClosedRange<CGFloat>, _ y: CGFloat, page: Int = 0) {
    desk.hand.drag(
      from: desk.hand.onPage(page, x.lowerBound, y), to: desk.hand.onPage(page, x.upperBound, y))
  }

  @Test("A click covers the word under the pointer, and shows it as soon as the button is down")
  func coveringAWord() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      let place = desk.hand.onPage(0, 190, 526)
      desk.hand.mouse(.leftMouseDown, place)
      let preview = try #require((desk.desk.gesture as? CoverGesture)?.covers)
      // A hand that slips a little changes nothing.
      desk.hand.mouse(.leftMouseDragged, place + CGPoint(x: 2, y: 1))
      desk.hand.mouse(.leftMouseUp, place + CGPoint(x: 2, y: 1))
      desk.hand.settle()
      #expect(texts(desk) == ["Nora"] && preview.map(\.area) == desk.marks().map(\.frame))
      desk.hand.click(desk.hand.onPage(0, 300, 250))
      #expect(desk.marks().count == 1, "there is no word")
      desk.set { $0.blackOut = .area }
      desk.hand.click(desk.hand.onPage(0, 205, 526))
      desk.hand.drag(from: desk.hand.onPage(0, 300, 250), to: desk.hand.onPage(0, 303, 252))
      #expect(desk.marks().count == 1, "an area has to be drawn")
      // A thin bar over small print is meant.
      desk.hand.drag(from: desk.hand.onPage(0, 300, 250), to: desk.hand.onPage(0, 360, 253))
      #expect(desk.marks().count == 2)
    }
  }

  @Test("From the white space beside a line it takes the whole words of that line")
  func besideALine() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      let from = desk.hand.onPage(0, 58, 677)
      desk.hand.mouse(.leftMouseDown, from)
      for x in stride(from: 60.0, through: 200, by: 10) {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, x, x > 120 ? 681 : 677))
      }
      let preview = try #require(((desk.desk.gesture as? PressGesture)?.drag as? CoverGesture)?.covers)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 200, 681))
      #expect(texts(desk) == ["Passport 5550104728"])
      #expect(zip(preview, desk.marks()).allSatisfy { $0.area.isNear($1.frame, within: 0.001) })
    }
  }

  @Test("Covering what is covered changes nothing, and a larger area takes the place of smaller ones")
  func coveringTwice() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 182...212, 526)
      let first = desk.marks()
      cover(desk, 182...212, 526)
      #expect(desk.marks() == first && desk.model.heldDetailCount == 1)
      cover(desk, 100...280, 526)
      #expect(desk.marks().count == 1 && texts(desk)[0]?.contains("Nora Ellis,") == true)
      desk.model.putBack(desk.marks()[0].id)
      #expect(desk.marks().isEmpty, "nothing stays black under it")
      desk.hand.command("z")
      desk.hand.command("z")
      #expect(desk.marks() == first)
    }
  }

  @Test("A black area says what is under it now, after it was moved, resized or duplicated")
  func claims() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 75...200, 675)
      desk.hand.press(.escape)
      #expect(texts(desk) == ["Passport 5550104728"])
      desk.hand.click(desk.hand.onPage(0, 100, 675))
      let before = desk.marks()[0].frame
      // Its left edge goes over the first word.
      let left = try desk.dot(.left)
      desk.hand.drag(
        from: left, to: left + desk.hand.onPage(0, 66, 0) - desk.hand.onPage(0, 0, 0))
      #expect(texts(desk) == ["5550104728"])
      #expect(desk.desk.margin.notes.contains { $0.detail == "5550104728" })
      desk.hand.command("z")
      for _ in 0..<3 { desk.hand.press(.down, flags: .shift) }
      #expect(texts(desk) == [""], "\(texts(desk))")
      desk.hand.command("z")
      #expect(texts(desk) == ["Passport 5550104728"] && desk.marks()[0].frame == before)
      desk.hand.command("d")
      desk.hand.drag(
        from: desk.hand.onPage(0, 140, 688), to: desk.hand.onPage(0, 140, 730))
      #expect(desk.marks().count == 2 && texts(desk).last == "")
    }
  }

  @Test("With Draw in hand the words under a black area are read before it says what they are")
  func claimsOfUnreadWords() async throws {
    try await Desk.work(.agreement) { desk in
      let black = Mark.blackout(CGRect(x: 66, y: 60, width: 140, height: 20), text: "Nothing")
      desk.model.choose(.draw)
      desk.model.add(black, to: desk.pages[2].id)
      desk.model.add(
        .blackout(CGRect(x: 54, y: 100, width: 100, height: 20), text: "x"), to: desk.pages[2].id)
      desk.model.select(desk.marks(2)[1].id)
      // To the first line of the notes.
      desk.model.nudge(CGSize(width: 0, height: 622))
      #expect(desk.hand.wait { self.texts(desk, 2).last == "My notes" }, "\(texts(desk, 2))")
      #expect(desk.model.packet.undoName == "Move Black Area")
    }
  }

  // MARK: The same elsewhere

  @Test("An area drawn snugly round a word covers it, and isn't offered again")
  func snugArea() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      let word = try #require(
        desk.model.texts.words(on: desk.pages[0]).first { $0.text == "5550104728" }
      ).area
      desk.scroll(0, 675, to: 500)
      desk.set { $0.blackOut = .area }
      // As high as the digits, and not as high as the PDF says the word is.
      let foot = word.minY + word.height * 0.22
      desk.hand.drag(
        from: desk.hand.onPage(0, word.minX - 1, 792 - foot),
        to: desk.hand.onPage(0, word.maxX + 1, 792 - foot - word.height * 0.6))
      #expect(texts(desk) == ["5550104728"])
      desk.hand.settle(0.6)
      #expect(desk.model.message == nil)
    }
  }

  @Test("The offer goes when the black is put back or the place covered by hand, and not before")
  func offerGoes() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      @MainActor func offer() {
        cover(desk, 183...212, 526)
        desk.hand.wait { desk.model.message != nil }
        #expect(desk.model.message?.action == "Black out there too")
      }
      offer()
      desk.model.putBack(desk.marks()[0].id)
      #expect(desk.model.message == nil)
      offer()
      // A number that stands nowhere else.
      cover(desk, 75...200, 675)
      desk.hand.settle(0.5)
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 2 too.")
      // Up to where nothing lies over the paper.
      desk.desk.reveal(desk.pages[1].id, CGRect(x: 320, y: 60, width: 40, height: 90), isGentle: false)
      desk.hand.waitUntilSharp()
      desk.readWords()
      cover(desk, 324...360, 643, page: 1)
      #expect(texts(desk, 1) == ["Nora Ellis"])
      #expect(desk.model.message == nil)
    }
  }

  @Test("One offer is for everything that was covered, and comes back when one goes back for it")
  func offersTogether() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      let names: (tenant: ClosedRange<CGFloat>, owner: ClosedRange<CGFloat>) = (183...212, 60...105)
      cover(desk, names.tenant, 526)
      #expect(desk.hand.wait { desk.model.message?.title == "“Nora Ellis” is on page 2 too." })
      cover(desk, names.owner, 526)
      #expect(texts(desk).contains("Edith Whitlock"))
      #expect(
        desk.hand.wait { desk.model.message?.title.hasSuffix(" in 7 more places.") == true })
      #expect(desk.hand.press("Black out all"))
      // Her name stands over both pages as well: *Whitlock & Daughter*.
      #expect(Set(texts(desk, 1)) == ["Nora Ellis", "Edith Whitlock", "E. Whitlock", "Whitlock"])
      #expect(desk.model.message == nil)
      for _ in 0..<2 { desk.hand.command("z") }
      #expect(desk.marks(0).count == 1 && desk.marks(1).isEmpty)
      desk.hand.command("z")

      // Someone who has closed it isn't asked the same again, only about what is new.
      desk.desk.reveal(desk.pages[0].id, nil, isGentle: false)
      desk.hand.settle(0.3)
      cover(desk, names.tenant, 526)
      #expect(desk.hand.wait { desk.model.message != nil })
      #expect(desk.hand.press("Close"))
      #expect(desk.model.message == nil)
      cover(desk, names.owner, 526)
      #expect(
        desk.hand.wait {
          desk.model.message?.title.hasPrefix("“Edith Whitlock” is ") == true
        })
      desk.hand.settle(0.5)
      #expect(desk.hand.press("Close"))
      // But whoever goes back from the last look for it finds all of it.
      desk.hand.command("s", .shift)
      #expect(desk.hand.wait(40) { desk.model.copyToSend != nil })
      #expect(desk.hand.press("Close"))
      #expect(desk.model.message?.title.hasSuffix(" in 7 more places.") == true)
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Black out all"))
      #expect(Set(texts(desk, 1)) == ["Nora Ellis", "Edith Whitlock", "E. Whitlock", "Whitlock"])
    }
  }

  /// Reads words only once it is let.
  private final class SlowReader: PageReading, @unchecked Sendable {
    private let real = PDFKitReader()
    private let isFree = OSAllocatedUnfairLock(initialState: false)
    let canStraighten = false

    func letGo() { isFree.withLock { $0 = true } }

    func words(on page: Page) async throws -> [PageWord] {
      while !isFree.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
      return try await real.words(on: page)
    }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords {
      try await real.search(for: text, in: pages)
    }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { real.name(for: text) }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }
  }

  @Test("Black that was laid on a page before its words were read learns what it covers")
  func coveringBeforeReading() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let reader = SlowReader()
      var engines = Engines.samples()
      engines.pages = reader
      let hand = Hand(engines: engines)
      defer { hand.close() }
      #expect(hand.open(files.agreement))
      hand.type("b")
      hand.drag(from: hand.onPage(0, 182, 515), to: hand.onPage(0, 228, 529))
      #expect(hand.model.packet.pages[0].marks.first?.blackout?.text == nil)
      #expect(hand.model.packet.pages[0].marks.count == 1 && hand.model.message == nil)
      reader.letGo()
      #expect(
        hand.wait {
          hand.model.packet.pages[0].marks.first?.blackout?.text?.hasPrefix("Nora Ellis") == true
        })
      #expect(hand.wait { hand.model.message?.title == "“Nora Ellis” is on page 2 too." })
      #expect(hand.model.packet.undoName == "Black Out")
      hand.command("z")
      #expect(hand.model.packet.pages[0].marks.isEmpty, "it is one step")
    }
  }

  @Test("That a copy can't have something blacked out is said with the first of it, and not at the end")
  func limitsAreSaidAtOnce() async throws {
    try await Desk.work(.statement) { desk in
      let plan = try desk.files.add(Papers.plan(), named: "Plan.pdf")
      let words = "Page 2 is too large for a copy with something blacked out. Leave it out, and the others can go."
      @MainActor func isSaid() -> Bool { desk.model.message?.detail == words }
      // A plan by itself is no problem. All that is said is where it went, because nobody sees it there.
      #expect(desk.hand.hold([plan], over: CGPoint(x: 600, y: 700), drops: true))
      #expect(desk.hand.wait { desk.pages.count == 2 })
      desk.hand.settle(0.3)
      #expect(desk.pages[1].size.width > 2_000 && !desk.desk.sees(desk.pages[1].id))
      let said = try #require(desk.model.message)
      #expect(said.kind == .notice && said.title == "1 page added after page 1.")
      #expect(said.detail == nil && said.action == "Show")
      desk.hand.choose("Fit the Width")
      desk.hand.wait { !desk.desk.isMoving }
      desk.take("b")
      cover(desk, 72...190, 290)
      #expect(isSaid())
      desk.hand.command("z")
      #expect(desk.model.message == nil)
      desk.hand.command("z", .shift)
      #expect(isSaid())
      desk.model.holdBack([desk.pages[1].id])
      #expect(desk.model.message == nil)
      desk.hand.choose("Put Back Last")
      #expect(isSaid())
      // Once it was closed it isn't said again with everything else that is done.
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Close"))
      desk.desk.reveal(desk.pages[0].id, nil, isGentle: false)
      desk.hand.settle(0.2)
      cover(desk, 60...100, 178)
      #expect(desk.model.message == nil && desk.marks().count == 2)
    }
  }

  // MARK: Notes

  @Test("The second press of a double click on a note does nothing to the one that has moved there")
  func doubleClickOnANote() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.scroll(0, 675, to: 500)
      cover(desk, 75...200, 675)
      cover(desk, 238...300, 675)
      #expect(desk.marks().count == 2)
      desk.hand.press(.escape)
      desk.hand.settle(0.8)
      let button = CGPoint(x: 1222, y: desk.hand.onPage(0, 0, 675).y)
      desk.doubleClick(button, pause: 0.3)
      #expect(desk.marks().count == 1)
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(button)
      #expect(desk.marks().isEmpty, "the next press is meant")
    }
    try await Desk.work(.form) { desk in
      desk.hand.settle(0.5)
      let use = try #require(desk.hand.frame(of: "Use Nora Ellis for Your name"))
      desk.doubleClick(CGPoint(x: use.midX, y: use.midY), pause: 0.3)
      #expect(desk.marks().compactMap(\.answer?.value) == ["Nora Ellis"])
    }
  }

  @Test(
    "The second press of a double click on a note writes nothing on the margin where no other note has moved there",
    arguments: Movement.allCases)
  func doubleClickOnTheLastNote(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      desk.take("b")
      desk.scroll(0, 675, to: 500)
      cover(desk, 75...200, 675)
      desk.hand.press(.escape)
      desk.hand.settle(0.8)
      let button = CGPoint(x: 1222, y: desk.hand.onPage(0, 0, 675).y)
      for pause in [0.05, 0.3] {
        desk.doubleClick(button, pause: pause)
        desk.hand.settle(0.3)
        #expect(desk.marks().isEmpty && desk.model.remark == nil, "after \(pause) s")
        desk.hand.settle(NSEvent.doubleClickInterval)
        desk.hand.command("z")
        desk.hand.settle(0.8)
        #expect(desk.marks().count == 1)
      }
      desk.doubleClick(button, pause: 0.3)
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(button)
      #expect(desk.model.remark?.isNew == true, "the next press is meant")
    }
  }

  @Test("Two quick presses on two notes both count, with the keyboard, with VoiceOver and with the mouse")
  func quickPressesOnNotes() async throws {
    try await Desk.work(.form) { desk in
      let answers = { desk.marks().compactMap(\.answer?.value) }
      desk.model.goThrough()
      desk.hand.settle(0.5)
      desk.hand.press(.enter)
      desk.hand.press(.enter)
      #expect(answers() == ["Nora Ellis", "555-0104"])
    }
    try await Desk.work(.form) { desk in
      let answers = { Set(desk.marks().compactMap(\.answer?.value)) }
      desk.hand.settle(0.5)
      #expect(desk.hand.pressUnseen("Use Nora Ellis for Your name"))
      #expect(desk.hand.pressUnseen("Use 555-0104 for Phone"))
      #expect(answers() == ["Nora Ellis", "555-0104"])
      // The others have moved up by then. The lower one goes first, so that the next one stays where it is.
      desk.hand.settle(0.8)
      let names = ["Use PE4 7LN for Postcode", "Use Port Ellery for City"]
      let places = try names.map { try #require(desk.hand.frame(of: $0)) }
      for place in places {
        let middle = CGPoint(x: place.midX, y: place.midY)
        desk.hand.mouse(.leftMouseDown, middle)
        desk.hand.mouse(.leftMouseUp, middle)
        desk.hand.settle(0.05)
      }
      #expect(answers() == ["Nora Ellis", "555-0104", "PE4 7LN", "Port Ellery"])
    }
  }

  // MARK: What was chosen first

  @Test("Words that are selected are covered when Black out is picked up")
  func selectedWordsFirst() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.drag(from: desk.hand.onPage(0, 192, 526), to: desk.hand.onPage(0, 130, 539))
      desk.take("b")
      #expect(desk.model.tool == .blackOut && !desk.model.hasSelectedWords)
      #expect(desk.marks().count == 2 && desk.model.packet.undoName == "Black Out")
      #expect(texts(desk)[0]?.hasPrefix("Nora Ellis,") == true, "whole words")
      #expect(texts(desk)[1]?.hasSuffix("look after") == true)
      desk.hand.command("z")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("After looking at a note one goes on covering, right beside the area it is about")
  func lookingAtANote() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 182...190, 526)
      #expect(texts(desk) == ["Nora"])
      let area = desk.marks()[0].frame
      desk.hand.scroll(200)
      desk.hand.settle(0.6)
      // The keyboard is in the small pages at the left, where Delete takes out a page.
      desk.hand.click(Desk.small(0))
      desk.hand.scroll(200)
      desk.hand.settle(0.6)
      let note = CGPoint(x: 1060, y: desk.hand.onPage(0, 0, 792 - area.midY).y)
      desk.hand.mouse(.mouseMoved, note)
      desk.hand.click(note)
      desk.hand.settle(0.3)
      #expect(desk.model.tool == .blackOut && desk.model.selectedMarks.isEmpty)
      desk.hand.press(.delete)
      #expect(desk.pages.count == 3 && desk.marks().map(\.frame) == [area])
      // The next word begins where a dot of the area would be, and the next line right under it.
      let start = desk.hand.onPage(0, area.maxX + 2, 526)
      desk.hand.drag(from: start, to: desk.hand.onPage(0, 212, 526))
      #expect(texts(desk) == ["Nora", "Ellis,"] && desk.marks()[0].frame == area)
      desk.hand.click(note)
      cover(desk, 184...190, 792 - area.minY + 3)
      #expect(desk.marks().count == 3 && desk.marks()[0].frame == area)
    }
  }

  @Test("While the pointer is on a note a frame shows its place, and a click there takes it")
  func noteShowsItsPlace() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 75...200, 675)
      desk.hand.press(.escape)
      desk.hand.scroll(300)
      desk.hand.settle(0.6)
      let area = try #require(desk.desk.sheet(of: desk.pages[0].id)).onDesk(desk.marks()[0].frame)
      let note = CGPoint(x: 1060, y: desk.hand.onPage(0, 0, 675).y)
      #expect(desk.desk.overlay.framedArea == nil)
      desk.model.point(to: .held(desk.marks()[0].id))
      #expect(desk.desk.overlay.framedArea?.insetBy(dx: 4, dy: 4).isNear(area) == true)
      desk.model.point(to: nil)
      #expect(desk.desk.overlay.framedArea == nil && desk.model.selectedMarks.isEmpty)
      desk.hand.click(note)
      #expect(desk.model.selected?.mark.isBlackout == true)
      desk.hand.press(.delete)
      #expect(desk.marks().isEmpty && desk.pages.count == 3)
    }
  }

  @Test("Until the hand lets go the words can be read under what will be black, and its line lies inside of that")
  func lookOfADrag() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 100, 526))
      desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 200, 526))
      let page = desk.pages[0]
      let sheet = try #require(desk.desk.sheet(of: page.id))
      let drag = desk.desk.gesture as? CoverGesture ?? (desk.desk.gesture as? PressGesture)?.drag as? CoverGesture
      let covers = try #require(drag?.covers)
      let shown = try #require(desk.desk.pageLayers[page.id]?.live.sublayers?.first?.sublayers)
      #expect(!covers.isEmpty && shown.count == covers.count)
      for (layer, cover) in zip(shown, covers) {
        #expect(layer.frame.size == cover.area.size && layer.backgroundColor?.alpha == 0.36)
        #expect(abs(layer.borderWidth * sheet.scale.width - 1.5) < 0.01)
      }
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 200, 526))
      #expect(desk.marks().map(\.frame) == covers.map(\.area))
    }
  }

  @Test("Several marks have one frame round all of them, and with Increase Contrast every line can be seen")
  func frameRoundSeveral() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 182...212, 526)
      cover(desk, 75...200, 675)
      desk.hand.press(.escape)
      let marks = desk.marks()
      try #require(marks.count == 2)
      let (sheet, overlay) = (try #require(desk.desk.sheet(of: desk.pages[0].id)), desk.desk.overlay)
      overlay.isStrong = false
      desk.model.select(marks[0].id)
      #expect(overlay.singleFrames.count == 0 && overlay.singleFrames.line == 1)
      desk.model.pick(marks[1].id)
      desk.desk.handChanged()
      let all = sheet.onDesk(marks[0].frame).union(sheet.onDesk(marks[1].frame))
      #expect(overlay.framedArea?.isNear(all.insetBy(dx: -6, dy: -6)) == true)
      #expect(overlay.singleFrames.count == 2 && overlay.singleFrames.line == 1.5)
      overlay.isStrong = true
      desk.desk.handChanged()
      #expect(overlay.singleFrames.line == 2)
    }
  }
}
