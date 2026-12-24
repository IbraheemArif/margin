import AppKit

/// Knows the second press of a double click, which is never meant as one of its own: it doesn't put down what the first
/// one picked up, and doesn't close what the first one opened.
///
/// Only the mouse makes double clicks, and only macOS knows which clicks are one. A key or VoiceOver means every press,
/// however soon it comes after the last one.
@MainActor
public final class DoublePress {
  /// Of the click that a window is handing to what lies under the pointer, how many macOS has counted in a row.
  private static var clicksHandedOn: Int?

  private var last: TimeInterval
  private var thing: AnyHashable?
  private let clicks: @MainActor () -> Int?
  private let time: @MainActor () -> TimeInterval

  /// Made when something opens, because it may have been a press that opened it.
  public convenience init() {
    self.init { DoublePress.clicksHandedOn }
  }

  /// - Parameters:
  ///   - time: In seconds, from any beginning.
  ///   - clicks: How many clicks in a row macOS counts with this press, or nil if it doesn't come from the mouse.
  init(
    time: @escaping @MainActor () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
    clicks: @escaping @MainActor () -> Int?
  ) {
    self.time = time
    self.clicks = clicks
    last = time()
  }

  /// A window hands on an event. Whatever is pressed meanwhile was pressed with it, and nothing else was.
  public static func handing(on event: NSEvent, _ work: () -> Void) {
    let before = clicksHandedOn
    defer { clicksHandedOn = before }
    clicksHandedOn = [.leftMouseDown, .leftMouseUp].contains(event.type) ? event.clickCount : nil
    work()
  }

  /// Asked with every press, and says whether it only is the second half of the one before.
  public func isSecond(on thing: AnyHashable? = nil) -> Bool {
    isIgnored(on: thing) { $0 == thing }
  }

  /// The same where a press makes room for the next thing, which then lies under the pointer: whether this one is the
  /// second half of a press on something else. Clicks in two places are never counted as one, so that something else can
  /// only have been in this very place.
  public func isLeftOver(on thing: AnyHashable) -> Bool {
    isIgnored(on: thing) { $0 != nil && $0 != thing }
  }

  private func isIgnored(on thing: AnyHashable?, after isBefore: (AnyHashable?) -> Bool) -> Bool {
    let now = time()
    let isIgnored = isBefore(self.thing) && isSecondHalf(after: now - last)
    (last, self.thing) = (isIgnored ? 0 : now, thing)
    return isIgnored
  }

  private func isSecondHalf(after seconds: TimeInterval) -> Bool {
    // The second one may be held for a while before it is let go of and counts.
    clicks()?.isMultiple(of: 2) == true && seconds < 4 * NSEvent.doubleClickInterval
  }
}
