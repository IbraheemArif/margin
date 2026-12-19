import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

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
      #expect(texts(desk) == [nil], "\(texts(desk))")
      desk.hand.command("z")
      #expect(texts(desk) == ["Passport 5550104728"] && desk.marks()[0].frame == before)
      desk.hand.command("d")
      desk.hand.drag(
        from: desk.hand.onPage(0, 140, 688), to: desk.hand.onPage(0, 140, 730))
      #expect(desk.marks().count == 2 && texts(desk).last == .some(nil))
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

  @Test("The offer goes when the black area is undone, put back, or covered there by hand")
  func offerGoes() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      @MainActor func offer() {
        cover(desk, 183...212, 526)
        desk.hand.wait { desk.model.message != nil }
        #expect(desk.model.message?.action == "Cover it too")
      }
      offer()
      desk.hand.command("z")
      #expect(desk.model.message == nil)
      offer()
      desk.model.putBack(desk.marks()[0].id)
      #expect(desk.model.message == nil)
      offer()
      desk.desk.reveal(desk.pages[1].id, nil, isGentle: false)
      desk.hand.waitUntilSharp()
      desk.readWords()
      cover(desk, 324...360, 643, page: 1)
      #expect(texts(desk, 1) == ["Nora Ellis"])
      #expect(desk.model.message == nil)
    }
  }

  @Test("The offer is about the words covered last, and never covers a page that was turned")
  func offerStaysTrue() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      cover(desk, 183...212, 526)
      desk.hand.wait { desk.model.message != nil }
      desk.model.movePages([desk.pages[1].id], to: 2)
      #expect(desk.model.message?.title == "The same is written on page 3.")
      desk.model.turnPages([desk.pages[2].id])
      #expect(desk.model.message == nil, "it is somewhere else there now")
      desk.hand.command("z")
      // A number that stands nowhere else.
      cover(desk, 183...212, 526)
      desk.hand.command("z")
      desk.hand.command("z")
      cover(desk, 183...212, 526)
      desk.hand.wait { desk.model.message != nil }
      cover(desk, 75...200, 675)
      desk.hand.settle(0.5)
      #expect(desk.model.message == nil)
    }
  }

  // MARK: What was chosen first

  @Test("Words that are selected are covered when Black out is picked up")
  func selectedWordsFirst() async throws {
    try await Desk.work(.agreement) { desk in
      desk.readWords()
      desk.hand.drag(from: desk.hand.onPage(0, 192, 526), to: desk.hand.onPage(0, 130, 539))
      desk.hand.command("5")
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
      desk.hand.click(CGPoint(x: 66, y: 114))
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
}
