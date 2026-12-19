import AppKit

/// The surface the pages lie on. It passes on what happens to it and decides nothing.
public final class DeskView: NSView {
  weak var controller: DeskController?
  let shadows = StillLayer()
  let pages = StillLayer()
  let overlay = StillLayer()

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .never
    for (index, part) in [shadows, pages, overlay].enumerated() {
      part.anchorPoint = .zero
      part.zPosition = CGFloat(index)
      layer?.addSublayer(part)
    }
    // The Services menu offers only what some view has said it can give.
    NSApplication.shared.registerServicesMenuSendTypes([.string], returnTypes: [])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { true }
  public override var mouseDownCanMoveWindow: Bool { false }
  // A click that brings the window to the front must not draw on the page as well. But it may put
  // the caret in a blank, which changes nothing and saves a second click.
  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    event.map { controller?.onlyPutsCaret($0) == true } ?? false
  }
  // Scrolling happens on the main thread, so that the margin is never a frame behind the paper.
  public override class var isCompatibleWithResponsiveScrolling: Bool { false }

  public override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    controller?.pixelsChanged()
  }

  // MARK: Pointer

  public override func mouseDown(with event: NSEvent) { controller?.pointerDown(event) }
  public override func mouseDragged(with event: NSEvent) { controller?.pointerDragged(event) }
  public override func mouseUp(with event: NSEvent) { controller?.pointerUp(event) }
  public override func mouseMoved(with event: NSEvent) { controller?.pointerMoved(event) }
  public override func mouseExited(with event: NSEvent) { controller?.pointerLeft() }
  public override func menu(for event: NSEvent) -> NSMenu? { controller?.menu(for: event) }

  public override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [
          .mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect,
        ],
        owner: self))
  }

  public override func cursorUpdate(with event: NSEvent) { controller?.pointerMoved(event) }

  // MARK: Keys

  public override func keyDown(with event: NSEvent) {
    if controller?.keyDown(event) != true { super.keyDown(with: event) }
  }

  public override func cancelOperation(_ sender: Any?) { controller?.escape() }

  // MARK: VoiceOver

  public override func isAccessibilityElement() -> Bool { false }
  public override func accessibilityRole() -> NSAccessibility.Role? { .group }
  public override func accessibilityLabel() -> String? { "Document" }
  public override func accessibilityChildren() -> [Any]? {
    (controller?.accessibility.elements ?? []) + subviews.filter { !$0.isHidden }
  }
  public nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
    struct Carried: @unchecked Sendable { let element: Any }
    // Asked on the main thread, although the headers don't say so.
    return MainActor.assumeIsolated {
      Carried(element: controller?.accessibility.element(at: point) ?? self)
    }.element
  }
}

/// Scrolls the desk with the Mac's own momentum, and passes on everything that zooms.
public final class DeskScrollView: NSScrollView {
  weak var controller: DeskController?

  init(_ document: NSView) {
    super.init(frame: .zero)
    drawsBackground = false
    contentView = DeskClipView()
    contentView.drawsBackground = false
    contentView.postsBoundsChangedNotifications = true
    documentView = document
    hasVerticalScroller = true
    hasHorizontalScroller = true
    autohidesScrollers = true
    scrollerStyle = .overlay
    scrollerKnobStyle = .light
    verticalScrollElasticity = .allowed
    horizontalScrollElasticity = .automatic
    usesPredominantAxisScrolling = true
    automaticallyAdjustsContentInsets = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  public override class var isCompatibleWithResponsiveScrolling: Bool { false }

  public override func tile() {
    super.tile()
    controller?.viewportChanged()
  }

  public override func scrollWheel(with event: NSEvent) {
    if event.modifierFlags.contains(.command) {
      controller?.zoom(withScroll: event)
      return
    }
    // The fingers on a trackpad move the paper themselves. A wheel goes round in steps, and the
    // paper would jump with each of them.
    if !event.hasPreciseScrollingDeltas, event.phase.isEmpty, event.momentumPhase.isEmpty {
      controller?.turnWheel(event)
      return
    }
    controller?.userScrolls()
    super.scrollWheel(with: event)
  }

  public override func magnify(with event: NSEvent) { controller?.magnify(event) }
  public override func smartMagnify(with event: NSEvent) { controller?.smartMagnify(event) }
}

private final class DeskClipView: NSClipView {
  override class var isCompatibleWithResponsiveScrolling: Bool { false }
}
