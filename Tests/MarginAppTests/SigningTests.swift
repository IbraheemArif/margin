import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  private func secondPage(_ desk: Desk) -> BlankPlace {
    desk.desk.reveal(desk.pages[1].id, nil, isGentle: false)
    desk.hand.waitUntilSharp()
    return BlankPlace(page: desk.pages[1].id, blank: "tenant")
  }

  @Test("A signature is selected, one drag moves it, and a click beside it only lets go")
  func adjustingASignature() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.take("s")
      #expect(desk.model.message == nil && desk.model.litTool == .sign, "the toolbar says where")
      desk.hand.click(desk.hand.onPage(0, 200, 250))
      let mark = try #require(desk.marks().first)
      #expect(mark.isSignature && desk.model.selectedMark == mark.id)
      #expect(desk.model.tool == nil && desk.model.message == nil)
      let middle = desk.hand.onPage(0, mark.frame.midX, 792 - mark.frame.midY)
      desk.hand.drag(
        from: middle, to: middle + desk.hand.onPage(0, 40, 30) - desk.hand.onPage(0, 0, 0))
      #expect(desk.mark(mark.id)?.frame.isNear(mark.frame.offsetBy(dx: 40, dy: -30)) == true)
      desk.hand.click(desk.hand.onPage(0, 420, 250))
      #expect(desk.model.selectedMarks.isEmpty && desk.marks().count == 1)
      // Another one is picked up with Sign in hand too, and so is nothing that was filled in.
      desk.take("s")
      desk.hand.drag(
        from: middle + desk.hand.onPage(0, 40, 30) - desk.hand.onPage(0, 0, 0), to: middle)
      #expect(desk.marks().count == 1 && desk.model.tool == .sign)
      #expect(desk.mark(mark.id)?.frame.isNear(mark.frame) == true)
    }
  }

  @Test("The line that the margin leads to is signed by a click, without any tool")
  func signingFromTheMargin() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.hand.settle(0.6)
      let note = try #require(desk.desk.margin.notes.first)
      desk.model.go(to: try #require(desk.desk.margin.targets[note.id]))
      desk.hand.wait { !desk.desk.isMoving }
      let line = desk.hand.onPage(1, 520, 620)
      #expect(desk.pointer(at: line) == .pointingHand && desk.model.tool == nil)
      desk.hand.click(line)
      #expect(desk.marks(1).map(\.isSignature) == [true] && desk.model.waitingCount == 0)
      // It is signed on its left. A click further along picks it and signs nothing.
      desk.hand.press(.escape)
      desk.hand.click(line)
      #expect(desk.marks(1).count == 1 && desk.model.selectedMark == desk.marks(1)[0].id)
    }
  }

  @Test("A line is signed once, by a double click as well as with the keyboard")
  func signingOnce() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let line = secondPage(desk)
      desk.take("s")
      desk.hand.click(desk.hand.onPage(1, 540, 615), clicks: 2)
      #expect(desk.marks(1).count == 1)
      desk.hand.press(.escape)
      // It doesn't wait any more, so only Shift-Tab goes back to it.
      desk.hand.press(.backTab)
      #expect(desk.model.activeBlank == line)
      desk.hand.key(" ", code: 49)
      #expect(desk.marks(1).count == 1 && desk.model.selectedMark == desk.marks(1)[0].id)
    }
  }

  @Test("Of two lines that stand close together each is signed by itself")
  func twoLinesCloseTogether() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let lower = secondPage(desk)
      // A line for someone else, not much more than a name above the first one.
      var line = try #require(desk.model.blank(at: lower))
      let first = line.area
      line = FormBlank(
        id: "owner", kind: .signature, area: first.offsetBy(dx: 0, dy: 42), name: "Another")
      desk.model.blanks[lower.page] = [line] + (desk.model.blanks[lower.page] ?? [])
      let upper = BlankPlace(page: lower.page, blank: "owner")
      #expect(desk.model.waitingCount == 2)

      // High above the lower line, where the upper one is near as well.
      desk.take("s")
      desk.hand.click(desk.hand.onPage(1, 430, 792 - first.maxY + 5))
      #expect(desk.model.signature(on: lower)?.id == desk.marks(1).first?.id)
      #expect(desk.model.signature(on: upper) == nil && desk.model.waitingCount == 1)
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(1, 520, 792 - line.area.midY))
      #expect(desk.marks(1).count == 2 && desk.model.waitingCount == 0)
      #expect(desk.model.signature(on: upper)?.id == desk.marks(1).last?.id)
      for (place, area) in [(lower, first), (upper, line.area)] {
        desk.hand.press(.escape)
        desk.hand.click(desk.hand.onPage(1, 530, 792 - area.midY))
        #expect(desk.marks(1).count == 2)
        #expect(desk.model.selectedMark == desk.model.signature(on: place)?.id)
      }
    }
  }

  @Test("Near the edge of the paper a signature is put on it whole")
  func signingAtTheEdge() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      for (x, y) in [(560.0, 300.0), (300, 788)] {
        desk.desk.scroll(to: CGPoint(x: 0, y: y > 400 ? 400 : 0))
        desk.take("s")
        desk.hand.click(desk.hand.onPage(0, x, y))
        let mark = try #require(desk.marks().last)
        #expect(
          CGRect(x: 0, y: 0, width: 612, height: 792).insetBy(dx: -0.01, dy: -0.01)
            .contains(mark.frame))
        // Beside the text it is as large as it can be there, and never smaller than one can read.
        #expect(mark.frame.height > 17.99 && (y < 400 || mark.frame.width > 100))
        desk.hand.press(.escape)
      }
    }
  }

  @Test("The strip shows what will be signed with, and leads to another signature")
  func anotherSignature() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.take("s")
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Another…"))
      #expect(desk.model.sheet == .signature(nil))
      desk.hand.settle(0.4)
      // A short name, unlike the first.
      let size = desk.hand.window.frame.size
      let pad = CGPoint(x: size.width / 2 - 150, y: size.height / 2 - 60)
      let line = (0...20).map { pad + CGPoint(x: CGFloat($0) * 10, y: CGFloat($0 % 4) * 8) }
      desk.hand.drag(line, pace: 0.014)
      #expect(desk.hand.press("Keep this one"))
      #expect(desk.model.sheet == nil && desk.model.tool == .sign)
      #expect(desk.model.message == nil && desk.model.litTool == .sign, "the toolbar says where")
      let strokes = try #require(desk.model.nextSignature)
      #expect(strokes.count == 1 && desk.model.signatureCount == 2)
      desk.hand.click(desk.hand.onPage(0, 200, 250))
      guard case .signature(let placed) = desk.marks().first?.kind else {
        return #expect(Bool(false), "nothing was signed")
      }
      #expect(placed.signature.strokes.count == 1)
      // The first one can be chosen again, from the menu as well.
      #expect(desk.hand.choose("Choose a Signature…"))
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Signature 2"))
      #expect(desk.model.tool == .sign && (desk.model.nextSignature?.count ?? 0) > 3)
    }
  }

  @Test("Closing the box that Sign opened puts Sign down, so it doesn't come back at each click")
  func cancellingTheFirst() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("3")
      #expect(desk.model.sheet == .signature(nil))
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Cancel"))
      #expect(desk.model.sheet == nil && desk.model.tool == nil)
      desk.hand.click(desk.hand.onPage(0, 300, 250))
      #expect(desk.model.sheet == nil)
    }
  }

  @Test("A double click on Sign opens the box and leaves it open")
  func doubleClickOnSign() async throws {
    // With a line to sign the margin has a button of that name as well.
    try await Desk.work(.statement) { desk in
      desk.hand.settle(0.4)
      let sign = try #require(desk.hand.frame(of: "Sign"))
      let place = CGPoint(x: sign.midX, y: sign.midY)
      desk.doubleClick(place)
      #expect(desk.model.sheet == .signature(nil) && desk.model.tool == .sign)
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(place)
      #expect(desk.model.sheet == nil, "beside an empty box a click closes it")
    }
  }

  @Test("With Sign in hand an answer is left alone")
  func signingOverAnAnswer() async throws {
    try await Desk.work(.form, hasSignature: true) { desk in
      desk.model.goToBlank(BlankPlace(page: desk.pages[0].id, blank: "name"))
      desk.hand.type("Nora Ellis")
      desk.hand.press(.escape)
      let before = desk.marks()
      desk.take("s")
      desk.hand.click(desk.hand.onPage(0, 70, 117))
      #expect(desk.marks() == before && desk.model.selectedMarks.isEmpty)
    }
  }

  @Test("A kept signature is deleted only after a question, and a press on it uses it")
  func deletingAKeptOne() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.take("s")
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Another…"))
      desk.hand.settle(0.5)
      #expect(desk.hand.perform("Delete", on: "Signature 1"))
      desk.hand.settle(0.4)
      #expect(desk.model.signatureCount == 1 && desk.model.sheet == .signature(nil))
      desk.hand.press(.enter)
      #expect(desk.model.signatureCount == 1, "Return never answers with a loss")
      desk.hand.press(.escape)
      desk.hand.settle(0.5)
      #expect(desk.model.signatureCount == 1 && desk.model.sheet == .signature(nil))
      #expect(desk.hand.perform("Delete", on: "Signature 1"))
      desk.hand.settle(0.4)
      #expect(desk.hand.press("Delete"))
      desk.hand.settle(0.4)
      #expect(desk.model.signatureCount == 0 && desk.model.sheet == .signature(nil))
      #expect(desk.hand.frame(of: "Turn") == nil, "what lies under a sheet is for nobody")
    }
  }
}
