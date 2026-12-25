import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// The rows of the margin under its head, at several heights of the window.
extension WindowTests {
  /// Where the note about something is, from the top of what lies on the margin, and where the first note may lie.
  func noteUnderTheHead(_ id: MarginNote.ID, _ hand: Hand) throws -> (top: CGFloat, head: CGFloat, height: CGFloat) {
    let (desk, margin) = (hand.desk, hand.desk.margin)
    let note = try #require(margin.notes.first { $0.id == id })
    let height = MarginColumn.height(
      of: note, isActive: margin.active == id, width: desk.place.marginWidth, textScale: margin.textScale)
    let scroll = desk.place.scroll + desk.place.paperTop
    return (
      note.anchor - height / 2 - scroll,
      MarginColumn.highest(under: margin.head, width: desk.place.marginWidth, textScale: margin.textScale), height
    )
  }

  @Test("The words of the head have their whole row, and a note that is written under them has room for all of it")
  func rowOfTheHead() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "card-\(UUID().uuidString).pdf")
      try PracticePage.pdf(Words.current.practice).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file) && hand.wait(20) { hand.desk.margin.notes.count > 5 })
      hand.window.setContentSize(CGSize(width: 1_280, height: 700))
      hand.settle(0.4)
      let model = hand.model
      let offers = model.head.others
      #expect(offers.map(\.id) == [.sign])
      let word = try #require(hand.frame(of: offers[0].title))
      // Beside the word, and a hair under it.
      for click in [CGPoint(x: word.minX + 150, y: word.minY + 14), CGPoint(x: word.minX + 10, y: word.minY + 31)] {
        hand.click(click)
        #expect(hand.wait(3) { model.sheet != nil }, "\(click) in \(word)")
        #expect(model.remark == nil)
        model.closeSheet()
        model.choose(nil)
        hand.settle(NSEvent.doubleClickInterval + 0.1)
      }
      // Under it the margin begins, and a note there isn't cut by the head.
      hand.scroll(60, at: CGPoint(x: 500, y: 500))
      hand.settle(0.4)
      hand.click(CGPoint(x: word.minX + 150, y: word.minY + 40))
      #expect(model.remark?.isNew == true)
      hand.settle(0.3)
      let id = try #require(hand.desk.margin.notes.first { if case .writing = $0.kind { true } else { false } }?.id)
      let note = try self.noteUnderTheHead(id, hand)
      #expect(note.top >= note.head - 1, "\(note)")
    }
  }

  @Test("The note about a crooked page further down goes there when it is pressed")
  func crookedPageFurtherDown() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      // The app measures itself how far a page leans once its words are read, and this page doesn't.
      try #require(hand.wait(30) { model.texts.isRead(desk.pages[1]) })
      model.crooked[desk.pages[1].id] = desk.pages[1].look
      hand.settle(0.6)
      let foot = Words.current.pages.isCrookedInShort + ", " + Words.current.margin.further("page 2")
      #expect(hand.wait { hand.frame(of: foot) != nil } && model.currentPage == desk.pages[0].id)
      #expect(hand.press(foot))
      #expect(hand.wait { model.currentPage == desk.pages[1].id })
      hand.settle(1)
      let note = try self.noteUnderTheHead(NoteTarget.crooked(desk.pages[1].id).id, hand)
      #expect(note.top >= note.head - 1 && note.top + note.height < hand.desk.viewport.height - 100, "\(note)")
      #expect(hand.frame(of: Words.current.pages.straighten) != nil)
    }
  }
}
