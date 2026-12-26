import Foundation

/// Page numbers as people type them, such as *1-3, 7-9*, and what is meant by them.
public struct PickedNumbers: Equatable, Sendable {
  public enum Problem: Equatable, Sendable {
    /// A part that isn't a number, nor two with a dash between them.
    case unreadable(String)
    /// A number that no page has, as it was typed.
    case missing(String)
  }

  /// The pages that are meant and are there, also if something else couldn't be understood.
  public let numbers: Set<Int>
  /// The first thing that is wrong with it.
  public let problem: Problem?

  /// - Parameters:
  ///   - count: How many pages there are. They are counted from 1.
  ///   - leftOut: Pages that go nowhere unless somebody means them. Neither *all* nor a row takes them along, only their
  ///     own number.
  ///   - all: The word for all of them.
  public init(_ text: String, of count: Int, leftOut: Set<Int>, all: String = "all") {
    var numbers: Set<Int> = []
    var problem: Problem?
    for part in Self.parts(of: text) {
      if part.lowercased() == all.lowercased() {
        numbers.formUnion(Set(1..<count + 1).subtracting(leftOut))
        continue
      }
      let ends = part.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
      guard ends.count < 3, ends.contains(where: { !$0.isEmpty }), ends.allSatisfy({ $0.allSatisfy(\.isWholeNumber) })
      else {
        problem = problem ?? .unreadable(part)
        continue
      }
      // Without an end it goes as far as there are pages.
      let first = ends[0].isEmpty ? 1 : Self.number(ends[0])
      let last = ends.count == 1 ? first : ends[1].isEmpty ? max(count, first) : Self.number(ends[1])
      let (from, to) = (min(first, last), max(first, last))
      if from < 1 || to > count {
        let wrong = ends.first { !$0.isEmpty && !(1...max(count, 1)).contains(Self.number($0)) }
        problem = problem ?? .missing(wrong ?? part)
      }
      guard max(from, 1) <= min(to, count) else { continue }
      let row = max(from, 1)...min(to, count)
      let own = ends.compactMap { $0.isEmpty ? nil : Self.number($0) }.filter(row.contains)
      numbers.formUnion(row.filter { !leftOut.contains($0) } + own)
    }
    (self.numbers, self.problem) = (numbers, problem)
  }

  /// What stands between commas or spaces. A dash holds together what lies at both sides of it.
  private static func parts(of text: String) -> [String] {
    let dashes: Set<Character> = ["-", "–", "—", "−", "‐", "‑", "‒"]
    let plain = String(text.map { dashes.contains($0) ? "-" : $0 })
      .replacing(/\s*-\s*/, with: "-")
    return plain.split { $0.isWhitespace || $0 == "," || $0 == ";" }.map(String.init)
  }

  /// In whatever digits it is written. One that is too long for a number is no page either.
  private static func number(_ digits: String) -> Int {
    Int(digits.compactMap(\.wholeNumberValue).map(String.init).joined()) ?? .max
  }

  /// Writes pages as short as it goes: *1-3, 7*.
  ///
  /// - Parameter leftOut: They are never in the middle of a row, so that it means the same when it is read again. For a
  ///   text that nobody reads again, such as a name, there are none.
  public static func text(of numbers: some Collection<Int>, leftOut: Set<Int> = [], dash: String = "-") -> String {
    rows(of: numbers, leftOut: leftOut).map {
      $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)\(dash)\($0.upperBound)"
    }
    .joined(separator: ", ")
  }

  /// Pages that follow one another, as one.
  static func rows(of numbers: some Collection<Int>, leftOut: Set<Int> = []) -> [ClosedRange<Int>] {
    numbers.sorted().reduce(into: []) { rows, number in
      if let last = rows.last, number <= last.upperBound + 1, last.count == 1 || !leftOut.contains(last.upperBound) {
        rows[rows.count - 1] = last.lowerBound...number
      } else {
        rows.append(number...number)
      }
    }
  }
}
