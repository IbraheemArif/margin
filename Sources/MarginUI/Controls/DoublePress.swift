import AppKit

/// Knows the second press of a double click, which is never meant as one of its own: it doesn't put down what the first
/// one picked up, and doesn't close what the first one opened.
@MainActor
public final class DoublePress {
  private var last: TimeInterval
  private var thing: AnyHashable?
  private let clicks: @MainActor () -> Int?
  private let time: @MainActor () -> TimeInterval

  /// Made when something opens, because it may have been a press that opened it.
  public convenience init() {
    self.init { DoublePress.clicksOfTheMouse }
  }

  /// - Parameters:
  ///   - time: In seconds, from any beginning.
  ///   - clicks: How many clicks in a row macOS counts with this press, or nil if it comes from elsewhere.
  init(
    time: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
    clicks: @escaping @MainActor () -> Int?
  ) {
    self.time = time
    self.clicks = clicks
    last = time()
  }

  /// Asked with every press, and says whether it only is the second half of the one before.
  public func isSecond(on thing: AnyHashable? = nil) -> Bool {
    isIgnored(on: thing) { $0 == thing }
  }

  /// The same where a press makes room for the next thing, which then lies under the pointer: whether this one is the
  /// second half of a press on something else.
  public func isLeftOver(on thing: AnyHashable) -> Bool {
    isIgnored(on: thing) { $0 != nil && $0 != thing }
  }

  private func isIgnored(on thing: AnyHashable?, after isBefore: (AnyHashable?) -> Bool) -> Bool {
    let now = time()
    let isIgnored = isBefore(self.thing) && isSecondHalf(after: now - last)
    (last, self.thing) = (isIgnored ? 0 : now, thing)
    return isIgnored
  }

  /// macOS counts the clicks of a mouse. It knows how fast someone double-clicks, and that two quick clicks in different
  /// places are two. A press can also come from the keyboard or from VoiceOver, where only the time can tell.
  private func isSecondHalf(after seconds: TimeInterval) -> Bool {
    guard let clicks = clicks() else { return seconds < NSEvent.doubleClickInterval }
    // The second one may be held for a while before it is let go of and counts.
    return clicks.isMultiple(of: 2) && seconds < 4 * NSEvent.doubleClickInterval
  }

  private static var clicksOfTheMouse: Int? {
    guard let event = NSApp?.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type) else { return nil }
    return event.clickCount
  }
}
