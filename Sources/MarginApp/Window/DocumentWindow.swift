import AppKit
import MarginUI

/// A window of the app. It knows that Undo means the document, unless someone types in a field.
public final class DocumentWindow: NSWindow {
  var controller: DocumentWindowController? { windowController as? DocumentWindowController }

  init(size: CGSize) {
    super.init(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    // An empty toolbar makes macOS put the window's buttons in the middle of our bar.
    let toolbar = NSToolbar(identifier: "bar")
    toolbar.showsBaselineSeparator = false
    // Without room for names it is exactly as high as our bar.
    toolbar.displayMode = .iconOnly
    toolbar.autosavesConfiguration = false
    self.toolbar = toolbar
    toolbarStyle = .unified
    titlebarSeparatorStyle = .none
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = Palette.desk.nsColor
    minSize = Measure.smallestWindow
    isReleasedWhenClosed = false
    // macOS would keep a picture of the open document for the next launch.
    isRestorable = false
    tabbingMode = .automatic
    tabbingIdentifier = "document"
    collectionBehavior = [.fullScreenPrimary]
    acceptsMouseMovedEvents = true
  }

  /// Tools for developers work a window that is never in front. It behaves as if it were.
  package var isWorkedUnseen = false
  public override var isKeyWindow: Bool { isWorkedUnseen || super.isKeyWindow }
  public override var isMainWindow: Bool { isWorkedUnseen || super.isMainWindow }
  /// macOS would bring it back onto the screen.
  public override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect {
    isWorkedUnseen ? frame : super.constrainFrameRect(frame, to: screen)
  }
  /// A window that could come to the front keeps the first click for doing so.
  public override var canBecomeKey: Bool { !isWorkedUnseen && super.canBecomeKey }

  // MARK: The keyboard

  /// However it gets into the small pages, the keys mean pages there. Nothing on the paper may look as if
  /// Delete were about it.
  public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    let isDone = super.makeFirstResponder(responder)
    if controller?.stage?.isInStrip == true { controller?.model?.letGoOnPaper() }
    return isDone
  }

  /// A press is being handed to whatever lies under the pointer.
  private(set) var isPressing = false

  public override func sendEvent(_ event: NSEvent) {
    if isLeftOver(event) { return }
    if event.type == .keyDown, let state = controller?.state, state.card != nil {
      state.card = nil
      if event.keyCode == 53 { return }
    }
    if let model = controller?.model, model.isWalking {
      switch event.type {
      case .leftMouseDown, .rightMouseDown: model.hurry()
      case .keyDown:
        // The key only said that nobody wants to watch.
        return model.hurry()
      case .scrollWheel, .magnify, .smartMagnify:
        // What is left of a movement before isn't meant, nor is a finger that only rests there.
        guard event.momentumPhase.isEmpty, event.type != .scrollWheel || abs(event.scrollingDeltaY) > 3 else { return }
        model.hurry()
      default: break
      }
    }
    if event.type == .leftMouseDown { controller?.pressed(pressedPart) }
    if event.type == .keyDown, event.keyCode == 53, controller?.desk?.callOffDrag() == true { return }
    if event.type == .keyDown, event.specialKey == .tab || event.specialKey == .backTab,
      event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
      controller?.stage?.tab(backwards: event.modifierFlags.contains(.shift)) == true
    {
      return
    }
    // In the pages at the left.
    if event.isHeldDelete, controller?.stage?.isInStrip == true { return }
    isPressing = event.type == .leftMouseDown
    super.sendEvent(event)
    isPressing = false
  }

  /// The window gets the keys itself while nothing in it has the keyboard, as before a document is
  /// open.
  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 53, let state = controller?.state, state.model == nil, state.message != nil {
      return state.endMessage(nil)
    }
    super.keyDown(with: event)
  }

  /// While someone types, the keys that delete and that go through a text are for the text, also
  /// with Command. The menus would take them for pages.
  public override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let keys: [NSEvent.SpecialKey] = [
      .delete, .backspace, .deleteForward, .upArrow, .downArrow, .leftArrow, .rightArrow,
    ]
    if event.type == .keyDown, event.modifierFlags.contains(.command),
      let text = firstResponder as? NSTextView, let key = event.specialKey, keys.contains(key)
    {
      text.keyDown(with: event)
      return true
    }
    if event.isHeldDelete, event.modifierFlags.contains(.command) { return true }
    return super.performKeyEquivalent(with: event)
  }

  // MARK: Double clicks

  /// What the first press of a row was on.
  private weak var pressedPart: NSView?
  private var pressedAt: TimeInterval = 0
  /// Nothing hears of this press until the button is up again.
  private var isIgnored = false

  /// The second press of a double click is about what the first one was on. macOS hands it to the same
  /// view again, also if that lies under a sheet by now, or to whatever is there if the view is gone.
  /// Neither was meant.
  private func isLeftOver(_ event: NSEvent) -> Bool {
    switch event.type {
    case .leftMouseDown:
      let part = part(at: event.locationInWindow)
      // The first press may have been on something else than this window.
      let follows = event.timestamp - pressedAt < 2 * NSEvent.doubleClickInterval
      isIgnored = event.clickCount > 1 && !(follows && part === pressedPart)
      pressedAt = event.timestamp
      if !isIgnored { pressedPart = part }
      return isIgnored
    case .leftMouseDragged: return isIgnored
    case .leftMouseUp:
      defer { isIgnored = false }
      return isIgnored
    default: return false
    }
  }

  private func part(at point: NSPoint) -> NSView? {
    let hit = contentView?.superview?.hitTest(point)
    var view = hit
    while let next = view, !(next is any WindowPart) { view = next.superview }
    return view ?? hit
  }

  // MARK: Undo

  private var field: NSTextView? {
    guard let text = firstResponder as? NSTextView, text.isFieldEditor else { return nil }
    return text
  }

  @objc func undo(_ sender: Any?) {
    if let field { field.undoManager?.undo() } else { controller?.model?.undo() }
  }

  @objc func redo(_ sender: Any?) {
    if let field { field.undoManager?.redo() } else { controller?.model?.redo() }
  }

  public override func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(undo(_:)):
      let packet = controller?.model?.packet
      item.title = (field == nil ? packet?.undoName : nil).map { "Undo \($0)" } ?? "Undo"
      return field?.undoManager?.canUndo ?? (canChange && packet?.canUndo == true)
    case #selector(redo(_:)):
      let packet = controller?.model?.packet
      item.title = (field == nil ? packet?.redoName : nil).map { "Redo \($0)" } ?? "Redo"
      return field?.undoManager?.canRedo ?? (canChange && packet?.canRedo == true)
    default: return super.validateMenuItem(item)
    }
  }

  /// While one of our sheets is open, the document under it stays as it is.
  private var canChange: Bool { controller?.model?.sheet == nil }
}

extension NSEvent {
  /// Delete held down goes on deleting letters. Pages it takes out one for each press, or a moment too
  /// long would empty a document.
  fileprivate var isHeldDelete: Bool {
    type == .keyDown && isARepeat && [.delete, .backspace, .deleteForward].contains(specialKey)
  }
}

/// Something in the window that a person sees as one thing: the paper, the margin, the tray, a sheet.
protocol WindowPart: NSView {}

/// The part of the bar where the window can be taken hold of.
final class BarHandle: NSView, WindowPart {
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
      case "Minimize": window?.performMiniaturize(nil)
      case "None": break
      default: window?.performZoom(nil)
      }
    } else if event.clickCount == 1 {
      window?.performDrag(with: event)
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
