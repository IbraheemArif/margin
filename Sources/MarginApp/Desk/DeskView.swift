import AppKit

/// The surface the pages lie on. It passes on what happens to it and decides nothing.
public final class DeskView: NSView, WindowPart {
  weak var controller: DeskController?
  let shadows = StillLayer()
  let pages = StillLayer()
  let overlay = StillLayer()
  /// Everything on the desk. What lies over it, such as a field for typing, is a view.
  var paper: [CALayer] { [shadows, pages, overlay] }
  /// What gets larger with the pages. A shadow has the same reach however large its page is seen.
  var sheets: [CALayer] { [pages, overlay] }

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layerUsesCoreImageFilters = true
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

  public override func cursorUpdate(with event: NSEvent) {
    // In a window that is worked unseen the pointer is where a test has put it. macOS reports the real one here, also to a
    // window that ignores the mouse.
    guard (window as? DocumentWindow)?.isWorkedUnseen != true else { return }
    controller?.pointerMoved(event)
  }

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
    scrollerKnobStyle = .light
    verticalScrollElasticity = .allowed
    horizontalScrollElasticity = .automatic
    usesPredominantAxisScrolling = true
    automaticallyAdjustsContentInsets = false
    followScrollerStyle()
    // The scrollers move the paper by themselves, and that is someone scrolling like any other.
    for name in [NSScrollView.willStartLiveScrollNotification, NSScrollView.didLiveScrollNotification] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(isScrolledByHand), name: name, object: self)
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  public override class var isCompatibleWithResponsiveScrolling: Bool { false }

  @objc private func isScrolledByHand() {
    // Fingers that only touch down say so as well, also the two that are about to change the size of the pages. Those of
    // a scroll that goes somewhere have ended that already.
    if controller?.leader == nil { controller?.userScrolls() }
  }

  // MARK: The margin

  /// What the margin takes of it at the right when it stands alone. The paper, the scrollers and what is seen end where it
  /// begins, so there is no paper under it.
  var aside: CGFloat = 0 {
    didSet {
      guard aside != oldValue else { return }
      (contentView as? DeskClipView)?.leave(aside)
      tile()
    }
  }

  // MARK: The scrollers

  /// With a mouse, or if the settings of the Mac say so, there is a bar to take hold of all the time.
  /// It has a place of its own then, and doesn't come and go: the pages would be another size with
  /// every time it did, and might need it again because of that.
  private func followScrollerStyle() {
    autohidesScrollers = scrollerStyle == .overlay
    showAcross()
  }

  public override var scrollerStyle: NSScroller.Style {
    didSet { if scrollerStyle != oldValue { followScrollerStyle() } }
  }

  /// The bar at the foot is only there while the paper is wider than the window.
  func showAcross() {
    let isNeeded = scrollerStyle == .overlay || controller?.isWide == true
    if hasHorizontalScroller != isNeeded { hasHorizontalScroller = isNeeded }
  }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    // What a test sees doesn't depend on whether this Mac has a mouse.
    if (window as? DocumentWindow)?.isWorkedUnseen == true { scrollerStyle = .overlay }
  }

  public override func tile() {
    super.tile()
    if aside > 0 {
      verticalScroller?.frame.origin.x -= aside
      horizontalScroller?.frame.size.width -= aside
    }
    controller?.viewportChanged()
  }

  /// The bars say where the desk is seen to be while a hand leads its size, and it isn't laid out like that yet. Those
  /// that only come while something is scrolled can't be seen then.
  func showPlace(_ origin: CGPoint, on layout: DeskLayout) {
    guard scrollerStyle == .legacy else { return }
    func show(_ bar: NSScroller?, _ place: CGFloat, _ room: CGFloat, _ all: CGFloat) {
      guard let bar else { return }
      bar.doubleValue = Double(place / max(all - room, 1))
      bar.knobProportion = min(room / max(all, 1), 1)
    }
    show(verticalScroller, origin.y, layout.viewport.height, layout.size.height)
    show(horizontalScroller, origin.x, layout.viewport.width, layout.size.width)
  }

  public override func scrollWheel(with event: NSEvent) {
    if event.modifierFlags.contains(.command) {
      controller?.zoom(withScroll: event)
      return
    }
    if controller?.belongsToZooming(event) == true { return }
    // A hand that led the size is over as soon as something else really moves the paper, and what follows is worked out
    // on the desk as it was seen.
    if event.scrolls { controller?.settleLead() }
    if controller?.turnPages(with: event) == true { return }
    // The fingers on a trackpad move the paper themselves. A wheel goes round in steps, and the
    // paper would jump with each of them.
    if !event.hasPreciseScrollingDeltas, event.phase.isEmpty, event.momentumPhase.isEmpty {
      controller?.turnWheel(event)
      return
    }
    controller?.userScrolls(moves: event.scrolls)
    super.scrollWheel(with: event)
  }

  public override func magnify(with event: NSEvent) { controller?.magnify(event) }
  public override func smartMagnify(with event: NSEvent) { controller?.smartMagnify(event) }
}

private final class DeskClipView: NSClipView {
  private var aside: CGFloat = 0

  override class var isCompatibleWithResponsiveScrolling: Bool { false }

  func leave(_ aside: CGFloat) {
    let whole = NSSize(width: frame.width + self.aside, height: frame.height)
    self.aside = aside
    setFrameSize(whole)
  }

  /// The scroll view gives it everything. It is never that wide, not even for a moment: paper that is scrolled to its right
  /// edge would jump.
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(NSSize(width: max(size.width - aside, 1), height: size.height))
  }
}
