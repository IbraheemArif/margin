import AppKit
import MarginApp

/// Files that are held over the window, as if they came from Finder. macOS has no public way to make
/// a drag without a hand, so this says what such a drag would say.
@MainActor
final class HeldFiles: NSObject, @preconcurrency NSDraggingInfo {
  let draggingPasteboard: NSPasteboard
  var draggingLocation = NSPoint.zero
  private weak var window: NSWindow?

  init(_ files: [URL], over window: NSWindow) {
    self.window = window
    draggingPasteboard = NSPasteboard.withUniqueName()
    draggingPasteboard.clearContents()
    draggingPasteboard.writeObjects(files as [NSURL])
  }

  var draggingDestinationWindow: NSWindow? { window }
  var draggingSourceOperationMask: NSDragOperation { [.copy, .generic] }
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  var draggingSource: Any? { nil }
  var draggingSequenceNumber: Int { 1 }
  var draggingFormation = NSDraggingFormation.default
  var animatesToDestination = false
  var numberOfValidItemsForDrop = 1
  var springLoadingHighlight: NSSpringLoadingHighlight { .none }

  func slideDraggedImage(to screenPoint: NSPoint) {}
  func resetSpringLoading() {}
  func enumerateDraggingItems(
    options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
    searchOptions: [NSPasteboard.ReadingOptionKey: Any],
    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
  ) {}
}

extension Hand {
  /// Holds files over a place in the window, and lets them go there if `drops` is true. Returns
  /// whether whatever is there would take them.
  @discardableResult
  public func hold(_ files: [URL], over place: CGPoint, drops: Bool = false) -> Bool {
    let held = HeldFiles(files, over: window)
    held.draggingLocation = NSPoint(x: place.x, y: window.frame.height - place.y)
    defer { held.draggingPasteboard.releaseGlobally() }
    // As macOS does, the innermost view that takes files is asked.
    var view = window.contentView?.superview?.hitTest(held.draggingLocation)
    while let here = view, here.registeredDraggedTypes.isEmpty { view = here.superview }
    guard let view, view.draggingEntered(held) == .copy, view.draggingUpdated(held) == .copy else {
      return false
    }
    settle()
    return !drops || view.prepareForDragOperation(held) && view.performDragOperation(held)
  }
}
