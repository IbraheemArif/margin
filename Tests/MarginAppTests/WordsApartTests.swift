import CoreGraphics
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
}
