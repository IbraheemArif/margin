import MarginCore
import MarginUI
import os

/// Says how far a copy is, a few times a second and not before it has taken a while.
final class CopyPace: Sendable {
  private let pages: Int
  /// How much of the whole time each step takes, more or less.
  private let shares: (finding: Double, making: Double)
  private let saidAt = OSAllocatedUnfairLock(initialState: ContinuousClock.now)
  private let say: @Sendable (LookProgress) -> Void

  /// - Parameters:
  ///   - looksFirst: Something is blacked out, and its words have to be found on the pages before the copy is made.
  ///   - say: Never called for a short document, which is finished before that.
  init(_ pages: [Page], looksFirst: Bool, say: @escaping @Sendable (LookProgress) -> Void) {
    self.pages = pages.count
    self.say = say
    let finding = looksFirst ? 0.1 : 0
    // The words in a picture have to be read before it goes into the copy, and that takes longest. Print is quick to
    // copy, and reading it back takes longer.
    shares = (finding, (Export.hasPictures(pages) ? 0.85 : 0.25) * (1 - finding))
  }

  /// - Parameter done: What part of the step is done, from 0 to 1.
  func reached(_ step: LookProgress.Step, _ done: Double) {
    let isDue = saidAt.withLock { last in
      let now = ContinuousClock.now
      guard last.duration(to: now) > .milliseconds(300) else { return false }
      last = now
      return true
    }
    guard isDue else { return }
    let part =
      switch step {
      case .finding: done * shares.finding
      case .making: shares.finding + done * shares.making
      case .reading: shares.finding + shares.making + done * (1 - shares.finding - shares.making)
      }
    say(LookProgress(step, page: Int((done * Double(pages)).rounded()), of: pages, part: part))
  }
}
