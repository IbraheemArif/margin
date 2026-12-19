import AppKit

/// Knows the second press of a double click, which is never meant as one of its own: it doesn't put down what the first
/// one picked up, and doesn't close what the first one opened.
@MainActor
public final class DoublePress {
  private var last = ProcessInfo.processInfo.systemUptime
  private var thing: AnyHashable?

  /// Made when something opens, because it may have been a press that opened it.
  public init() {}

  /// Asked with every press, and says whether it only is the second half of the one before.
  ///
  /// The time between them decides. A press can also come from the keyboard or from VoiceOver, and their events don't
  /// count clicks.
  public func isSecond(on thing: AnyHashable? = nil) -> Bool {
    let now = ProcessInfo.processInfo.systemUptime
    let isSecond = thing == self.thing && now - last < NSEvent.doubleClickInterval
    (last, self.thing) = (isSecond ? 0 : now, thing)
    return isSecond
  }

  /// The same where a press makes room for the next thing, which then lies under the pointer: whether this one is the
  /// second half of a press on something else.
  public func isLeftOver(on thing: AnyHashable) -> Bool {
    let now = ProcessInfo.processInfo.systemUptime
    let isLeftOver = self.thing.map { $0 != thing } == true && now - last < NSEvent.doubleClickInterval
    (last, self.thing) = (isLeftOver ? 0 : now, thing)
    return isLeftOver
  }
}
