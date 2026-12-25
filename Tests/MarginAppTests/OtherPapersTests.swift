import Foundation
import MarginUI
import Testing

@testable import MarginApp

@Suite("Find private, on short papers from other countries and offices")
struct OtherPapersTests {
  /// What a paper says and which of its words are private, line by line.
  struct Marked {
    var lines: [String] = []
    /// Each marked place, with its kind and what it says.
    var places: [(line: Int, kind: String, text: String)] = []

    init(_ marked: [String]) {
      for (number, line) in marked.enumerated() {
        var plain = ""
        var rest = line[...]
        while let start = rest.firstIndex(of: "{"), let end = rest[start...].firstIndex(of: "}") {
          let inner = rest[rest.index(after: start)..<end]
          let text = String(inner.dropFirst(2))
          plain += rest[..<start] + text
          places.append((number, String(inner.prefix(1)), text))
          rest = rest[rest.index(after: end)...]
        }
        lines.append(plain + rest)
      }
    }
  }

  static let kinds: [String: PrivateKind] = [
    "n": .name, "a": .address, "p": .phone, "e": .email, "t": .tax, "k": .number, "b": .birth,
  ]

  /// Word by word: what is marked and isn't found, what is found as something else, and what is found and isn't marked.
  static func mistakes(in lines: [String]) async throws -> (missed: [String], others: [String], forNothing: [String]) {
    let marked = Marked(lines)
    let reader = try LinesOfText([marked.lines])
    let found = try await reader.details().places(on: reader.pages.map(\.id))
      .filter { $0.beginsOn && $0.kind.isUsuallyPrivate }
    let words = try await reader.words(on: reader.pages[0])
    func kinds(over word: PageWord) -> Set<PrivateKind> {
      Set(
        found.filter { $0.place.areas.contains { $0.contains(CGPoint(x: word.area.midX, y: word.area.midY)) } }
          .map(\.kind))
    }
    var (missed, others, covered): ([String], [String], Set<Int>) = ([], [], [])
    var last: [Int: Int] = [:]
    for place in marked.places {
      let wanted = place.text.split(separator: " ").map(String.init)
      let line = words.indices.filter { words[$0].line == place.line && $0 >= last[place.line] ?? 0 }
      let start = try #require(
        line.first { start in
          wanted.indices.allSatisfy { start + $0 < words.count && words[start + $0].text.contains(wanted[$0]) }
        }, "\(place.text) stands on its line")
      let here = start..<start + wanted.count
      last[place.line] = here.upperBound
      covered.formUnion(here)
      guard let kind = Self.kinds[place.kind] else { continue }
      let open = here.filter { kinds(over: words[$0]).isEmpty }
      if !open.isEmpty { missed.append("\(place.kind): \(place.text), readable \(open.map { words[$0].text })") }
      if open.count < here.count, !here.contains(where: { kinds(over: words[$0]).contains(kind) }) {
        others.append("\(place.kind): \(place.text) as \(here.flatMap { kinds(over: words[$0]).map(\.rawValue) })")
      }
    }
    let forNothing = words.indices.filter { !covered.contains($0) && !kinds(over: words[$0]).isEmpty }
      .map { "\(kinds(over: words[$0]).map(\.rawValue)[0]): \(words[$0].text)" }
    return (missed, others, forNothing)
  }

  /// The papers in `Tests/Papers` are few and long. These say whether what helps there holds for others as well. Each group
  /// was written before the finder had seen it, to find out what it does with papers it doesn't know.
  @Test("Nearly everything private in them is found, and little for nothing")
  func otherPapers() async throws {
    let papers =
      OtherPapers.all + OtherPapers.lists + OtherPapers.more + OtherPapers.last + OtherPapers.everyday
      + OtherPapers.desk + OtherPapers.entries + OtherPapers.check
    var (places, missed, others, forNothing) = (0, 0, 0, 0)
    var said = ""
    for paper in papers {
      let mistakes = try await Self.mistakes(in: paper.lines)
      places += Marked(paper.lines).places.count { Self.kinds[$0.kind] != nil }
      missed += mistakes.missed.count
      others += mistakes.others.count
      forNothing += mistakes.forNothing.count
      let all =
        mistakes.missed.map { "missed " + $0 } + mistakes.others.map { "another kind " + $0 }
        + mistakes.forNothing.map { "for nothing " + $0 }
      if !all.isEmpty { said += "\(paper.name)\n" + all.map { "  \($0)\n" }.joined() }
    }
    print("\n\(places) places on \(papers.count) papers: \(missed) missed, \(others) as another kind, ", terminator: "")
    print("\(forNothing) words for nothing\n\(said)")
    // The Mac's own ear for names isn't the same in every version of macOS, so there is some room.
    #expect(missed <= 28 && others <= 5 && forNothing <= 58, "\(said)")
  }
}
