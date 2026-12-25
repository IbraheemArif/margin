import AppKit
import DeskKit
import Foundation
import MarginUI
import TestSupport
import Testing

@testable import MarginApp
@testable import MarginCore

// Quick guards against what the stress tests found once. The stress tests themselves only run when
// asked: see `Stress`.

@MainActor
struct LargeTests {
  /// One page of a point by four hundred, as some files have for a strip of paper or a receipt.
  private static func page(_ size: CGSize) throws -> Page {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    context.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height / 2))
    context.endPDFPage()
    context.closePDF()
    let file = try SourceFile(contents: data as Data, from: URL(filePath: "/strip.pdf"))
    return try #require(Packet(file).pages.first)
  }

  @Test("The small picture of a page far taller than wide is at most four times as tall as wide")
  func tallPicture() throws {
    for size in [CGSize(width: 1, height: 400), CGSize(width: 72, height: 14_400), CGSize(width: 200, height: 2_000)] {
      let picture = try #require(PagePainter.picture(of: try Self.page(size), width: 184))
      #expect(picture.height <= 4 * 184, "\(size)")
      #expect(picture.width == PagePainter.pictureWidth(of: size, 184), "\(size)")
    }
    let usual = try #require(PagePainter.picture(of: try Self.page(CGSize(width: 612, height: 792)), width: 184))
    #expect(usual.width == 184 && usual.height == 238)
  }

  @Test("A book of five thousand pages opens, and its work is kept and comes back")
  func longBook() throws {
    let file = try SourceFile(contents: StrangeFiles.rawPages(5_000).data, from: URL(filePath: "/book.pdf"))
    var packet = Packet(file)
    #expect(packet.pages.count == 5_000)
    try packet.add(.box(CGRect(x: 10, y: 10, width: 50, height: 20)), to: packet.pages[4_999].id)
    let back = try Packet(restoring: packet.savedWork, files: [file])
    #expect(back.pages.count == 5_000 && back.pages[4_999].marks.count == 1)
  }
}

extension WindowTests {
  @Test(
    "In a document of thousands of pages and comments the margin is worked out in a moment, so that scrolling doesn't wait"
  )
  func marginOfALongDocument() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(StrangeFiles.comments(pages: 5_000, each: 1), named: "Book.pdf")
      try #require(desk.hand.open(file))
      let clock = ContinuousClock()
      let head = clock.measure { _ = desk.model.head }
      let notes = clock.measure { _ = desk.model.noteFacts }
      #expect(head < Pace.limit(.milliseconds(400)), "\(head)")
      #expect(notes < Pace.limit(.milliseconds(400)), "\(notes)")
      // A comment on each page, in the margin beside them.
      #expect(desk.hand.wait(20) { desk.desk.margin.notes.count == 5_000 })
      let change = clock.measure { desk.desk.handChanged() }
      #expect(change < Pace.limit(.milliseconds(150)), "\(change)")
      // Whether a word is a name here, which is asked for all that a copy still says before it can go.
      let names = clock.measure { for _ in 0..<20 { _ = Telling.words(in: "Grace") } }
      #expect(names < Pace.limit(.milliseconds(100)), "\(names)")
      // All of them picked for a new PDF, with the numbers and the name that say which.
      desk.model.beginPicking()
      desk.model.pickAll()
      let numbers = clock.measure { #expect(desk.model.pickedNumbers == "1-5000") }
      let name = clock.measure { _ = desk.model.nameOfPicked }
      #expect(numbers < Pace.limit(.milliseconds(400)), "\(numbers)")
      #expect(name < Pace.limit(.milliseconds(400)), "\(name)")
    }
  }
}

extension WindowTests {
  /// A book in which nobody is still looking for blanks.
  private static func openBook(_ desk: Desk, pages: Int = 5_000) throws -> [Page.ID] {
    try #require(desk.hand.open(desk.files.add(StrangeFiles.rawPages(pages).data, named: "Book.pdf")))
    #expect(desk.hand.wait(60) { desk.model.lookedThrough.isEmpty })
    return desk.pages.map(\.id)
  }

  /// How many pages were looked at for something that was done, in the core and for the margin and the toolbar.
  private static func looks(_ desk: Desk, during work: () throws -> Void) rethrows -> (core: Int, known: Int) {
    let before = (desk.model.packet.looks, desk.model.known.looks)
    try work()
    return (desk.model.packet.looks - before.0, desk.model.known.looks - before.1)
  }

  // These count pages and not milliseconds, so that they mean the same on any Mac.

  @Test("Moving a box and typing in five thousand pages look at the page in hand, and scrolling looks at none")
  func onlyThePageInHand() async throws {
    try await Desk.work(.nothing) { desk in
      let pages = try Self.openBook(desk)
      let last = pages.count - 1
      desk.desk.reveal(pages[last], nil, isGentle: false)
      desk.hand.waitUntilSharp()
      let adding = Self.looks(desk) {
        desk.model.add(.box(CGRect(x: 100, y: 300, width: 200, height: 120)), to: pages[last])
      }
      #expect(adding == (1, 1), "\(adding)")
      let moving = Self.looks(desk) {
        desk.hand.mouse(.leftMouseDown, desk.hand.onPage(last, 100, 450))
        for step in 1...20 { desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(last, 100 + Double(step) * 3, 450)) }
        desk.hand.mouse(.leftMouseUp, desk.hand.onPage(last, 160, 450))
      }
      #expect(desk.marks(last)[0].frame.minX == 160 && moving.core <= 22 && moving.known <= 22, "\(moving)")
      let typing = Self.looks(desk) {
        desk.model.beginText(at: CGPoint(x: 100, y: 600), on: desk.pages[last])
        desk.hand.type("The rent is due")
        desk.model.endTyping()
      }
      #expect(desk.marks(last).count == 2 && typing.core <= 16 && typing.known <= 17, "\(typing)")
      let back = Self.looks(desk) {
        while desk.model.packet.canUndo { desk.model.undo() }
      }
      #expect(back.core <= 8 && back.known <= 8, "\(back)")
      let scrolling = Self.looks(desk) {
        for _ in 0..<60 { desk.hand.scroll(-900) }
        desk.hand.settle(0.3)
      }
      #expect(scrolling.core == 0 && scrolling.known <= 12, "only those whose words were read: \(scrolling)")
    }
  }

  @Test("Fifteen thousand places are blacked out in one step that looks at each page once, and undone in another")
  func blackingOutEverything() async throws {
    try await Desk.work(.nothing) { desk in
      let pages = try Self.openBook(desk)
      let (model, hand) = (desk.model, desk.hand)
      var places: [PrivatePlace] = []
      for (number, page) in pages.enumerated() {
        for (index, kind) in [PrivateKind.name, .phone, .email].enumerated() {
          let area = CGRect(x: 72 + CGFloat(index) * 110, y: 46, width: 90, height: 12)
          places.append(
            PrivatePlace(kind: kind, place: FoundPlace(page: page, areas: [area], text: "\(kind) \(number)")))
        }
      }
      let hiding = Hiding.showing(places, in: model)
      (model.hiding, model.hidingPages) = (hiding, Dictionary(uniqueKeysWithValues: desk.pages.map { ($0.id, $0) }))
      let hidingAll = Self.looks(desk) {
        model.hideWhatWasFound()
        #expect(model.largeStep != nil && model.heldDetailCount == 0 && model.hiding != nil, "all or nothing")
        #expect(hand.wait(60) { model.largeStep == nil })
      }
      #expect(model.heldDetailCount == 15_000 && model.hiding == nil && desk.pages.allSatisfy { $0.blackoutCount == 3 })
      #expect(hidingAll.known <= 5_010 && desk.desk.margin.notes.count == 15_000, "\(hidingAll)")
      let undoing = Self.looks(desk) {
        model.undo()
        #expect(hand.wait(60) { model.largeStep == nil })
      }
      #expect(model.heldDetailCount == 0 && !model.packet.canUndo && desk.pages.allSatisfy(\.marks.isEmpty))
      #expect(undoing.core <= 5_000 && undoing.known <= 5_010, "\(undoing)")
      model.redo()
      #expect(hand.wait(60) { model.largeStep == nil } && model.heldDetailCount == 15_000)
      // Whoever goes on at once has all of it first.
      model.undo()
      model.add(.box(CGRect(x: 100, y: 300, width: 200, height: 120)), to: pages[0])
      #expect(model.heldDetailCount == 0 && desk.marks(0).count == 1 && !model.packet.canRedo)
    }
  }

  @Test("A large step is done once it was asked for, also if the list is closed, and a copy has all of it")
  func largeStepsAreWhole() async throws {
    try await Desk.work(.nothing) { desk in
      let pages = try Self.openBook(desk, pages: 200)
      let model = desk.model
      @MainActor func lookAtPlaces() {
        let found = pages.flatMap { page in
          (0..<4).map { row in
            PrivatePlace(
              kind: .phone,
              place: FoundPlace(
                page: page, areas: [CGRect(x: 72, y: 100 + row * 30, width: 90, height: 12)], text: "555-0104"))
          }
        }
        model.hidingPages = Dictionary(uniqueKeysWithValues: desk.pages.map { ($0.id, $0) })
        model.hiding = .showing(found, in: model)
      }
      // Cancel comes after the button was pressed and before it is done. What takes it back is Undo.
      lookAtPlaces()
      model.hideWhatWasFound()
      #expect(model.largeStep != nil)
      model.endHiding()
      #expect(model.hiding == nil && model.heldDetailCount == 0 && model.hasWork)
      desk.hand.wait(20) { model.largeStep == nil }
      #expect(model.heldDetailCount == 800 && model.packet.canUndo)
      model.undo()
      desk.hand.wait(20) { model.largeStep == nil }
      #expect(model.heldDetailCount == 0 && !model.packet.canUndo)
      // Pressed twice, it is there once.
      lookAtPlaces()
      model.hideWhatWasFound()
      model.hideWhatWasFound()
      #expect(model.heldDetailCount == 800 && model.largeStep == nil)
      model.undo()
      #expect(model.heldDetailCount == 800 && model.contentToKeep.state.glance.heldDetails == 800, "nothing half done")
      desk.hand.wait(20) { model.largeStep == nil }
      #expect(model.heldDetailCount == 0 && model.contentToKeep.state.glance.heldDetails == 0)
      // Nobody who asked for black areas gets a copy without them.
      lookAtPlaces()
      model.hideWhatWasFound()
      model.send(aim: .save, only: [pages[7]])
      #expect(model.heldDetailCount == 800)
      #expect(desk.hand.wait(60) { model.sheet != .lastLook(.working) })
      #expect(model.checked?.pages.map(\.blackoutCount) == [4])
      model.leaveSheet()
    }
  }
}

extension WindowTests {
  @Test("What is offered to be covered as well is gone through only when other words can be read, and then it is right")
  func offerFollowsWhatCanBeRead() async throws {
    try await Desk.work(.nothing) { desk in
      try #require(desk.hand.open(desk.files.add(StrangeFiles.text(40), named: "Long.pdf")))
      let (model, pages) = (desk.model, desk.pages.map(\.id))
      let line = CGRect(x: 126, y: 47, width: 60, height: 12)
      model.blackOut([Cover(area: line, text: "Nora Ellis")], on: pages[0])
      let offer = { model.isSaid(SameElsewhere.id) ? model.offers.first.map { $0.places.count } : nil }
      #expect(desk.hand.wait(20) { offer() != nil })
      let all = try #require(model.message?.title)
      /// What it says now, and whether going through all of it says the same.
      @MainActor func said() -> String? {
        let said = model.isSaid(SameElsewhere.id) ? model.message?.title : nil
        model.updateOffer()
        #expect(said == (model.isSaid(SameElsewhere.id) ? model.message?.title : nil))
        return said
      }
      let box = Mark.box(CGRect(x: 100, y: 300, width: 50, height: 50))
      model.add(box, to: pages[2])
      let gesture = Packet.Gesture()
      for step in 1...3 { model.move([box.id], by: CGSize(width: step, height: 0), during: gesture) }
      #expect(model.readable.count == 1 && !model.canReadOtherWords(after: PageChanges(pages: [pages[2]])))
      #expect(said() == all)
      // Covered there by hand, on a page that is turned, and all of it taken back.
      model.blackOut([Cover(area: line, text: "Nora Ellis")], on: pages[2])
      let covered = said()
      #expect(covered != all)
      model.turnPages([pages[3]])
      // It is looked at again, and what is offered there is still offered.
      #expect(said() == covered && model.offerLook != nil)
      #expect(desk.hand.wait(20) { model.offerLook == nil } && said() == covered)
      model.undo()
      #expect(said() == covered)
      #expect(desk.hand.wait(20) { model.offerLook == nil } && said() == covered)
      // Other black in the same place, and then the page left out and put back.
      let black = try #require(model.packet.page(pages[2])?.marks.last)
      _ = model.change {
        $0.delete(marks: [black.id])
        try $0.add(black.twin, to: pages[2])
      }
      #expect(said() == covered)
      // That were two steps. The name stands twice on each page, and one of the two is still open there.
      model.undo()
      #expect(said() == all)
      model.undo()
      #expect(said() == covered)
      model.holdBack([pages[2]])
      let without = said()
      #expect(without != covered && without != all)
      model.undo()
      #expect(said() == covered)
      model.undo()
      #expect(said() == all)
      while model.packet.canUndo { model.undo() }
      #expect(said() == nil && model.offers.isEmpty)
    }
  }

  @Test("What goes to the clipboard while a large step is worked out comes after all of it")
  func largeStepsComeBeforeCopying() async throws {
    try await Desk.work(.nothing) { desk in
      let pages = try Self.openBook(desk, pages: 200)
      let (model, hand) = (desk.model, desk.hand)
      var note = Mark.text("Nora Ellis", at: CGPoint(x: 100, y: 300), on: desk.pages[0], size: 12)
      note.remark = "Ask her"
      model.add(note, to: pages[0])
      let area = try #require(desk.marks(0).first?.frame)
      let found = pages.flatMap { page in
        (0..<4).map { row in
          let areas = [area.offsetBy(dx: 0, dy: CGFloat(row) * 40)]
          return PrivatePlace(kind: .name, place: FoundPlace(page: page, areas: areas, text: "Nora Ellis"))
        }
      }
      for command in [
        #selector(DocumentWindowController.copy(_:)), #selector(DocumentWindowController.copyAllMarks(_:)),
      ] {
        model.selectedMarks = [note.id]
        hand.clipboard.clearContents()
        model.hidingPages = Dictionary(uniqueKeysWithValues: desk.pages.map { ($0.id, $0) })
        model.hiding = .showing(found, in: model)
        model.hideWhatWasFound()
        #expect(model.largeStep != nil)
        hand.controller.perform(command, with: nil)
        #expect(model.largeStep == nil && model.heldDetailCount == 800)
        let copied = (hand.clipboard.pasteboardItems ?? []).flatMap { item in item.types.compactMap(item.data(forType:))
        }
        #expect(!copied.contains { $0.range(of: Data("Nora".utf8)) != nil }, "\(command)")
        model.undo()
        #expect(hand.wait(20) { model.largeStep == nil } && model.heldDetailCount == 0)
      }
    }
  }

  @Test("A copy with something blacked out that would have too many pages says so at once, before any page is read")
  func tooManyToBlackOutAtOnce() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(StrangeFiles.rawPages(Limits.blackoutPages + 1).data, named: "Long.pdf")
      try #require(desk.hand.open(file))
      desk.model.add(.blackout(CGRect(x: 70, y: 690, width: 100, height: 30)), to: desk.pages[0].id)
      desk.model.send(aim: .save)
      #expect(
        desk.model.sheet
          == .lastLook(
            .failed(message: Problem.tooManyPagesToBlackOut.localizedDescription, canRetry: false, hasPlace: false)))
      desk.model.leaveSheet()
      // Some of them can go.
      desk.model.send(aim: .save, only: desk.pages.prefix(2).map(\.id))
      #expect(desk.model.sheet == .lastLook(.working))
      #expect(desk.hand.wait(60) { desk.model.sheet != .lastLook(.working) })
      guard case .lastLook(.ready) = desk.model.sheet else {
        return #expect(Bool(false), "\(String(describing: desk.model.sheet))")
      }
    }
  }
}

extension LargeTests {
  @Test("Find stops at two thousand places, and says when there are more")
  func findSaysThereIsMore() async throws {
    for (times, hasMore) in [(2_000, false), (2_001, true)] {
      let file = try SourceFile(contents: StrangeFiles.repeated(times), from: URL(filePath: "/premises.pdf"))
      let found = try await PDFKitReader().search(for: "premises", in: Packet(file).pages)
      #expect(found.places.count == 2_000 && found.hasMore == hasMore, "\(times): \(found.places.count)")
    }
    #expect(Words.current.bar.countMore(3, 2_000) == "3 of more than 2000")
  }
}

extension WindowTests {
  @Test("The find field says when there are more places than it found")
  func findFieldSaysThereIsMore() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(StrangeFiles.repeated(2_400), named: "Premises.pdf")
      try #require(desk.hand.open(file))
      desk.model.setFind(FindState(isOpen: true))
      desk.model.setFind(FindState(isOpen: true, text: "premises"))
      #expect(desk.hand.wait(20) { if case .found = desk.model.find.result { true } else { false } })
      #expect(desk.model.find.result == .found(current: 1, total: 2_000) && desk.model.find.hasMore)
    }
  }
}

extension WindowTests {
  @Test("A long copy says how far it is within a second, Cancel ends it at once, and nothing goes on or is written")
  func cancellingALongCopy() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(StrangeFiles.text(120), named: "Long.pdf")
      try #require(desk.hand.open(file))
      let model = desk.model
      model.add(.blackout(CGRect(x: 66, y: 690, width: 150, height: 40), text: "Part 1"), to: desk.pages[0].id)
      model.send(aim: .save)
      let making = model.sending
      let start = ContinuousClock.now
      #expect(desk.hand.wait(20) { model.lookProgress != nil })
      #expect(ContinuousClock.now - start > .milliseconds(290), "a short one never says it")
      let progress = try #require(model.lookProgress)
      #expect(progress.count == 120 && (0...1).contains(progress.part))
      desk.hand.settle(0.2)
      #expect(desk.hand.frame(of: Words.current.margin.cancel) != nil)
      desk.hand.press(.escape)
      #expect(model.sheet == nil && model.lookProgress == nil && model.sending?.isCancelled != false)
      var isOver = false
      Task {
        await making?.value
        isOver = true
      }
      // At most the pages that were begun are finished.
      #expect(desk.hand.wait(6) { isOver })
      #expect(model.sheet == nil && model.checked == nil && model.lookProgress == nil && model.message == nil)
      #expect(!model.outbox.hasFiles && !model.isWriting)
    }
  }

  @Test("While Find private reads a long document it counts what it has found, and then the list has it all")
  func privateDetailsSoFar() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "long-\(UUID().uuidString).pdf")
      try StrangeFiles.text(400).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      model.beginHiding()
      #expect(model.hiding?.progress == 0 && model.hiding?.soFar == nil)
      var parts: [Double] = []
      var counts: [Int] = []
      hand.wait(120) {
        if let part = model.hiding?.progress { parts.append(part) }
        if let soFar = model.hiding?.soFar { counts.append(soFar[.email] ?? 0) }
        return model.hiding?.progress == nil
      }
      #expect(parts == parts.sorted() && counts == counts.sorted())
      #expect((counts.first ?? 0) > 0 && (counts.last ?? 0) <= 400)
      #expect(model.hiding?.soFar == nil && model.hiding?.found.count { $0.kind == .email } == 400)
    }
  }
}

extension WindowTests {
  /// The views of documents in a window, also one that nobody can see yet.
  private static func stages(in view: NSView?) -> Int {
    (view?.subviews ?? []).reduce(view is DocumentStage ? 1 : 0) { $0 + stages(in: $1) }
  }

  @Test("Calling an opening off between laying it out and showing it leaves an empty window, and nothing behind")
  func callingOffInTheLastMoment() async throws {
    try await Desk.work(.nothing) { desk in
      let (hand, controller) = (desk.hand, desk.hand.controller)
      controller.open(desk.files.agreement)
      let end = Date().addingTimeInterval(10)
      while Self.stages(in: hand.window.contentView) == 0, Date() < end {
        CFRunLoopRunInMode(.defaultMode, 0.001, true)
      }
      #expect(Self.stages(in: hand.window.contentView) == 1 && controller.model == nil && controller.state.isOpening)
      controller.escapeEmpty()
      hand.settle(0.3)
      #expect(Self.stages(in: hand.window.contentView) == 0 && controller.model == nil && controller.stage == nil)
      #expect(controller.state.phase == .empty)
      #expect(hand.open(desk.files.agreement) && Self.stages(in: hand.window.contentView) == 1)
      #expect(controller.state.phase == .document && hand.desk.isSharp)
    }
  }
}
