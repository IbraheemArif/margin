import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import MarginUI

@testable import MarginApp

/// Pages of made-up lines, so that nothing has to be drawn to be read. A tab parts the columns of a table.
struct LinesOfText: PageReading {
  var lines: [[String]]
  var pages: [Page]
  /// How much higher a line ends than it begins, for each point to the right, as on a page that was scanned crooked.
  var lean: CGFloat = 0

  init(_ lines: [[String]], lean: CGFloat = 0) throws {
    let file = try SourceFile(contents: Papers.report(lines.count), from: URL(filePath: "/nowhere/Lines.pdf"))
    (self.lines, self.lean, pages) = (lines, lean, Packet(file).pages)
  }

  func words(on page: Page) async throws -> [PageWord] {
    let lines = lines[pages.firstIndex { $0.id == page.id } ?? 0]
    // Each column begins at the same place in all rows of its table.
    return lines.enumerated().flatMap { number, line -> [PageWord] in
      line.split(separator: "\t", omittingEmptySubsequences: false).enumerated().flatMap { column, cell -> [PageWord] in
        var x = 50 + CGFloat(column) * 130
        return cell.split(separator: " ").map { word in
          defer { x += CGFloat(word.count) * 5 + 3 }
          let width = CGFloat(word.count) * 5
          let area = CGRect(
            x: x, y: 740 - CGFloat(number) * 14 + lean * (x + width / 2), width: width, height: 11)
          return PageWord(String(word), in: area, line: number)
        }
      }
    }
  }
  func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
  func name(for text: String) -> String { text }
  var canStraighten: Bool { false }
  func straightened(_ page: Page) async throws -> StraightPage? { nil }

  func details(known: [PrivateFinder.Known] = []) async throws -> [PrivateDetail] {
    try await PrivateFinder.details(in: pages, known: known, with: self)
  }

  /// What is found, place by place, without the signs around it: *name Nora Ellis*.
  func found(known: [PrivateFinder.Known] = []) async throws -> [String] {
    try await details(known: known).places(on: pages.map(\.id)).map {
      "\($0.kind) \($0.place.text.withoutLoosePunctuation)"
    }
  }

  /// What is found of a kind in a few words.
  static func found(_ kind: PrivateKind, in text: String) async throws -> [String] {
    let reader = try LinesOfText([[text]])
    return try await reader.details().places(on: reader.pages.map(\.id)).filter { $0.kind == kind }
      .map { $0.place.text.withoutLoosePunctuation }
  }
}
