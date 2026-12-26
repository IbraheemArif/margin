import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing
import os

@testable import MarginApp
@testable import MarginCore

/// Copies with something black, read by the Mac itself: what can be copied out of them, and what can't.
@Suite("The words of a copy with something black", .serialized)
struct WordsApartTests {
  /// Reads as the app does, and keeps what it has read.
  private final class Reader: WordReader {
    let read = OSAllocatedUnfairLock<[FoundWord]>(initialState: [])

    func words(in picture: FinishedPicture) throws -> [FoundWord] {
      let words = try VisionReader().words(in: picture)
      read.withLock { $0 += words }
      return words
    }
  }

  @Test(
    "They are apart as on the page, and nothing is left of what is covered",
    arguments: [("school-report", 1, "Anaïs"), ("employment-letter", 1, "Ellis"), ("lease", 0, "Daniel")])
  func apart(paper: String, page: Int, name: String) throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Papers/\(paper).pdf")
    let document = try #require(PDFDocument(url: file))
    let sheet = try #require(document.page(at: page))
    let places = document.findString(name, withOptions: .caseInsensitive).filter { $0.pages.contains(sheet) }
      .map { $0.bounds(for: sheet).insetBy(dx: -1, dy: -1) }
    try #require(!places.isEmpty)
    var packet = Packet(try SourceFile(opening: file))
    let id = packet.pages[page].id
    for place in places { try packet.add(.blackout(place, text: name), to: id) }

    let reader = Reader()
    let copy = try Export.data(for: [packet.pages[page]], searchableWith: reader)
    let text = try #require(PDFDocument(data: copy)?.string)
    var there = Dictionary(grouping: text.split(whereSeparator: \.isWhitespace).map(String.init)) { $0 }
      .mapValues(\.count)
    // What touches the black is left out on purpose.
    let read = reader.read.withLock { $0 }.filter { word in
      !places.contains { $0.insetBy(dx: -1, dy: -1).intersects(word.area) }
    }.map(\.text)
    let lost = read.filter { word in
      guard let count = there[word], count > 0 else { return true }
      there[word] = count - 1
      return false
    }
    #expect(read.count > 100 && lost.count * 50 < read.count, "together or left out: \(lost)")
    #expect(!text.localizedCaseInsensitiveContains(name) && !String(decoding: copy, as: UTF8.self).contains(name))
    #expect(!text.contains("  "), "what is covered leaves no room that says how long it was")
  }

  @Test("A letter and a bill with prices can go with something black on them", arguments: ["german-letter", "invoice"])
  func canGo(paper: String) async throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Papers/\(paper).pdf")
    var packet = Packet(try SourceFile(opening: file))
    let words = try await PDFKitReader().words(on: packet.pages[0])
    let word = try #require(words.first { $0.text.count > 5 && $0.text.allSatisfy(\.isLetter) })
    try packet.add(.blackout(Cover.over(word.area, text: nil).area, text: word.text), to: packet.pages[0].id)
    let copy = try Export.data(for: packet.pages, searchableWith: VisionReader())
    let hidden = try await PDFKitReader().hidden(in: packet, leaving: packet.pages)
    #expect(throws: Never.self) {
      try LastLook.report(on: copy, for: .init(pages: packet.pages, isSearchable: true, hidden: hidden))
    }
  }

  /// Every so many words are covered, and some of them are left in other places.
  @Test(
    "A page on its side or upside down can go as well, and the rest can be found as if it were upright",
    arguments: [("lab-result", 1), ("credit-card-statement", 3), ("cv", 1), ("t4", 1), ("german-letter", 2)])
  func turned(paper: String, turn: Int) async throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Papers/\(paper).pdf")
    var packet = Packet(try SourceFile(opening: file))
    let id = packet.pages[0].id
    let words = try await PDFKitReader().words(on: packet.pages[0])
    let long = words.filter { $0.text.count > 3 }
    let covered = stride(from: 7, to: long.count, by: 23).map { long[$0] }
    for word in covered {
      try packet.add(.blackout(Cover.over(word.area, text: nil).area, text: word.text), to: id)
    }
    let once = covered.map(\.text).filter { text in words.count { $0.text == text } == 1 }
    try #require(!once.isEmpty)
    /// Two words that follow each other on the page and in the copy.
    func pairs() async throws -> Int {
      let pages = [packet.pages[0]]
      let copy = try Export.data(for: pages, searchableWith: VisionReader())
      let hidden = try await PDFKitReader().hidden(in: packet, leaving: pages)
      #expect(throws: Never.self) {
        try LastLook.report(on: copy, for: .init(pages: pages, isSearchable: true, hidden: hidden))
      }
      let said = try #require(PDFDocument(data: copy)?.string).split(whereSeparator: \.isWhitespace).map(String.init)
      #expect(once.filter(said.contains) == [])
      let there = Set(zip(said, said.dropFirst()).map { "\($0) \($1)" })
      return zip(words, words.dropFirst()).count { there.contains("\($0.text) \($1.text)") }
    }
    let upright = try await pairs()
    packet.turn([id], by: QuarterTurn(turn))
    let turned = try await pairs()
    #expect(turned * 10 > upright * 9, "\(turned) of \(upright)")
  }

  /// The Mac reads the print that most of a page has and not what runs another way beside it.
  /// A watermark is read at a slant, and lies neither along the lines nor across them. Whoever blacked out the name that it
  /// says is told, and the copy can go.
  @Test(
    "A name that is black and stands in the watermark too stops no copy, however the page lies",
    arguments: 0..<4, ["Only for Ottilie Qvarn", "Ottilie Qvarn"])
  func nameInTheWatermark(turned: Int, words: String) async throws {
    let lines = ["Dear Ms Ottilie Qvarn,", "Twelve months from Monday,", "The heating was mended.", "850 € im Monat"]
    let page: [CoverDesk.Print] = lines.enumerated().map { ($1, 72, 700 - CGFloat($0) * 40) }
    for paper in [try await CoverDesk.pdf([page]), try await CoverDesk.pdf([page], isScan: true)] {
      var packet = Packet(try SourceFile(contents: paper, from: URL(filePath: "/Letter.pdf")))
      let id = packet.pages[0].id
      for _ in 0..<turned { packet.turn([id]) }
      let read = try await PDFKitReader().words(on: packet.pages[0])
      let name = read.filter { $0.text.contains("Ottilie") || $0.text.contains("Qvarn") }.map(\.area)
      if !name.isEmpty {
        let area = name.reduce(CGRect.null) { $0.union($1) }
        try packet.add(.blackout(Cover.over(area, text: nil).area, text: "Ottilie Qvarn"), to: id)
      } else {
        // A scan says nothing by itself. The black lies where the print is, and somebody has read it.
        let print = CGRect(x: 95, y: 697, width: 110, height: 14)
        let sheet = QuarterTurn(turned)
        let place = print.applying(sheet.transform(on: CGSize(width: 612, height: 792)))
        try packet.add(.blackout(place, text: "Ottilie Qvarn"), to: id)
      }
      packet.setLabels(PageLabels(watermark: Watermark(words: words)), named: "Add")
      let copy = try Export.data(for: packet.pages, searchableWith: VisionReader())
      let hidden = try await PDFKitReader().hidden(in: packet, leaving: packet.pages)
      #expect(throws: Never.self, "turned \(turned)") {
        try LastLook.report(on: copy, for: .init(pages: packet.pages, isSearchable: true, hidden: hidden))
      }
    }
  }

  @Test("Print that runs up and down beside the rest stops nothing, however the page lies", arguments: 0..<4)
  func columnOnItsSide(turned: Int) async throws {
    let page = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGDataConsumer(data: page).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
    func write(_ text: String, _ size: CGFloat, along way: CGAffineTransform = .identity, at place: CGPoint) {
      let look = [kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, size, nil)] as CFDictionary
      context.textMatrix = way
      context.textPosition = place
      CTLineDraw(
        CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, look)), context)
    }
    context.beginPDFPage(nil)
    write("The tenant pays the rent on the first day of each month.", 12, at: CGPoint(x: 72, y: 700))
    write("Questions go to Wiśniewski Rentals at 555-0104.", 12, at: CGPoint(x: 72, y: 680))
    write("Phone 555-0104", 12, at: CGPoint(x: 72, y: 660))
    let up = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
    write("Copy for Wiśniewski Rentals, phone 555-0104", 11, along: up, at: CGPoint(x: 590, y: 200))
    let down = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
    write("Received at the front desk", 11, along: down, at: CGPoint(x: 30, y: 600))
    context.endPDFPage()
    context.closePDF()
    var packet = Packet(try SourceFile(contents: page as Data, from: URL(filePath: "/column.pdf")))
    let id = packet.pages[0].id
    let words = try await PDFKitReader().words(on: packet.pages[0])
    let number = try #require(words.first { $0.text == "555-0104" && $0.area.minY < 670 && $0.area.minX < 200 })
    try packet.add(.blackout(Cover.over(number.area, text: nil).area, text: "555-0104"), to: id)
    packet.turn([id], by: QuarterTurn(turned))
    let copy = try Export.data(for: packet.pages, searchableWith: VisionReader())
    let hidden = try await PDFKitReader().hidden(in: packet, leaving: packet.pages)
    let report = try LastLook.report(on: copy, for: .init(pages: packet.pages, isSearchable: true, hidden: hidden))
    #expect(report.alsoWritten.map(\.text) == ["555-0104"])
    let said = try #require(PDFDocument(data: copy)?.string)
    #expect(said.contains("the first day of each month") && said.contains("Rentals at 555-0104"), "\(said)")
  }
}
