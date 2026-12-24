import AppKit

// Some parts of the Mac, such as fields for text, keep the pointer from the press until it is let go and ask for each
// movement themselves. They find it where the Mac would have put it.

extension Hand {
  /// Presses, moves along a way and lets go, whatever is under the pointer.
  ///
  /// - Parameters:
  ///   - clicks: 2 for the second press of a double click.
  ///   - pace: Seconds between two reports of the pointer.
  package func track(_ way: [CGPoint], clicks: Int = 1, flags: NSEvent.ModifierFlags = [], pace: Double = 0.012) {
    guard let first = way.first, let last = way.last else { return }
    let window = window
    let app = NSApplication.shared
    let press = event(.leftMouseDown, first, clicks, flags, after: 0.008)
    let moves = way.dropFirst().map { event(.leftMouseDragged, $0, clicks, flags, after: pace) }
    let events = (moves + [event(.leftMouseUp, last, clicks, flags, after: 0.03)]).compactMap(\.self)
    let kinds: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
    while app.nextEvent(matching: kinds, until: .distantPast, inMode: .eventTracking, dequeue: true) != nil {}
    for event in events { app.postEvent(event, atStart: false) }
    if let press { window.sendEvent(press) }
    // What nobody has asked for goes to the window like anything else.
    while let next = app.nextEvent(matching: kinds, until: .distantPast, inMode: .eventTracking, dequeue: true) {
      if next.type == .leftMouseDragged { RunLoop.main.run(until: Date().addingTimeInterval(pace)) }
      window.sendEvent(next)
    }
    settle()
  }

  private func event(
    _ type: NSEvent.EventType, _ place: CGPoint, _ clicks: Int, _ flags: NSEvent.ModifierFlags, after seconds: Double
  ) -> NSEvent? {
    time = max(time, ProcessInfo.processInfo.systemUptime - 1) + seconds
    return NSEvent.mouseEvent(
      with: type, location: CGPoint(x: place.x, y: window.frame.height - place.y), modifierFlags: flags,
      timestamp: time, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks,
      pressure: type == .leftMouseUp ? 0 : 1)
  }
}
