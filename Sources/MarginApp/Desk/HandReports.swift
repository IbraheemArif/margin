import CoreGraphics
import Foundation

/// What a hand that leads the size of the pages has said lately, and what it means between two of its reports.
///
/// A trackpad knows nothing of the screen. Whoever shows the newest report in each picture goes two steps in one of them
/// and none in the next, and the eye sees that at once. So the hand is read a little in the past, where there is a report
/// before and one after, and between the two it goes straight on. Beyond the newest one nothing is guessed: a hand that
/// stops would be overtaken and brought back.
struct HandReports {
  /// How large the pages are meant to be, and where the hand is, from the top left of what is seen.
  struct Said: Equatable {
    var size: CGFloat
    var place: CGPoint
  }

  private struct Report {
    var time: TimeInterval
    var said: Said
  }

  /// The one before what was read last, and all that came after it.
  private var reports: [Report] = []
  /// Nothing goes back to what was shown already, also if the delay grows.
  private var readAt = -TimeInterval.infinity
  /// How far in the past the hand is read. Another hand on the same trackpad begins with what this one has learned.
  private(set) var delay: TimeInterval = 0.011
  /// What lies between two reports while the fingers move.
  private var usualGap: TimeInterval = 0.008

  /// The trackpad of a MacBook reports every 8 ms. Nobody notices so little, and more than the most would be felt as
  /// paper that hangs back.
  static let least: TimeInterval = 0.008
  static let most: TimeInterval = 0.018
  /// Longer than this without a report the fingers have rested, and that says nothing about how often they report.
  static let rest: TimeInterval = 0.035

  /// What the hand said last.
  var newest: Said? { reports.last?.said }

  /// A hand begins, at a size that is seen already.
  mutating func begin(_ said: Said, at time: TimeInterval) {
    reports = [Report(time: time, said: said)]
    readAt = -.infinity
  }

  mutating func forget() { reports = [] }

  /// - Parameters:
  ///   - time: When the trackpad made the report.
  ///   - heard: When it was heard here, on the same clock. Some come later than others.
  mutating func add(_ said: Said, at time: TimeInterval, heard: TimeInterval) {
    guard let last = reports.last else { return begin(said, at: time) }
    let time = min(time, heard)
    // Two at the same time, or one that says it is older than the last: what it says still counts.
    guard time > last.time else {
      reports[reports.count - 1].said = said
      return
    }
    let gap = time - last.time
    if gap <= Self.rest {
      learn(gap, age: heard - last.time)
    } else {
      // The fingers rested, and went on just now. They didn't creep there all the while.
      reports.append(Report(time: time - usualGap, said: last.said))
    }
    reports.append(Report(time: time, said: said))
  }

  /// The delay follows how old the newest report was when the next one came, because until then there was nothing after
  /// it. It grows soon and shrinks slowly, and so little with each report that nobody sees the paper hurry or wait.
  private mutating func learn(_ gap: TimeInterval, age: TimeInterval) {
    usualGap += (gap - usualGap) * 0.1
    // The app was busy. That isn't the trackpad's way.
    guard age <= Self.rest else { return }
    let needed = min(max(age, Self.least), Self.most)
    delay += min(max(needed - delay, -0.000_02), 0.000_25)
  }

  /// What the hand meant a little before a picture of the screen. Nil if it said nothing yet.
  mutating func read(at time: TimeInterval) -> Said? {
    readAt = max(time - delay, readAt)
    while reports.count > 1, reports[1].time <= readAt { reports.removeFirst() }
    guard let before = reports.first else { return nil }
    guard reports.count > 1, readAt > before.time else { return before.said }
    let after = reports[1]
    return before.said.on(CGFloat((readAt - before.time) / (after.time - before.time)), to: after.said)
  }
}

extension HandReports.Said {
  /// A share of the way to another one. Twice as large is as far from here as half as large.
  fileprivate func on(_ share: CGFloat, to next: Self) -> Self {
    Self(
      size: size == next.size ? size : size * pow(next.size / size, share),
      place: CGPoint(
        x: place.x + (next.place.x - place.x) * share, y: place.y + (next.place.y - place.y) * share))
  }
}
