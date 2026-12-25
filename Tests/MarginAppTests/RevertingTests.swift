import AppKit
import DeskKit
import Foundation
import MarginCore
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginUI
@testable import PrivateStore

// Revert to Original: the document goes back to the file that was opened, or to what was joined, and nothing is lost.

extension WindowTests {
  @MainActor private func revertLine(_ sitting: Sitting) -> StandingLine? {
    sitting.hand.controller.standingLines().first { line in
      switch line {
      case .command(let title, _), .note(let title): title == "Revert to Original…"
      default: false
      }
    }
  }

  @MainActor private func isEnabled(_ title: String, _ hand: Hand) -> Bool {
    hand.menuItems.first { $0.title == title }.map(hand.isEnabled) ?? false
  }

  @MainActor private func pageCount(_ file: URL) -> Int { PDFDocument(url: file)?.pageCount ?? 0 }

  @Test("Revert asks first and goes back to the file, Undo brings back all of it, and so does earlier work later")
  func revertsAForm() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.form
      let bytes = try Data(contentsOf: file)
      let first = shelf.sit()
      first.hand.open(file)
      let model = first.model
      #expect(first.hand.wait(20) { !model.allBlanks.isEmpty })
      if case .note? = self.revertLine(first) {} else { Issue.record("dimmed while there is nothing to revert") }
      #expect(!model.canRevert && !self.isEnabled("Original", first.hand))

      let places = model.allBlanks.filter { $0.blank.kind == .line }.prefix(3).map(\.place)
      #expect(model.write("Nora Ellis", in: places[0]) && model.write("555-0104", in: places[1]))
      model.ignore(places[2])
      let box = first.drawBox()
      let own = model.packet.pages.map(\.id)
      model.add(.blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "5550104728"), to: own[0])
      model.insert([shelf.files.invoice], at: own.count)
      let added = self.pageCount(shelf.files.invoice)
      #expect(first.hand.wait { model.packet.pages.count == own.count + added })
      #expect(first.waitUntilKept())
      let (before, blanks, details) = (model.packet.savedWork, model.blankChanges, first.app.person.every)
      let folder = Settled.finished.place

      guard case .command? = self.revertLine(first) else {
        Issue.record("in the menu under Saved")
        return
      }
      #expect(self.isEnabled("Original", first.hand) && first.hand.choose("Original") && model.sheet == .revert)
      let pages = added == 1 ? "the page" : "\(Words.spelled(added)) pages"
      #expect(model.revertWords.title == "Back to the original?")
      #expect(
        model.revertWords.detail
          == "Your two answers, the mark, the black area and \(pages) from “Invoice” go. "
          + "The blanks are as they were found. You can undo this.")
      #expect(first.hand.press("Cancel") && model.sheet == nil && model.packet.savedWork == before)

      #expect(first.hand.choose("Original") && first.hand.press("Revert"))
      #expect(first.hand.wait { model.packet.isLike(model.original) })
      #expect(model.blankChanges == WorkState.Blanks() && model.heldDetailCount == 0 && !model.canRevert)
      #expect(model.packet.undoName == "Revert to Original" && model.packet.pages.count == own.count)
      #expect(first.hand.wait { model.earlier.count == 1 }, "the work before it is kept apart")
      if case .note? = self.revertLine(first) {} else { Issue.record("dimmed again") }
      let copy = try Export.data(for: model.packet.pages)
      let text = PDFDocument(data: copy)?.string ?? ""
      #expect(!text.contains("Nora Ellis") && !text.contains("555-0104") && !text.contains("Invoice"))
      #expect(PDFDocument(data: copy)?.pageCount == self.pageCount(file))
      // Nothing outside the document changes.
      #expect(try Data(contentsOf: file) == bytes && first.app.person.every == details)
      #expect(Settled.finished.place == folder)

      first.hand.command("z")
      #expect(model.packet.savedWork == before && model.blankChanges == blanks)
      #expect(model.heldDetailCount == 1 && first.hand.boxes().contains(box))
      #expect(first.hand.wait { model.earlier.isEmpty }, "all of it is here again")
      first.hand.command("z", [.shift])
      #expect(model.packet.isLike(model.original) && model.blankChanges == WorkState.Blanks())
      #expect(first.hand.wait { model.earlier.count == 1 })
      #expect(first.waitUntilKept() && first.quit())

      // After the window was closed, the work before it is earlier work.
      Settled.asksAboutWork = false
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.packet.isLike(second.model.original) && second.model.heldDetailCount == 0)
      #expect(second.hand.wait { second.model.earlier.count == 1 })
      second.model.goBack(to: try #require(second.model.earlier.first))
      #expect(second.hand.wait { second.hand.boxes().contains(box) })
      #expect(second.model.packet.pagesInOrder.count == own.count + added)
      #expect(second.model.heldDetailCount == 1 && second.model.blankChanges == blanks)
      #expect(second.model.packet.pages.count == own.count + added && second.model.canRevert)
      #expect(second.quit())
      Settled.asksAboutWork = true
    }
  }

  @Test("A document joined from several files goes back to what was joined, also in a later sitting")
  func revertsWhatWasJoined() async throws {
    try await Shelf.work { shelf in
      let (form, invoice, statement) = (shelf.files.form, shelf.files.invoice, shelf.files.statement)
      let joined = self.pageCount(form) + self.pageCount(invoice)
      let first = shelf.sit()
      first.windows.join([form, invoice], in: first.hand.controller)
      #expect(first.hand.wait(20) { first.hand.controller.model?.packet.pages.count == joined })
      let model = first.model
      #expect(first.hand.wait { model.beginning != nil } && !model.canRevert, "what was joined is the original")
      model.insert([statement], at: 0)
      #expect(first.hand.wait { model.packet.pages.count == joined + self.pageCount(statement) })
      model.turnPages([model.packet.pages[1].id])
      let words = try #require(model.revertWords.detail)
      #expect(words.hasPrefix("It goes back to how it was right after the files were joined. "))
      #expect(words.contains("from “Statement” go") && !words.contains("Invoice"))
      #expect(words.contains("Every page is as it was, in its order."))
      #expect(first.waitUntilKept() && first.quit())

      Settled.asksAboutWork = false
      let second = shelf.sit()
      second.hand.open(form)
      let again = second.model
      #expect(again.beginning?.pages.count == joined && again.canRevert)
      again.askToRevert()
      #expect(second.hand.press("Revert") && second.hand.wait { again.packet.isLike(again.original) })
      #expect(again.packet.pages.count == joined && again.packet.pages.allSatisfy { $0.turn == .none })
      let text = PDFDocument(data: try Export.data(for: again.packet.pages))?.string ?? ""
      let original = PDFDocument(data: try Export.data(for: again.original.pages))?.string
      #expect(!text.isEmpty && text == original)
      #expect(second.quit())
      Settled.asksAboutWork = true
    }
  }

  @Test("If the work before it can't be kept apart, nothing is reverted and the sheet says why")
  func keepsEverythingIfItCantKeepIt() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let model = first.model
      let box = first.drawBox()
      #expect(first.waitUntilKept())
      shelf.writes.fail(with: .diskFull)
      model.askToRevert()
      #expect(first.hand.press("Revert"))
      #expect(first.hand.wait { model.isSaid("revert") })
      #expect(first.hand.boxes() == [box] && model.canRevert && model.packet.undoName != "Revert to Original")
      shelf.writes.fail(with: nil)
    }
  }
}
