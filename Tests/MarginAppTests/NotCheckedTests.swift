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
  @Test("Where something is blacked out, a page that couldn't be read is said, and isn't taken for one without words")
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
      @MainActor func look(_ pages: [Page.ID]? = nil) -> LookState? {
        model.send(aim: .save, only: pages)
        #expect(hand.wait(20) { model.sheet != .lastLook(.working) })
        defer { model.leaveSheet() }
        if case .lastLook(let state) = model.sheet { return state }
        return nil
      }
      @MainActor func says(_ state: LookState?) -> String? {
        if case .failed(let message, _) = state { message } else { nil }
      }
      // With nothing blacked out nobody has to look.
      #expect(says(look()) == nil)
      let pages = model.packet.pages.map(\.id)
      model.add(.blackout(CGRect(x: 60, y: 700, width: 120, height: 30), text: "Nora Ellis"), to: pages[0])
      let words = Words.current.look
      #expect(says(look()) == words.notChecked([2, 4]))
      #expect(says(look([pages[2], pages[3]])) == words.notChecked([4]), "by the number it has in the window")
      #expect(says(look([pages[0], pages[2]])) == nil)
    }
  }
}
