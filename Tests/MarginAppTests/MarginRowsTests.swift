import AppKit
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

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

  /// Marks a word right at the top of the second page, writes something beside it, and goes to that page.
  private func remarkAtTheTop(_ desk: Desk) throws -> MarginNote.ID {
    let (hand, model, page) = (desk.hand, desk.model, desk.pages[1])
    var mark = Mark(.highlight(Highlight([CGRect(x: 72, y: page.size.height - 40, width: 90, height: 14)])))
    mark.remark = "Level with the head"
    model.add(mark, to: page.id)
    #expect(hand.wait { model.marginIsOpen && hand.desk.margin.notes.count == 1 })
    model.go(to: page.id)
    #expect(hand.wait { model.currentPage == page.id && !hand.desk.isMoving })
    return NoteTarget.mark(mark.id).id
  }

  /// How far under the head a note begins, where it is laid now.
  private func room(over id: MarginNote.ID, _ hand: Hand) throws -> CGFloat {
    let (desk, margin) = (hand.desk, hand.desk.margin)
    let highest = MarginColumn.highest(
      under: margin.head, width: desk.place.marginWidth, textScale: margin.textScale)
    let placed = NoteMeasure().placed(
      margin.notes, active: margin.active, scale: margin.textScale, width: desk.place.marginWidth, under: highest)
    let place = try #require(placed.places.first { margin.notes[$0.id].id == id })
    return place.top - desk.place.scroll - desk.place.paperTop - highest
  }

  @Test("Beside the top of a later page that is shown alone, a note is seen whole under the head")
  func noteBesideAPageAlone() async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      hand.desk.show(paged: true)
      let id = try self.remarkAtTheTop(desk)
      #expect(hand.wait { (try? self.room(over: id, hand)).map { $0 >= -0.5 } == true })
      #expect(hand.wait { hand.frame(of: Words.current.margin.above(1)) == nil })
      // Where the pages lie under one another nothing moves the note away from its place.
      hand.desk.show(paged: false)
      hand.settle(0.3)
      #expect(hand.desk.margin.notes.allSatisfy { $0.start == 0 })
    }
  }

  @Test("A press on the count of what is further up brings the note out, also if its place on the page is in view")
  func noteUnderTheHeadComesOut() async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      let id = try self.remarkAtTheTop(desk)
      let above = Words.current.margin.above(1)
      #expect(try hand.wait { hand.frame(of: above) != nil } && self.room(over: id, hand) < 0)
      #expect(hand.press(above))
      #expect(hand.wait { hand.frame(of: above) == nil && !hand.desk.isMoving })
      #expect(try self.room(over: id, hand) >= -0.5)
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

  @Test("The buttons of the notes are in the loop of the Tab key where Tab goes to buttons, and nowhere else")
  func notesInTheLoopOfTab() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .dense(DenseForm(1)))
      defer { hand.close() }
      defer {
        KeyboardNavigation.said = nil
        KeyboardNavigation.shared.ask()
      }
      let file = FileManager.default.temporaryDirectory.appending(path: "loop-\(UUID().uuidString).pdf")
      try Papers.denseForm(1).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      hand.model.choose(.fill)
      #expect(hand.wait(20) { hand.desk.margin.shown.count == DenseForm.rows })
      let margin = try #require(
        hand.desk.scrollView.subviews.first { String(describing: type(of: $0)).contains("MarginPart") })
      // SwiftUI has a view of the Mac's for each button that is in it.
      @MainActor func inTheLoop(_ goesToButtons: Bool) -> Int {
        KeyboardNavigation.said = goesToButtons
        KeyboardNavigation.shared.ask()
        hand.settle(0.2)
        return margin.subviews.count
      }
      #expect(inTheLoop(false) == 0)
      #expect(inTheLoop(true) > 12, "each note in view has one or two")
    }
  }

  @Test("Where Tab goes to buttons, those of the notes follow one another from the head down")
  func notesInTheirOrderForTab() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .dense(DenseForm(1)))
      defer { hand.close() }
      defer {
        KeyboardNavigation.said = nil
        KeyboardNavigation.shared.ask()
      }
      let file = FileManager.default.temporaryDirectory.appending(path: "order-\(UUID().uuidString).pdf")
      try Papers.denseForm(1).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      hand.model.choose(.fill)
      #expect(hand.wait(20) { hand.desk.margin.shown.count == DenseForm.rows })
      KeyboardNavigation.said = true
      KeyboardNavigation.shared.ask()
      hand.settle(0.4)
      let (desk, margin) = (hand.desk, hand.desk.margin)
      let host = try #require(
        desk.scrollView.subviews.first { String(describing: type(of: $0)).contains("MarginPart") })
      let head =
        desk.place.paperTop
        + MarginColumn.highest(
          under: margin.head, width: desk.place.marginWidth, textScale: margin.textScale)
      // Those of the notes, without the head and the foot.
      let heights = host.subviews.map { $0.convert($0.bounds, to: host).midY }
        .filter { $0 > head && $0 < host.bounds.height - 110 }
      #expect(heights.count > 8)
      // The button of a note is a little lower than its words.
      #expect(zip(heights, heights.dropFirst()).allSatisfy { $1 > $0 - 10 }, "\(heights)")
    }
  }
}
