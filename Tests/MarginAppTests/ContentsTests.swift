import DeskKit
import Foundation
import MarginCore
@testable import MarginUI
import PDFKit
import TestSupport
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
      // In the list it is called by the first line of its page, and the button says which page it is about.
      model.openIndex(.contents)
      #expect(hand.wait { model.contents[2].item.title.hasPrefix("Part 4") })
      #expect(hand.wait { hand.frame(of: Words.current.index.removeBookmarkFrom(4)) != nil })
      model.openIndex(nil)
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

  @Test("Comments by others stand beside their place, and not those under black")
  func comments() async throws {
    try await Desk.onRunLoop {
      let document = try #require(PDFDocument(data: Papers.report(2)))
      let page = try #require(document.page(at: 1))
      for (index, (name, text)) in [("Olive Penn", "Is this the right sum?"), ("", "Second")].enumerated() {
        let note = PDFAnnotation(
          bounds: CGRect(x: 100, y: 600 - CGFloat(index) * 200, width: 20, height: 20), forType: .text,
          withProperties: nil)
        (note.contents, note.userName) = (text, name)
        note.modificationDate = index == 0 ? try Date("2025-03-03T12:00:00Z", strategy: .iso8601) : nil
        page.addAnnotation(note)
      }
      let file = FileManager.default.temporaryDirectory.appending(path: "comments-\(UUID().uuidString).pdf")
      try #require(document.write(to: file))
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand()
      defer { hand.close() }
      #expect(hand.open(file))
      #expect(hand.wait { hand.desk.margin.notes.count == 2 })
      let note = try #require(hand.desk.margin.notes.first)
      #expect(note.title == "Olive Penn, March 3, 2025" && note.kind == .comment("Is this the right sum?"))
      let id = hand.model.packet.pages[1].id
      hand.model.blackOut([Cover(area: CGRect(x: 90, y: 390, width: 60, height: 40))], on: id)
      #expect(hand.model.commentFacts.count == 1)
      // They don't go out with a copy, and can't be changed here.
      let copy = try Export.data(for: [hand.model.packet.pages[0]])
      #expect(PDFDocument(data: copy)?.page(at: 0)?.annotations.isEmpty == true)
      hand.model.delete(pages: [id])
      #expect(hand.model.commentFacts.isEmpty)
    }
  }

  @Test("All pages can be seen at a glance, and Escape closes that first")
  func allPages() async throws {
    try await withChapters { hand in
      let model = hand.model
      hand.desk.model.gridIsOpen = true
      hand.settle(0.5)
      model.openIndex(.contents)
      hand.press(.escape)
      #expect(!model.gridIsOpen && model.indexTab == .contents)
    }
  }

  @Test("The card in the bar offers every way to look at the pages")
  func ways() async throws {
    let wasDark = DarkPaper.isOn
    defer { DarkPaper.isOn = wasDark }
    DarkPaper.isOn = false
    try await withChapters { hand in
      let model = hand.model
      /// Returns which of them were on before.
      @MainActor func choose(_ name: String) -> Set<String> {
        let content = hand.controller.card
        let items = content.layouts + content.groups.flatMap(\.items)
        #expect(hand.press("View"))
        hand.settle(0.3)
        #expect(hand.press(name))
        hand.settle(0.5)
        #expect(hand.controller.state.card == nil)
        return Set(items.filter { $0.isOn && $0.id != "width" }.map(\.title))
      }
      #expect(choose("Side by side") == ["Scroll"] && model.columns == 2)
      #expect(choose("One at a time") == ["Side by side"] && model.isPaged && model.columns == 1)
      // A page that is shown alone fits the window, and the card says that as well.
      #expect(choose("All pages") == ["One at a time", "Fit the page"] && model.gridIsOpen)
      model.gridIsOpen = false
      #expect(choose("Scroll") == ["One at a time", "Fit the page"] && !model.isPaged && !model.gridIsOpen)
      #expect(choose("Dark paper") == ["Scroll"] && DarkPaper.isOn)
      #expect(choose("Dark paper") == ["Scroll", "Dark paper"] && !DarkPaper.isOn)
    }
  }

  @Test("One page at a time: a movement or a key turns to the next, and no more than one")
  func pageByPage() async throws {
    try await withChapters { hand in
      let (model, desk) = (hand.model, hand.desk)
      model.go(to: model.packet.pages[1].id)
      hand.settle(0.6)
      desk.show(paged: true)
      hand.settle(0.3)
      @MainActor func isAt(_ number: Int) -> Bool {
        hand.wait { !desk.isMoving && model.currentPage == model.packet.pages[number - 1].id }
          && desk.scrolledTo.y == desk.currentLayout.top(of: number - 1)
      }
      #expect(isAt(2))
      hand.swipe([12, 20, 30, 80, 120], runningOn: [90, 60, 30, 10])
      #expect(isAt(3), "\(desk.scrolledTo)")
      hand.swipe([-20, -60])
      #expect(isAt(2))
      // Too little to be meant.
      hand.swipe([10, 8])
      #expect(isAt(2))
      hand.settle(0.3)
      hand.wheel(1)
      #expect(isAt(3))
      hand.settle(0.3)
      hand.wheel(-1)
      #expect(isAt(2))
      for (key, number) in [
        (Hand.Key.pageDown, 3), (.right, 4), (.down, 5), (.left, 4), (.end, 6), (.pageDown, 6), (.home, 1),
      ] {
        hand.press(key)
        #expect(isAt(number), "\(key)")
      }
      // A page that is larger than the window is scrolled to its end first.
      desk.setZoom(2.5)
      hand.settle(0.4)
      desk.reveal(model.packet.pages[0].id, nil, isGentle: false)
      hand.swipe([60, 30])
      #expect(model.currentPage == model.packet.pages[0].id && desk.scrolledTo.y > 80)
      hand.swipe(Array(repeating: 120, count: 30))
      #expect(hand.wait { !desk.isMoving } && model.currentPage == model.packet.pages[0].id)
      hand.swipe([60])
      #expect(isAt(2))
      desk.show(columns: 1)
      hand.settle(0.3)
      #expect(!model.isPaged && model.currentPage == model.packet.pages[1].id)
    }
  }

  @Test("A frame lies round what is printed, can be pulled, and what is outside is gone, on one page or on all")
  func cropping() async throws {
    try await withChapters { hand in
      let model = hand.model
      let size = model.packet.pages[0].size
      hand.command("k")
      #expect(model.cropping != nil)
      // On a quick Mac it may have been found already.
      #expect(hand.wait { model.cropping.map { $0.area.width < size.width } == true }, "it finds what is printed")
      hand.settle(0.3)
      let area = try #require(model.cropping?.area)
      #expect(area.width < size.width && area.height < size.height)
      // A new frame, then one of its corners, and then all of it.
      hand.drag(from: hand.onPage(0, 20, 20), to: hand.onPage(0, 300, 320))
      var frame = try #require(model.cropping?.area)
      #expect(abs(frame.width - 280) < 1.5 && abs(frame.height - 300) < 1.5, "\(frame)")
      hand.drag(from: hand.onPage(0, 300, 320), to: hand.onPage(0, 340, 380))
      frame = try #require(model.cropping?.area)
      #expect(abs(frame.width - 320) < 2 && abs(frame.height - 360) < 2, "\(frame)")
      hand.drag(from: hand.onPage(0, 180, 200), to: hand.onPage(0, 190, 220))
      let moved = try #require(model.cropping?.area)
      #expect(abs(moved.minX - frame.minX - 10) < 1.5)
      #expect(model.packet.pages[0].marks.isEmpty && !model.packet.canUndo)
      hand.press(.escape)
      #expect(model.cropping == nil)

      hand.command("k")
      hand.settle(0.3)
      hand.drag(from: hand.onPage(0, 20, 20), to: hand.onPage(0, 320, 320))
      #expect(hand.press("Crop this page"))
      #expect(model.packet.pages[0].isTrimmed && abs(model.packet.pages[0].size.width - 300) < 2)
      #expect(!model.packet.pages[1].isTrimmed && model.message == nil, "one sees it")
      model.undo()
      #expect(!model.packet.pages[0].isTrimmed)
      hand.command("k")
      hand.settle(0.3)
      #expect(hand.press("Crop all 6 pages"))
      #expect(model.packet.pages.allSatisfy { $0.isTrimmed })
      model.showWhole(model.packet.pages.map(\.id))
      #expect(model.packet.pages.allSatisfy { $0.size == size })
    }
  }

  @Test("The magnifier shows what is under the pointer, and Escape puts it away first")
  func lens() async throws {
    try await withChapters { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.mouse(.mouseMoved, hand.onPage(0, 200, 120))
      hand.type("`")
      let lens = try #require(desk.lens)
      let height = model.packet.pages[0].size.height
      #expect(abs(lens.area.midX - 200) < 1 && abs(lens.area.midY - (height - 120)) < 1 && !lens.layer.isHidden)
      hand.mouse(.mouseMoved, hand.onPage(0, 300, 320))
      #expect(abs(lens.area.midX - 300) < 1)
      model.openIndex(.contents)
      hand.press(.escape)
      #expect(desk.lens == nil && model.indexTab == .contents)
    }
  }

  @Test("Several files are joined in the order of their names, in a new window or at the end of a document")
  func joining() async throws {
    try await Desk.onRunLoop {
      let folder = FileManager.default.temporaryDirectory.appending(path: "join-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let files = try [("Part 10", 1), ("Part 2", 3), ("Part 1", 2)].map { name, pages in
        let file = folder.appending(path: name + ".pdf")
        try Papers.report(pages).write(to: file)
        return file
      }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let hand = Hand(windows)
      defer { hand.close() }
      hand.controller.join(files)
      #expect(hand.wait(15) { hand.controller.state.model?.packet.pages.count == 6 })
      let model = hand.model
      #expect(model.name == "Part 1" && Set(model.packet.sources.map(\.url.lastPathComponent)).count == 3)
      #expect(model.packet.pages.compactMap { $0.source?.file.url.lastPathComponent }.last == "Part 10.pdf")
      hand.controller.join([files[1]])
      #expect(hand.wait(15) { model.packet.pages.count == 9 })
    }
  }

  @Test("Files are joined from the menu of an empty window and without any, and a bad one is left out and named")
  func joiningFromNothing() async throws {
    try await Shelf.work { shelf in
      let folder = shelf.files.folder
      let sitting = shelf.sit()
      let hand = sitting.hand
      var panels: [NSSavePanel] = []
      hand.controller.onPanel = { panels.append($0) }
      #expect(hand.choose("Join Files…") && panels.count == 1)
      #expect(!hand.choose("Join Files…"), "one panel at a time")
      hand.controller.onAnswer?(.cancel)

      let bad = folder.appending(path: "A bad one.pdf")
      try Data("no PDF at all".utf8).write(to: bad)
      let files = try [("B", 2), ("C", 3)].map { name, pages in
        let file = folder.appending(path: name + ".pdf")
        try Papers.report(pages).write(to: file)
        return file
      }
      hand.controller.join([files[1], bad, files[0]])
      #expect(hand.wait(20) { hand.controller.model?.packet.pages.count == 5 })
      #expect(hand.model.name == "B")
      #expect(
        hand.wait { hand.model.message?.title == "“A bad one” can’t be added." }, "\(hand.model.message as Any)")

      // A first file that nobody gives the password of takes nothing with it into what is opened next.
      let second = sitting.window()
      let locked = folder.appending(path: "A locked one.pdf")
      let document = try #require(PDFDocument(data: Papers.report(1)))
      let data = document.dataRepresentation(options: [
        PDFDocumentWriteOption.userPasswordOption: "x", PDFDocumentWriteOption.ownerPasswordOption: "y",
      ])
      try data?.write(to: locked)
      second.controller.join([locked, files[1]])
      #expect(second.wait { if case .locked = second.controller.state.phase { true } else { false } })
      second.press(.escape)
      #expect(second.wait { second.controller.isFree })
      second.open(shelf.files.statement)
      second.settle(0.5)
      #expect(second.model.packet.pages.count == 1)

      // And if none of them can be opened, all of them are named.
      let third = sitting.window()
      let worse = folder.appending(path: "Worse.pdf")
      try Data("neither".utf8).write(to: worse)
      third.controller.join([bad, worse])
      #expect(
        third.wait {
          sitting.windows.all.contains {
            $0.state.shown?.title == "“A bad one” and “Worse” can’t be added."
              || $0.state.messages.all.contains {
                $0.message.title == "“A bad one” and “Worse” can’t be added."
              }
          }
        })

      for controller in sitting.windows.all { controller.window?.close() }
      hand.settle(0.3)
      #expect(sitting.windows.all.isEmpty)
      sitting.windows.onMake = { controller in
        if let window = controller.window { Hand.putOutOfSight(window, size: CGSize(width: 900, height: 600)) }
        controller.onPanel = { panels.append($0) }
      }
      sitting.app.joinFiles(nil)
      #expect(sitting.windows.all.count == 1 && panels.count == 2)
      sitting.windows.all.first?.onAnswer?(.cancel)
      sitting.windows.all.first?.window?.close()
    }
  }

  @Test("Page numbers, a watermark and stamps: each is one step, stays on the paper, and is in the copy")
  func labels() async throws {
    var copy = Data()
    try await withChapters { hand in
      let model = hand.model
      model.beginLabels(.numbers)
      model.labels?.choose(.ofAll)
      hand.settle(0.3)
      #expect(hand.press("Add to 6 pages"))
      #expect(model.packet.pages.map { $0.number?.note?.text } == (1...6).map { "\($0) of 6" })
      let middle = try #require(model.packet.pages[2].number?.frame.midX)
      #expect(abs(middle - model.packet.pages[2].size.width / 2) < 1)
      hand.command("z")
      #expect(model.packet.pages.allSatisfy { $0.number == nil && $0.marks.isEmpty })
      model.beginLabels(.watermark)
      hand.settle(0.3)
      hand.press(.escape)
      #expect(model.labels == nil)
      model.beginLabels(.watermark)
      model.putLabels()
      #expect(model.packet.pages.allSatisfy { $0.watermark != nil })
      // What is under it can still be reached.
      #expect(model.packet.pages[0].mark(at: CGPoint(x: 90, y: 700)) == nil)
      #expect(model.putDown("stamp PAID", at: CGPoint(x: 5, y: 5), on: model.packet.pages[0]))
      let stamp = try #require(model.packet.pages[0].marks.last)
      #expect(CGRect(origin: .zero, size: model.packet.pages[0].size).insetBy(dx: -0.1, dy: -0.1).contains(stamp.frame))
      #expect(model.packet.undoName == "Stamp" && stamp.spokenName == "Stamp, PAID")
      let kept = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(stamp))
      #expect(kept == stamp)
      copy = try Export.data(for: model.packet.pages)
    }
    let first = PDFDocument(data: copy)?.page(at: 0)?.string ?? ""
    #expect(first.contains("DRAFT") && first.contains("PAID"), "\(first)")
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

@Suite("Hostile contents")
struct HostileContentsTests {
  /// Entries on eight levels, seven on each, that all have the next level under them. That makes 6.7 million.
  private static let file: Data = {
    let (levels, across) = (8, 7)
    var objects = [
      "<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] >>",
    ]
    func number(_ level: Int, _ place: Int) -> Int { 5 + level * across + place }
    let last = number(levels, 0)
    objects.append("<< /Type /Outlines /First \(number(0, 0)) 0 R /Last \(last) 0 R /Count \(across + 1) >>")
    for level in 0..<levels {
      for place in 0..<across {
        var entry = "<< /Title () /Parent \(level == 0 ? 4 : number(level - 1, 0)) 0 R "
        if place + 1 < across { entry += "/Next \(number(level, place + 1)) 0 R " }
        if level == 0, place + 1 == across { entry += "/Next \(last) 0 R " }
        if level + 1 < levels {
          entry += "/First \(number(level + 1, 0)) 0 R /Last \(number(level + 1, across - 1)) 0 R /Count \(across) "
        }
        objects.append(entry + ">>")
      }
    }
    objects.append("<< /Title (The end) /Parent 4 0 R /Dest [3 0 R /Fit] >>")
    var file = "%PDF-1.4\n"
    var places: [Int] = []
    for (index, object) in objects.enumerated() {
      places.append(file.utf8.count)
      file += "\(index + 1) 0 obj \(object) endobj\n"
    }
    let table = file.utf8.count
    file += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    file += places.map { String(format: "%010d 00000 n \n", $0) }.joined()
    file += "trailer << /Size \(objects.count + 1) /Root 1 0 R >>\nstartxref\n\(table)\n%%EOF"
    return Data(file.utf8)
  }()

  @Test("A small file with millions of entries in its contents is given up on, and not read to the end")
  func millions() throws {
    let file = try SourceFile(contents: Self.file, from: URL(filePath: "/nowhere/Contents.pdf"))
    let time = Pace.work { #expect(file.chapters().isEmpty, "the one with a title stands after all the others") }
    #expect(time < Pace.limit(.seconds(10)), "\(time)")
  }
}
