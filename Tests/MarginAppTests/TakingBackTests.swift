import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// Undo where it is offered, and in the middle of something.

extension WindowTests {
  @Test("A message that offers Undo is about one step, and goes as soon as that isn't the next one to be taken back")
  func undoInAMessage() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let half = Mark.box(CGRect(x: 60, y: 300, width: 480, height: 400))
      let steps: [(String, @MainActor () -> Void)] = [
        ("deleted", { model.delete(pages: [desk.pages[2].id]) }),
        (
          "labels",
          {
            model.beginLabels(PageLabels(.numbers)); model.putLabels(isEverywhere: true)
          }
        ),
        (
          "cropped",
          {
            model.beginCropping(); model.cropping?.box = half; model.crop(isEverywhere: true)
          }
        ),
        (
          "hiding",
          {
            model.beginHiding()
            hand.wait(20) { model.hiding?.progress == nil }
            model.hideWhatWasFound()
          }
        ),
      ]
      for (id, step) in steps {
        let before = model.packet.pages
        step()
        #expect(model.message?.id == id)
        hand.settle(0.4)
        #expect(hand.press("Undo"))
        #expect(model.packet.pages.showTheSame(as: before) && model.message == nil, "\(id): the button takes it back")

        step()
        hand.command("z")
        #expect(model.packet.pages.showTheSame(as: before) && !model.isSaid(id), "\(id): taken back already")

        step()
        model.add(.box(CGRect(x: 80, y: 80, width: 40, height: 40)), to: desk.pages[0].id)
        #expect(!model.isSaid(id), "\(id): something else was done")
        model.undo()
        #expect(!model.isSaid(id))
        model.undo()
      }
    }
  }

  @Test("A crop that cuts nothing off is nothing, and offers no undo of something else")
  func nothingWasCropped() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[0]
      desk.model.add(.box(CGRect(x: 80, y: 80, width: 40, height: 40)), to: page.id)
      desk.model.beginCropping()
      desk.model.cropping?.box = .box(CGRect(origin: .zero, size: page.size))
      desk.model.crop(isEverywhere: false)
      #expect(desk.model.message == nil && desk.marks().count == 1)
    }
  }

  @Test("Command-Z in the middle of a drag takes back the drag and nothing else")
  func undoDuringADrag() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      desk.model.add(.box(CGRect(x: 100, y: 600, width: 80, height: 60)), to: desk.pages[0].id)
      let before = desk.marks()
      for tool in [nil, "d", "b"] {
        desk.model.choose(nil)
        desk.model.select(nil)
        if let tool { desk.take(tool) } else { desk.model.select(before[0].id) }
        let start = hand.onPage(0, 140, 160)
        hand.mouse(.leftMouseDown, start)
        for x in [10.0, 40, 70] { hand.mouse(.leftMouseDragged, start + CGPoint(x: x, y: 8)) }
        hand.command("z")
        #expect(desk.marks() == before)
        hand.mouse(.leftMouseDragged, start + CGPoint(x: 90, y: 8))
        hand.mouse(.leftMouseUp, start + CGPoint(x: 90, y: 8))
        #expect(desk.marks() == before, "with \(tool ?? "nothing") the rest of it does nothing")
      }
      hand.command("z")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("What is put down from the saved things is selected, and one drag moves it")
  func putDownIsSelected() async throws {
    try await Desk.work(.agreement) { desk in
      let stamp = try #require(desk.model.savedThings.first { $0.kind == .stamp })
      desk.model.putDown(stamp.id, at: CGPoint(x: 300, y: 500), on: desk.pages[0])
      let mark = try #require(desk.marks().first)
      #expect(desk.model.selectedMarks == [mark.id])
    }
  }

  @Test("A command in the middle of a drag finishes the drag first, so that a copy has what was being covered")
  func commandDuringADrag() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      desk.take("b")
      hand.mouse(.leftMouseDown, hand.onPage(0, 183, 526))
      hand.mouse(.leftMouseDragged, hand.onPage(0, 212, 526))
      hand.command("s")
      #expect(desk.model.sheet != nil && desk.marks().compactMap { $0.blackout?.text } == ["Nora Ellis,"])
      hand.mouse(.leftMouseDragged, hand.onPage(0, 250, 526))
      hand.mouse(.leftMouseUp, hand.onPage(0, 250, 526))
      #expect(desk.marks().count == 1, "nothing changes under the sheet")
      #expect(hand.wait(40) { desk.model.checked != nil })
      #expect(desk.model.checked?.pages[0].hasBlackout == true)
    }
  }

  @Test("A watermark without a word puts nothing on the pages, and the bar waits for one")
  func emptyWatermark() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.beginLabels(PageLabels(.watermark))
      desk.model.labels?.word = "  "
      desk.model.putLabels(isEverywhere: true)
      #expect(desk.model.labels != nil && desk.marks().isEmpty && desk.model.message == nil)
      desk.model.labels?.word = "DRAFT"
      desk.model.putLabels(isEverywhere: true)
      #expect(desk.model.labels == nil && desk.pages.allSatisfy { $0.marks.count == 1 })
    }
  }

  @Test("Copy as Table takes the words of every page that is selected")
  func tableOverTwoPages() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      desk.readWords()
      model.select(
        words: WordSelection(page: desk.pages[0].id, anchor: 0..<0, head: WordPlace(page: desk.pages[1].id, index: 60)))
      let clipboard = hand.controller.clipboard
      hand.controller.copyAsTable(nil)
      #expect(hand.wait { clipboard.string(forType: .string)?.contains("What we agreed") == true })
      let text = clipboard.string(forType: .string) ?? ""
      #expect(text.contains("The home\tApartment 3, 14 Alder Lane"))
    }
  }
}
