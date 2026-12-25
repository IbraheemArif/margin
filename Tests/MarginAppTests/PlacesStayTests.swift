import CoreGraphics
import DeskKit
import Foundation
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Finding, selecting, copying, highlighting and *Edit text* go by where words and letters are said to stand, as black does.
/// What helps the black where lines touch must not move them anywhere else.
@MainActor
@Suite("Where words stand on ordinary pages")
struct PlacesStayTests {
  /// Papers whose lines don't touch, and the files of the other tests.
  private static func papers() throws -> [URL] {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(
      path: "Papers")
    let printed = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "pdf" && !$0.lastPathComponent.contains("scan") }.sorted { $0.path < $1.path }
    let made = try SampleFiles()
    return printed + [made.form, made.agreement, made.statement]
  }

  @Test("No line is taken for one that was added to another one")
  func jumps() throws {
    var letters = 0
    for url in try Self.papers() {
      let document = try #require(PDFDocument(url: url))
      for number in 0..<document.pageCount {
        let page = try #require(document.page(at: number))
        let said = (0..<page.numberOfCharacters).map(page.characterBounds(at:))
        letters += said.count
        let jumps = LineJumps(said)
        #expect(jumps.places.isEmpty && jumps.starts.isEmpty, "\(url.lastPathComponent), page \(number + 1)")
      }
    }
    #expect(letters > 40_000)
  }

  @Test("A heading ends with its last letter, also if small print stands far behind it on the line")
  func heading() async throws {
    let page = try SourceFile(opening: try SampleFiles().form).pages[0]
    let words = try await PDFKitReader().words(on: page)
    let (one, other) = (
      try #require(words.first { $0.text == "New" }), try #require(words.first { $0.text == "patient" })
    )
    // *patient* is a third wider than *New*. With a part of the gap behind it, it would be twice as wide nearly.
    #expect(other.area.width < one.area.width * 1.5, "\(one.area), \(other.area)")
    #expect(
      try #require(other.letters).insetBy(dx: -0.5, dy: 0).contains(CGPoint(x: other.area.maxX, y: other.area.midY)))
  }
}
