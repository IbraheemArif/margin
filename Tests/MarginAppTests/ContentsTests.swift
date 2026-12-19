import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// Chapters, bookmarks, the list of notes, and two pages side by side.
extension WindowTests {
  /// A report whose third and fifth page begin a chapter.
  private func withChapters(_ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let document = try #require(PDFDocument(data: Papers.report(6)))
      let root = PDFOutline()
      for (index, (name, page)) in [("Beginning", 0), ("Middle", 2), ("A detail", 4)].enumerated() {
        let chapter = PDFOutline()
        chapter.label = name
        chapter.destination = PDFDestination(page: try #require(document.page(at: page)), at: CGPoint(x: 0, y: 700))
        if index == 2 { root.child(at: 1)?.insertChild(chapter, at: 0) } else { root.insertChild(chapter, at: index) }
      }
      document.outlineRoot = root
      let file = FileManager.default.temporaryDirectory.appending(path: "chapters-\(UUID().uuidString).pdf")
      try #require(document.write(to: file))
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand()
      defer { hand.close() }
      #expect(hand.open(file))
      try work(hand)
    }
  }

  @Test("The contents follow the pages, and lead to them")
  func contents() async throws {
    try await withChapters { hand in
      let model = hand.model
      try #require(hand.wait { model.contents.count == 3 })
      #expect(model.contents.map(\.item.title) == ["Beginning", "Middle", "A detail"])
      #expect(model.contents.map(\.item.page) == [1, 3, 5])
      #expect(model.contents[2].item.kind == .chapter(level: 1) && model.head.detail == "Beginning")
      model.go(to: model.contents[1].page)
      #expect(hand.wait { model.head.detail == "Middle" })
      // A page that moves takes its chapter along, and one that is gone has none.
      model.movePages([model.packet.pages[4].id], to: 0)
      #expect(model.contents.map(\.item.title) == ["A detail", "Beginning", "Middle"])
      model.delete(pages: [model.packet.pages[0].id])
      #expect(model.contents.map(\.item.title) == ["Beginning", "Middle"])
    }
  }

  @Test("A bookmark is in the contents, is kept, and isn't a note")
  func bookmarks() async throws {
    try await withChapters { hand in
      let model = hand.model
      hand.wait { model.contents.count == 3 }
      model.go(to: model.packet.pages[3].id)
      hand.settle(0.4)
      model.toggleBookmark()
      #expect(model.isBookmarked && model.contents.map(\.item.page) == [1, 3, 4, 5] && model.markedItems.isEmpty)
      #expect(hand.desk.margin.notes.isEmpty && !Export.isPicturesOnly(model.packet.pages))
      let again = try Packet(
        restoring: SavedWork(reading: model.packet.savedWork.data()), files: model.packet.sources)
      #expect(again.pages[3].marks == model.packet.pages[3].marks)
      model.toggleBookmark()
      #expect(!model.isBookmarked && model.contents.count == 3)
    }
  }

  @Test("All highlights and notes can be copied as a text")
  func notesAsText() async throws {
    try await withChapters { hand in
      let model = hand.model
      model.beginRemark(beside: 500, on: model.packet.pages[0].id)
      model.typeRemark("First")
      model.beginRemark(beside: 300, on: model.packet.pages[2].id)
      model.typeRemark("Second")
      model.openIndex(.marks)
      #expect(model.markedItems.map(\.item.page) == [1, 3])
      #expect(model.marksAsText == "Page 1\nFirst\n\nPage 3\nSecond")
      hand.press(.escape)
      #expect(model.indexTab == nil)
    }
  }

  @Test("What was found is listed with the words beside it, and leads there")
  func foundList() async throws {
    try await withChapters { hand in
      let model = hand.model
      hand.command("f")
      hand.settle(0.4)
      hand.type("Part")
      #expect(hand.wait { model.foundPlaces.count == 6 })
      #expect(model.shownIndex == .found && model.foundItems.map(\.page) == [1, 2, 3, 4, 5, 6])
      guard case .found(_, let after) = model.foundItems[3].kind else { return #expect(Bool(false), "not a place") }
      #expect(after.hasPrefix("4 "), "\(after)")
      model.goToFound(3)
      #expect(hand.wait { model.currentPage == model.packet.pages[3].id } && model.foundItems[3].isCurrent)
      model.openIndex(nil)
      #expect(model.shownIndex == nil && model.find.isOpen)
      model.openIndex(.found)
      hand.press(.escape)
      #expect(model.shownIndex == nil)
    }
  }

  @Test("Two pages lie side by side, and each of them can be worked on")
  func twoPages() async throws {
    try await withChapters { hand in
      let model = hand.model
      hand.desk.show(columns: 2)
      hand.settle(0.5)
      let sheets = hand.desk.layout.sheets.map(\.frame)
      #expect(sheets[0].minY == sheets[1].minY && sheets[0].maxX < sheets[1].minX && sheets[2].minY > sheets[0].maxY)
      #expect(sheets.allSatisfy { $0.minX >= 0 && $0.maxX <= hand.desk.layout.marginLeft(scrolled: 0) + 0.5 })
      model.choose(.text)
      hand.click(hand.onPage(1, 300, 300))
      hand.type("On the right")
      hand.press(.escape)
      hand.click(hand.onPage(0, 300, 300))
      hand.type("On the left")
      hand.press(.escape)
      #expect(model.packet.pages[0].marks.first?.note?.text == "On the left")
      #expect(model.packet.pages[1].marks.first?.note?.text == "On the right")
      hand.desk.show(columns: 1)
      hand.settle(0.3)
      #expect(hand.desk.layout.sheets[1].frame.minY > hand.desk.layout.sheets[0].frame.maxY)
    }
  }
}
