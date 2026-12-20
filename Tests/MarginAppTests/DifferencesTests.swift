import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// Two versions of a document, also when they have little in common.
@Suite("Differences")
struct DifferencesTests {
  /// Says what stands on pages that are made up. Ten words make a line.
  private struct Reader: PageReading {
    var texts: [Page.ID: [String]]

    func words(on page: Page) async throws -> [PageWord] {
      (texts[page.id] ?? []).enumerated().map { number, word in
        let (line, place) = number.quotientAndRemainder(dividingBy: 10)
        return PageWord(
          word, in: CGRect(x: 50 + place * 50, y: 780 - line * 14, width: 45, height: 11), line: line)
      }
    }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
    func places(sameAs text: String, in pages: [Page]) async throws -> [FoundPlace] { [] }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { text }
    var canStraighten: Bool { false }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }
  }

  private func texts(_ old: [String], _ new: [String]) throws -> (old: [Page], new: [Page], reader: Reader) {
    var reader = Reader(texts: [:])
    func pages(_ words: [String]) throws -> [Page] {
      let count = (words.count + 499) / 500
      let file = try SourceFile(contents: Papers.report(max(count, 1)), from: URL(filePath: "/nowhere/Text.pdf"))
      let pages = Packet(file).pages
      for (number, page) in pages.enumerated() {
        reader.texts[page.id] = Array(words[min(number * 500, words.count)..<min((number + 1) * 500, words.count)])
      }
      return pages
    }
    return (try pages(old), try pages(new), reader)
  }

  private func random(_ count: Int, outOf words: Int, seed: UInt64) -> [Int] {
    var seed = seed
    return (0..<count).map { _ in
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((seed >> 33) % UInt64(words))
    }
  }

  @Test("The steps are looked for only if there aren't too many")
  func limit() throws {
    for seed in 1...300 as ClosedRange<UInt64> {
      let old = random(Int(seed % 41), outOf: Int(seed % 7) + 1, seed: seed)
      let new = random(Int(seed % 37), outOf: Int(seed % 7) + 1, seed: seed + 1_000)
      let count = new.difference(from: old).count
      let steps = try #require(try Differences.steps(from: old, to: new, atMost: count))
      #expect(steps.gone.count + steps.added.count == count)
      let rest = old.indices.filter { !steps.gone.contains($0) }.map { old[$0] }
      #expect(rest == new.indices.filter { !steps.added.contains($0) }.map { new[$0] })
      if count > 0 { #expect(try Differences.steps(from: old, to: new, atMost: count - 1) == nil) }
    }
  }

  @Test("Two long texts that have nothing to do with each other are compared in pieces")
  func unrelated() async throws {
    let (old, new, reader) = try texts(
      random(8_000, outOf: 3_000, seed: 1).map { "word\($0)" },
      random(8_000, outOf: 3_000, seed: 2).map { "word\($0)" })
    let found = try await Differences.between(old, and: new, with: reader)
    #expect(found.count > 10)
    // Both are as long, so as many words are gone as there are new ones.
    func count(_ texts: [String]) -> Int { texts.reduce(0) { $0 + $1.split(separator: " ").count } }
    #expect(count(found.map(\.before)) == count(found.map(\.after)))
  }

  @Test("It can be stopped while it compares")
  func stopping() async throws {
    let (old, new) = (random(30_000, outOf: 3_000, seed: 1), random(30_000, outOf: 3_000, seed: 2))
    let task = Task.detached { try Differences.steps(from: old, to: new, atMost: 60_000) }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    let start = ContinuousClock.now
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(ContinuousClock.now - start < .seconds(1))
  }

  @Test("Where too much is new to look word by word, what is the same around it is still the same")
  func muchIsNew() async throws {
    let same = (0..<4_000).map { "same\($0)" }
    var changed = same
    changed[25] = "other"
    changed[3_995] = "another"
    let added = (0..<7_000).map { "new\($0)" }
    let (old, new, reader) = try texts(same, changed[..<2_000] + added + changed[2_000...])
    let found = try await Differences.between(old, and: new, with: reader)
    #expect(found.first?.before == "same25" && found.first?.after == "other")
    #expect(found.last?.before == "same3995" && found.last?.after == "another")
    #expect(found.count == 3)
  }
}
