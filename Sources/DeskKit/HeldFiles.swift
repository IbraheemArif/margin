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

  /// Takes files away again that were held over a place.
  package func takeAway(_ files: [URL], from place: CGPoint) {
    let held = HeldFiles(files as [NSURL], over: window)
    defer { held.draggingPasteboard.releaseGlobally() }
    held.draggingLocation = NSPoint(x: place.x, y: window.frame.height - place.y)
    receiver(at: held.draggingLocation)?.draggingExited(held)
  }

  /// As macOS does, the front one of the views that take files is asked. It needn't be the one that takes clicks:
  /// SwiftUI has a view of its own for this.
  private func receiver(at point: NSPoint) -> NSView? {
    func front(in view: NSView) -> NSView? {
      guard !view.isHidden, view.visibleRect.contains(view.convert(point, from: nil)) else { return nil }
      return view.subviews.reversed().lazy.compactMap(front).first ?? (view.registeredDraggedTypes.isEmpty ? nil : view)
    }
    return window.contentView.flatMap(front)
  }

  /// The same for words, from this app or from another one.
  @discardableResult
  package func hold(words: String, isFromHere: Bool, over place: CGPoint, drops: Bool = false) -> Bool {
    hold(HeldFiles([words as NSString], from: isFromHere ? window : nil, over: window), over: place, drops: drops)
  }

  private func hold(_ held: HeldFiles, over place: CGPoint, drops: Bool) -> Bool {
    held.draggingLocation = NSPoint(x: place.x, y: window.frame.height - place.y)
    // What was dropped is read a moment later, and has to be there then, as it is on the Mac.
    let pasteboard = held.draggingPasteboard
    defer { DispatchQueue.main.asyncAfter(deadline: .now() + 5) { pasteboard.releaseGlobally() } }
    guard let view = receiver(at: held.draggingLocation), view.draggingEntered(held) == .copy,
      view.draggingUpdated(held) == .copy
    else {
      return false
    }
    settle()
    guard drops else { return true }
    let isTaken = view.prepareForDragOperation(held) && view.performDragOperation(held)
    if isTaken { view.concludeDragOperation(held) }
    view.draggingEnded(held)
    return isTaken
  }
}
