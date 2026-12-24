import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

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
      #expect(head < .milliseconds(400), "\(head)")
      #expect(notes < .milliseconds(400), "\(notes)")
      // A comment on each page, in the margin beside them.
      #expect(desk.hand.wait(20) { desk.desk.margin.notes.count == 5_000 })
      let change = clock.measure { desk.desk.handChanged() }
      #expect(change < .milliseconds(150), "\(change)")
      // Whether a word is a name here, which is asked for all that a copy still says before it can go.
      let names = clock.measure { for _ in 0..<20 { _ = Telling.words(in: "Grace") } }
      #expect(names < .milliseconds(100), "\(names)")
      // All of them picked for a new PDF, with the numbers and the name that say which.
      desk.model.beginPicking()
      desk.model.pickAll()
      let numbers = clock.measure { #expect(desk.model.pickedNumbers == "1-5000") }
      let name = clock.measure { _ = desk.model.nameOfPicked }
      #expect(numbers < .milliseconds(400), "\(numbers)")
      #expect(name < .milliseconds(400), "\(name)")
    }
  }
}

extension WindowTests {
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
