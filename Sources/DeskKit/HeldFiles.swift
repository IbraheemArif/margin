import AppKit
import MarginApp

/// Files that are held over the window, as if they came from Finder. macOS has no public way to make
/// a drag without a hand, so this says what such a drag would say.
@MainActor
final class HeldFiles: NSObject, @preconcurrency NSDraggingInfo {
  let draggingPasteboard: NSPasteboard
  var draggingLocation = NSPoint.zero
  private weak var window: NSWindow?

  /// - Parameter source: What the drag began on, if that was in this app.
  init(_ files: [any NSPasteboardWriting], from source: Any? = nil, over window: NSWindow) {
    (self.window, draggingSource) = (window, source)
    draggingPasteboard = NSPasteboard.withUniqueName()
    draggingPasteboard.clearContents()
    draggingPasteboard.writeObjects(files)
  }

  var draggingDestinationWindow: NSWindow? { window }
  var draggingSourceOperationMask: NSDragOperation { [.copy, .generic] }
  var draggedImageLocation: NSPoint { draggingLocation }
  var draggedImage: NSImage? { nil }
  let draggingSource: Any?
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
    hold(HeldFiles(files as [NSURL], over: window), over: place, drops: drops)
  }

  /// The same for words, from this app or from another one.
  @discardableResult
  package func hold(words: String, isFromHere: Bool, over place: CGPoint, drops: Bool = false) -> Bool {
    hold(HeldFiles([words as NSString], from: isFromHere ? window : nil, over: window), over: place, drops: drops)
  }

  private func hold(_ held: HeldFiles, over place: CGPoint, drops: Bool) -> Bool {
    held.draggingLocation = NSPoint(x: place.x, y: window.frame.height - place.y)
    defer { held.draggingPasteboard.releaseGlobally() }
    // As macOS does, the innermost view that takes files is asked.
    let hit = window.contentView?.superview?.hitTest(held.draggingLocation)
    var view = hit
    while let here = view, here.registeredDraggedTypes.isEmpty { view = here.superview }
    // SwiftUI has a view of its own for it, which no press ever finds.
    if view == nil, let hit { view = Self.taker(at: held.draggingLocation, in: hit) }
    guard let view, view.draggingEntered(held) == .copy, view.draggingUpdated(held) == .copy else {
      return false
    }
    settle()
    return !drops || view.prepareForDragOperation(held) && view.performDragOperation(held)
  }

  /// The innermost view inside of another one that files can be dropped on.
  private static func taker(at place: NSPoint, in view: NSView) -> NSView? {
    guard !view.isHidden, view.convert(view.bounds, to: nil).contains(place) else { return nil }
    for part in view.subviews.reversed() { if let found = taker(at: place, in: part) { return found } }
    return view.registeredDraggedTypes.isEmpty ? nil : view
  }
}
