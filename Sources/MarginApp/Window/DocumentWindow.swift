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

  // MARK: Keys

  /// These mean something in every text on a Mac, and the menu would take them away for pages.
  private static let textKeys: Set<NSEvent.SpecialKey> = [
    .delete, .deleteForward, .backspace, .upArrow, .downArrow,
  ]

  /// macOS asks here before it asks the menu.
  public override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .option, .control])
    if flags == .command, let key = event.specialKey, Self.textKeys.contains(key),
      let text = firstResponder as? NSTextView
    {
      text.keyDown(with: event)
      return true
    }
    return super.performKeyEquivalent(with: event)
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

/// The part of the bar where the window can be taken hold of.
final class BarHandle: NSView {
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
      case "Minimize": window?.performMiniaturize(nil)
      case "None": break
      default: window?.performZoom(nil)
      }
    } else {
      window?.performDrag(with: event)
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
