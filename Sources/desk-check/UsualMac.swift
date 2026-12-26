import AppKit
import ObjectiveC

/// Pictures for the website look the same whichever Mac draws them: two pixels to a point, and nothing changed in the
/// system's settings for seeing. Scroll bars are there only while somebody scrolls.
@MainActor
enum UsualMac {
  /// How many pixels a point has, for windows that are made from now on.
  ///
  /// Everything in a window is drawn as finely as the window says. On a screen with one pixel to a point its words would
  /// be drawn coarsely and then made larger. So every window and screen of this tool says this.
  nonisolated(unsafe) static var pixels: CGFloat = 2

  static func use() {
    let pixels: @convention(block) (AnyObject) -> CGFloat = { _ in UsualMac.pixels }
    for kind in [NSWindow.self, NSScreen.self] as [AnyClass] {
      answer(#selector(getter: NSWindow.backingScaleFactor), of: kind, with: pixels)
    }
    let overlay: @convention(block) (AnyObject) -> Int = { _ in NSScroller.Style.overlay.rawValue }
    if let own = object_getClass(NSScroller.self) {
      answer(#selector(getter: NSScroller.preferredScrollerStyle), of: own, with: overlay)
    }
    let no: @convention(block) (AnyObject) -> Bool = { _ in false }
    for setting in [
      #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceTransparency),
      #selector(getter: NSWorkspace.accessibilityDisplayShouldIncreaseContrast),
      #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceMotion),
    ] {
      answer(setting, of: NSWorkspace.self, with: no)
    }
  }

  private static func answer(_ question: Selector, of kind: AnyClass, with block: Any) {
    guard let method = class_getInstanceMethod(kind, question) else { return }
    method_setImplementation(method, imp_implementationWithBlock(block))
  }
}
