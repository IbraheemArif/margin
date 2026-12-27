import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What someone highlights and writes in the margin.
extension WindowTests {
  @Test("A note beside selected words highlights them, and is kept, undone and never in a copy")
  func remarkOnWords() async throws {
    try await Desk.report(2) { desk in
      let model = desk.model
      let id = desk.pages[0].id
      desk.readWords()
      desk.hand.drag(from: desk.hand.onPage(0, 80, 144), to: desk.hand.onPage(0, 200, 144))
      #expect(model.hasSelectedWords)
      #expect(desk.hand.wait { desk.desk.margin.notes.contains { $0.kind == .chosen(canEdit: true) } })
      model.remarkOnSelectedWords()
      let made = try #require(model.remark)
      #expect(!made.isNew && made.mark.highlight != nil)
      model.typeRemark("Ask Olive about this")
      #expect(desk.desk.margin.notes.contains { $0.title == "Ask Olive about this" })
      model.endRemark()
      let mark = try #require(model.page(id)?.marks.first)
      #expect(mark.remark == "Ask Olive about this" && model.remark == nil)
      let quote = model.quote(of: mark, on: desk.pages[0])
      #expect(
        quote.count > 4
          && desk.desk.margin.notes.contains { $0.kind == .marked(quote: MarginQuote(quote), remark: mark.remark) })
      #expect(model.message?.title == "Notes stay on this Mac. They are never in a copy.")

      let copy = try Export.data(for: model.packet.pages)
      #expect(PDFDocument(data: copy)?.string?.contains("Olive") == false)
      #expect(copy.range(of: Data("Ask Olive".utf8)) == nil)

      // It comes back with the rest of the work.
      let work = try SavedWork(reading: model.packet.savedWork.data())
      let again = try Packet(restoring: work, files: model.packet.sources)
      #expect(again.pages[0].marks == model.packet.pages[0].marks)
      model.undo()
      #expect(model.page(id)?.marks.first?.remark == nil && model.page(id)?.marks.count == 1)
    }
  }

  @Test("A press on the bare margin begins a note there, and one that says nothing is gone")
  func remarkBesideNothing() async throws {
    try await Desk.report(2) { desk in
      let model = desk.model
      let (page, height) = try #require(desk.desk.place(besideMargin: 300))
      #expect(page == desk.pages[0].id)
      model.beginRemark(beside: height, on: page)
      #expect(desk.desk.margin.notes.contains { $0.kind == .writing(quote: nil) })
      model.endRemark()
      #expect(model.packet.pages[0].marks.isEmpty && model.packet.undoName == nil && desk.desk.margin.notes.isEmpty)

      model.beginRemark(beside: height, on: page)
      model.typeRemark("  Look this up  ")
      // Anything else that is begun ends it.
      model.choose(.text)
      let mark = try #require(model.packet.pages[0].marks.first)
      #expect(mark.isPlace && mark.remark == "Look this up")
      // Nothing is on the page there: nothing to pick up, to draw or to print.
      #expect(model.packet.pages[0].mark(at: CGPoint(x: mark.frame.midX, y: mark.frame.midY)) == nil)
      #expect(!Export.isPicturesOnly(model.packet.pages))
      model.write(beside: mark.id)
      model.typeRemark("")
      model.endRemark()
      #expect(model.packet.pages[0].marks.isEmpty)
    }
  }

  @Test("When the margin gets another width while somebody writes in it, the lines go with it and nothing is lost")
  func writingInAnotherWidth() async throws {
    try await Desk.report(2, size: CGSize(width: 1440, height: 900)) { desk in
      let hand = desk.hand
      let (page, height) = try #require(desk.desk.place(besideMargin: 300))
      desk.model.beginRemark(beside: height, on: page)
      hand.settle(0.4)
      var text = "Ask Olive about this, and then call the owner about the window on the second floor again"
      hand.type(text)
      hand.settle(0.2)
      var widths: [CGFloat] = []
      for size in [CGSize(width: 2505, height: 1303), CGSize(width: 1440, height: 900)] {
        hand.window.setContentSize(size)
        hand.settle(0.5)
        let editor = try #require(hand.window.firstResponder as? NSTextView)
        let (container, letters) = (try #require(editor.textContainer), try #require(editor.layoutManager))
        #expect(abs(container.size.width - editor.frame.width) < 1, "\(container.size) in \(editor.frame)")
        #expect(letters.usedRect(for: container).height <= editor.frame.height + 0.5, "a line is cut off")
        #expect(editor.string == text && editor.selectedRange() == NSRange(location: text.utf16.count, length: 0))
        widths.append(editor.frame.width)
        hand.type(" now")
        text += " now"
        hand.settle(0.2)
      }
      #expect(widths[0] > widths[1] + 80)
      desk.model.endRemark()
      #expect(desk.model.packet.pages[0].marks.first?.remark == text)
    }
  }

  @Test("Whoever scrolls on while they write a remark goes on writing it")
  func writingOutOfView() async throws {
    try await Desk.report(2, size: CGSize(width: 1440, height: 900)) { desk in
      let hand = desk.hand
      let (page, height) = try #require(desk.desk.place(besideMargin: 300))
      desk.model.beginRemark(beside: height, on: page)
      hand.settle(0.4)
      hand.type("Ask Olive")
      hand.settle(0.2)
      #expect(hand.window.firstResponder is NSTextView)
      // The note is some 200 points over the window then.
      let before = desk.desk.scrolledTo.y
      hand.scroll(500)
      #expect(hand.wait { desk.desk.scrolledTo.y > before + 450 && !desk.desk.isMoving })
      hand.settle(0.3)
      #expect(hand.window.firstResponder is NSTextView, "the field still has the keys")
      hand.type(" about this")
      hand.settle(0.2)
      desk.model.endRemark()
      #expect(desk.model.packet.pages[0].marks.first?.remark == "Ask Olive about this")
    }
  }
}
