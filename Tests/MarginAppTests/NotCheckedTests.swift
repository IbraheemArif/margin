import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Reads like the app does, but can't read some of the pages.
private struct HalfBlind: PageReading {
  let canStraighten = false
  /// Counted from 1, in their files.
  let blind: Set<Int>
  private let reader = PDFKitReader()

  init(_ blind: Set<Int>) { self.blind = blind }

  func words(on page: Page) async throws -> [PageWord] {
    if let index = page.source?.index, blind.contains(index + 1) { throw PageNotRead() }
    return try await reader.words(on: page)
  }
  func search(for text: String, in pages: [Page]) async throws -> FoundWords {
    try await reader.search(for: text, in: pages)
  }
  func places(sameAs text: String, in pages: [Page]) async throws -> [FoundPlace] { [] }
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
  func name(for text: String) -> String { reader.name(for: text) }
  func straightened(_ page: Page) async throws -> StraightPage? { nil }
}

extension WindowTests {
  @Test(
    "Where something is blacked out, a page that couldn't be read is said, isn't taken for one without words, and stops nobody"
  )
  func pagesThatCouldNotBeRead() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "blind-\(UUID().uuidString).pdf")
      try Papers.report(4).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      var engines = Engines.samples()
      engines.pages = HalfBlind([2, 4])
      let hand = Hand(engines: engines)
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      let words = Words.current.look
      /// Whether the last look names pages by these numbers, and nothing if they are nil.
      @MainActor func names(_ numbers: [Int]?, _ pages: [Page.ID]? = nil) -> Bool {
        model.send(aim: .save, only: pages)
        #expect(hand.wait(20) { model.sheet != .lastLook(.working) })
        defer { model.leaveSheet() }
        guard model.copyToSend != nil, case .lastLook(let state) = model.sheet else { return false }
        let rows =
          switch state {
          case .ready(let rows), .attention(let rows, _, _): rows
          default: [LookRow]()
          }
        return rows.filter { $0.value.isEmpty }
          == (numbers.map { [.sentence(words.notRead($0, false), needsLook: true)] } ?? [])
      }
      // With nothing blacked out nobody has to look.
      #expect(names(nil))
      let pages = model.packet.pages.map(\.id)
      model.add(.blackout(CGRect(x: 60, y: 700, width: 120, height: 30), text: "Nora Ellis"), to: pages[0])
      #expect(names([2, 4]))
      #expect(names([4], [pages[2], pages[3]]), "by the number it has in the window")
      #expect(names(nil, [pages[0], pages[2]]))
    }
  }
}
