import AppKit

// Finding what a person sees by its name, the way VoiceOver does.

extension Hand {
  /// Clicks the button with this name. Returns false if there is none.
  @discardableResult
  public func press(_ name: String) -> Bool {
    var place: CGRect?
    wait(2) {
      place = frame(of: name)
      return place != nil
    }
    // It may still be on its way to where it stays. And macOS counts the clicks only of a real mouse: of these the app
    // knows no more than the time, and takes a quick one on something else for the second half of a double click.
    settle(max(0.4, clicked + NSEvent.doubleClickInterval * 1.1 - ProcessInfo.processInfo.systemUptime))
    guard let button = frame(of: name) ?? place else { return false }
    click(CGPoint(x: button.midX, y: button.midY))
    return true
  }

  /// Presses the button with this name the way VoiceOver does, at once. Returns false if there is none.
  @discardableResult
  package func pressUnseen(_ name: String) -> Bool {
    let press = NSSelectorFromString("accessibilityPerformPress")
    guard frame(of: name) != nil, let content = window.contentView, let button = Self.button(name, in: content),
      button.responds(to: press)
    else { return false }
    typealias Press = @convention(c) (NSObject, Selector) -> Bool
    return unsafeBitCast(button.method(for: press), to: Press.self)(button, press)
  }

  /// Does one of the other things that VoiceOver offers for a button. Returns false if there is none.
  @discardableResult
  package func perform(_ action: String, on name: String) -> Bool {
    guard frame(of: name) != nil, let content = window.contentView,
      let button = Self.button(name, in: content)
    else { return false }
    let actions = button.value(forKey: "accessibilityCustomActions") as? [NSAccessibilityCustomAction]
    guard let found = actions?.first(where: { $0.name == action }) else { return false }
    if let handler = found.handler {
      _ = handler()
    } else if let target = found.target as? NSObject, let selector = found.selector {
      _ = target.perform(selector, with: found)
    }
    settle()
    return true
  }

  /// Where one writes on the signature pad, from the top left of the window. Nil while it isn't open.
  public var pad: CGRect? {
    func canvas(in view: NSView) -> NSView? {
      String(describing: Swift.type(of: view)) == "SignatureCanvasView"
        ? view : view.subviews.lazy.compactMap(canvas).first
    }
    guard let content = window.contentView, let view = canvas(in: content) else { return nil }
    let frame = view.convert(view.bounds, to: nil)
    return CGRect(x: frame.minX, y: window.frame.height - frame.maxY, width: frame.width, height: frame.height)
  }

  /// Writes a name on the pad, which is open, and doesn't keep it.
  public func write(_ strokes: [[CGPoint]] = Writing.name()) {
    guard wait(until: { pad != nil }) else { return }
    settle(0.4)
    guard let pad else { return }
    for line in strokes {
      drag(line.map { CGPoint(x: pad.minX + $0.x, y: pad.minY + $0.y) }, pace: 0.014)
    }
    settle(0.3)
  }

  /// Where a button, or a box to tick, is in the window, from its top left.
  public func frame(of name: String) -> CGRect? {
    Self.frame(of: name, in: window)
  }

  /// All buttons with this name that can be seen, wherever they are.
  package func frames(of name: String) -> [CGRect] {
    _ = frame(of: name)
    guard let content = window.contentView else { return [] }
    return Self.buttons(name, in: content).compactMap { Self.frame(of: $0, in: window) }
  }

  /// The same for a button in the margin. The bars over the pages have some with the same words.
  @discardableResult
  package func pressInMargin(_ name: String) -> Bool {
    func place() -> CGRect? {
      _ = frame(of: name)
      guard let content = window.contentView else { return nil }
      return Self.buttons(name, in: content).compactMap { Self.frame(of: $0, in: window) }
        .filter { $0.minY > Self.underTheBars }.max { $0.minX < $1.minX }
    }
    wait(2) { place() != nil }
    settle(max(0.4, clicked + NSEvent.doubleClickInterval * 1.1 - ProcessInfo.processInfo.systemUptime))
    guard let button = place() else { return false }
    click(CGPoint(x: button.midX, y: button.midY))
    return true
  }

  /// The same for a button in one of the bars over the pages, also if the margin has one with the same words.
  package func frameInBars(of name: String) -> CGRect? {
    _ = frame(of: name)
    guard let content = window.contentView else { return nil }
    return Self.buttons(name, in: content).compactMap { Self.frame(of: $0, in: window) }
      .first { $0.minY < Self.underTheBars }
  }

  /// The same for any window of the app.
  package static func frame(of name: String, in window: NSWindow) -> CGRect? {
    // SwiftUI only tells a window's content to assistive apps once one of them has asked.
    if NSApplication.shared.value(forKey: "accessibilityEnhancedUserInterface") as? Bool != true {
      NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
      RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }
    guard let content = window.contentView, let button = button(name, in: content) else {
      return nil
    }
    return frame(of: button, in: window)
  }

  private static let underTheBars: CGFloat = 96

  private static func frame(of button: NSObject, in window: NSWindow) -> CGRect? {
    guard let frame = (button.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue,
      !frame.isEmpty
    else { return nil }
    let here = window.convertFromScreen(frame)
    return CGRect(
      x: here.minX, y: window.frame.height - here.maxY, width: here.width, height: here.height)
  }

  /// SwiftUI's elements answer these messages without saying so in their type, so they are asked by
  /// name.
  private static func button(_ name: String, in object: NSObject) -> NSObject? {
    buttons(name, in: object, isOneEnough: true).first
  }

  private static func buttons(_ name: String, in object: NSObject, isOneEnough: Bool = false) -> [NSObject] {
    func ask(_ name: String) -> Any? {
      let question = NSSelectorFromString(name)
      return object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
    }
    if (object as? NSView)?.isHidden == true { return [] }
    let roles: [NSAccessibility.Role] = [.button, .checkBox]
    if let role = ask("accessibilityRole") as? String, roles.contains(where: { $0.rawValue == role }),
      ask("accessibilityLabel") as? String == name
    {
      return [object]
    }
    var found: [NSObject] = []
    for child in ask("accessibilityChildren") as? [NSObject] ?? [] {
      found += buttons(name, in: child, isOneEnough: isOneEnough)
      if isOneEnough, !found.isEmpty { break }
    }
    return found
  }
}
