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
    // It may still be on its way to where it stays.
    settle(0.4)
    guard let button = frame(of: name) ?? place else { return false }
    click(CGPoint(x: button.midX, y: button.midY))
    return true
  }

  /// Where a button is in the window, from its top left.
  public func frame(of name: String) -> CGRect? {
    Self.frame(of: name, in: window)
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
    func ask(_ name: String) -> Any? {
      let question = NSSelectorFromString(name)
      return object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
    }
    if (object as? NSView)?.isHidden == true { return nil }
    if ask("accessibilityRole") as? String == NSAccessibility.Role.button.rawValue,
      ask("accessibilityLabel") as? String == name
    {
      return object
    }
    for child in ask("accessibilityChildren") as? [NSObject] ?? [] {
      if let found = button(name, in: child) { return found }
    }
    return nil
  }
}
