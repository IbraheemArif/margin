import CoreGraphics
import Foundation
import os
import Testing

@testable import MarginApp
@testable import MarginCore

/// A drag is worked out at every move of the hand, on the main thread. If that had no end the window would hang for good.
@Suite("A drag comes to an end")
struct DragEndsTests {
  static func word(
    _ text: String, _ area: CGRect, letters: CGRect?, line: Int
  ) -> PageWord {
    var word = PageWord(text, in: area, line: line)
    word.letters = letters
    return word
  }

  /// Off the main thread, because what never ends can't be stopped. Nil if it takes longer than it ever may.
  static func black(
    from first: Int, to last: Int, among words: [PageWord], within seconds: Double = 5
  ) async -> [CGRect]? {
    await withCheckedContinuation { done in
      let isSaid = OSAllocatedUnfairLock(initialState: false)
      @Sendable func say(_ black: [CGRect]?) {
        let isFirst = isSaid.withLock { said in
          defer { said = true }
          return !said
        }
        if isFirst { done.resume(returning: black) }
      }
      Thread.detachNewThread {
        func middle(_ word: Int) -> CGPoint { CGPoint(x: words[word].area.midX, y: words[word].area.midY) }
        say(CoveringDrag(from: first, on: middle(first), among: words)?.black(to: middle(last)) ?? [])
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { say(nil) }
    }
  }

  @Test("Where the black over small print cuts a large word that has only room for its letters")
  func largeWordBetween() async {
    // *summer* is large, has only low letters, and reaches into the line above it. The black over it can't be higher than these, because of what
    // stands right under it, and so it never covers all that the file calls the height of the word.
    let words = [
      Self.word(
        "Whitlock", CGRect(x: 72, y: 716, width: 100, height: 12),
        letters: CGRect(x: 72, y: 718, width: 100, height: 9), line: 0),
      Self.word(
        "Ellis", CGRect(x: 72, y: 700, width: 100, height: 12), letters: CGRect(x: 72, y: 702, width: 100, height: 9),
        line: 1),
      Self.word(
        "summer", CGRect(x: 72, y: 680, width: 120, height: 33),
        letters: CGRect(x: 72, y: 688, width: 120, height: 17.5), line: 2),
      Self.word(
        "lease", CGRect(x: 80, y: 668, width: 50, height: 12), letters: CGRect(x: 80, y: 670.5, width: 50, height: 9),
        line: 3),
    ]
    let black = await Self.black(from: 0, to: 1, among: words)
    #expect(black != nil, "it goes on and on")
    #expect(black?.contains { $0.contains(CGRect(x: 72, y: 702, width: 100, height: 9)) } == true)
  }

  @Test(
    "The end of a typed answer on the next line is covered whole, also where the black over the print beside it is low")
  func restOfAnAnswer() async throws {
    // The print beside the end of the answer has another line right under it, so its black ends early there.
    var typed = PageWord("Whitlock-Ellis", in: CGRect(x: 72, y: 700, width: 100, height: 12), line: 0, isTyped: true)
    let rest = CGRect(x: 120, y: 678, width: 60, height: 14)
    typed.more = [rest]
    let words = [
      typed,
      Self.word(
        "Tenant", CGRect(x: 72, y: 678, width: 44, height: 14), letters: CGRect(x: 72, y: 683, width: 44, height: 7),
        line: 1),
      Self.word(
        "Landlord", CGRect(x: 72, y: 669, width: 52, height: 14), letters: CGRect(x: 72, y: 672, width: 52, height: 9),
        line: 2),
    ]
    let black = try #require(await Self.black(from: 0, to: 1, among: words))
    #expect(black.contains { $0.contains(rest) }, "\(black)")
  }
}
