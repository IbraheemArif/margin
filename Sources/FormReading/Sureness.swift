import Foundation

/// What speaks for a blank and what speaks against it, added up.
///
/// Each piece of evidence is a number: 1 makes a blank about three times as likely, -1 about a third as likely.
/// They are kept with their reasons, because a wrong answer is only understood by what led to it.
struct Sureness {
  private(set) var sum: Double
  private(set) var reasons: [(reason: String, weight: Double)]

  init(_ reason: StaticString, _ weight: Double) {
    sum = weight
    reasons = [("\(reason)", weight)]
  }

  mutating func add(_ reason: StaticString, _ weight: Double) {
    guard weight != 0, weight.isFinite else { return }
    sum += weight
    reasons.append(("\(reason)", weight))
  }

  mutating func add(_ other: Sureness) {
    sum += other.sum
    reasons += other.reasons.filter { $0.weight != 0 }
  }

  /// Nothing else counts as much as this.
  mutating func raise(_ reason: StaticString, to least: Double) { add(reason, max(0, least - sum)) }

  /// However much speaks for it, it can't be surer than this.
  mutating func limit(_ reason: StaticString, to most: Double) { add(reason, min(0, most - sum)) }

  /// From 0 to 1. A half means it could be either.
  var share: Double { 1 / (1 + exp(-sum)) }

  var text: String { reasons.map { "\($0.reason) \(String(format: "%+.1f", $0.weight))" }.joined(separator: ", ") }
}
