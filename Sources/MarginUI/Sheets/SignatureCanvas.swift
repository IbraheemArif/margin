import AppKit
import SwiftUI

/// The part of the pad that takes ink, while the button of the mouse or the trackpad is pressed.
///
/// A finger that only lies on the trackpad draws nothing, unless the person chose to write that way. Even then the
/// pointer is held still for no longer than the finger is down, so it can never be trapped.
///
/// It is AppKit because only a view there can see where on the trackpad a finger is, and it draws straight into layers
/// so that ink never waits for SwiftUI.
struct SignatureCanvas: NSViewRepresentable {
  let strokes: [InkStroke]
  let lineInset: CGFloat
  /// Whether a finger on the trackpad writes without pressing.
  let takesFinger: Bool
  /// Whether the pointer rubs out instead of writing.
  let erases: Bool
  let onStroke: (InkStroke) -> Void
  /// What is left after something was rubbed out.
  let onErase: ([InkStroke]) -> Void
  /// A key or a press ended writing with the finger.
  let onFingerDone: () -> Void

  func makeNSView(context: Context) -> SignatureCanvasView {
    SignatureCanvasView()
  }

  func updateNSView(_ view: SignatureCanvasView, context: Context) {
    view.lineInset = lineInset
    view.onStroke = onStroke
    view.onErase = onErase
    view.erases = erases
    view.onFingerDone = onFingerDone
    view.takesFinger = takesFinger
    view.show(strokes)
  }

  static func dismantleNSView(_ view: SignatureCanvasView, coordinator: ()) {
    view.letGo()
  }
}

final class SignatureCanvasView: NSView {
  var lineInset: CGFloat = 60
  var onStroke: (InkStroke) -> Void = { _ in }
  var onErase: ([InkStroke]) -> Void = { _ in }
  var erases = false {
    didSet { if erases != oldValue { window?.invalidateCursorRects(for: self) } }
  }
  private let eraser = Eraser()
  /// Where the eraser was last, while it is pressed.
  private var rubbed: CGPoint?
  var onFingerDone: () -> Void = {}
  var takesFinger = false {
    didSet {
      guard takesFinger != oldValue else { return }
      if takesFinger { bringPointer() } else { finishStroke() }
    }
  }

  /// One layer for each finished line.
  private var inkLayers: [CAShapeLayer] = []
  /// The line being drawn, in parts. Only the last part changes, so a long name is as quick to draw as a short one.
  private var liveLayers: [CAShapeLayer] = []
  /// Parts of finished lines that stay until their clean outline is ready.
  private var settlingLayers: [CAShapeLayer] = []
  private static let partLength = 24
  /// The newest points may still move a little when the next ones arrive.
  private static let unsettled = 10

  private var strokes: [InkStroke] = []
  private var pen: InkPen?

  private var finger: (any NSCopying & NSObjectProtocol)?
  private var startTime = 0.0
  private var isHolding = false
  /// How far above its own area ink may go.
  private static let overshoot: CGFloat = 40

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    // Ink may run above the pad's own area, over the words there, as a real name would.
    layer?.masksToBounds = false
    allowedTouchTypes = .indirect
    wantsRestingTouches = false
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("This view is never read from a file.") }

  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    for layer in inkLayers + liveLayers { layer.contentsScale = window?.backingScaleFactor ?? 2 }
  }

  private func makeLayer() -> CAShapeLayer {
    let layer = CAShapeLayer()
    layer.fillColor = Palette.pen.cgColor
    layer.contentsScale = window?.backingScaleFactor ?? 2
    // Every change must show at once. Layers fade by themselves otherwise.
    layer.actions = ["path": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull()]
    self.layer?.addSublayer(layer)
    return layer
  }

  func show(_ strokes: [InkStroke]) {
    guard strokes != self.strokes else { return }
    self.strokes = strokes
    (inkLayers + settlingLayers).forEach { $0.removeFromSuperlayer() }
    settlingLayers = []
    inkLayers = strokes.map { stroke in
      let layer = makeLayer()
      layer.path = Ink.outline([stroke])
      return layer
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let window else {
      letGo()
      return
    }
    let centre = NotificationCenter.default
    centre.addObserver(
      self, selector: #selector(lostWindow), name: NSWindow.didResignKeyNotification, object: window)
    centre.addObserver(
      self, selector: #selector(lostWindow), name: NSApplication.didResignActiveNotification, object: nil)
    window.makeFirstResponder(self)
  }

  override func resetCursorRects() { addCursorRect(bounds, cursor: erases ? Self.ring(eraser.radius) : .crosshair) }

  /// As large as what it takes away.
  private static func ring(_ radius: CGFloat) -> NSCursor {
    let side = radius * 2 + 4
    let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { area in
      let ring = NSBezierPath(ovalIn: area.insetBy(dx: 2, dy: 2))
      NSColor.white.withAlphaComponent(0.7).setFill()
      ring.fill()
      Palette.ink.nsColor.setStroke()
      ring.lineWidth = 1.25
      ring.stroke()
      return true
    }
    return NSCursor(image: image, hotSpot: CGPoint(x: side / 2, y: side / 2))
  }

  private func rub(to place: CGPoint) {
    let left = eraser.rub(strokes, from: rubbed ?? place, to: place)
    rubbed = place
    show(left)
  }

  /// What was written so far stays.
  @objc private func lostWindow() { finishStroke() }

  // MARK: The pointer

  /// Touches go to the view under the pointer, which was on a button just now. This happens only when someone chooses to
  /// write with a finger. Nothing else may move the pointer.
  private func bringPointer() {
    guard let window, window.isKeyWindow, window.isVisible, NSApp.isActive, let primary = NSScreen.screens.first
    else { return }
    let frame = window.convertToScreen(convert(bounds, to: nil))
    guard !frame.contains(NSEvent.mouseLocation) else { return }
    CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY))
  }

  /// Keeps the pointer still and out of sight while a finger writes, and not a moment longer.
  private func hold() {
    guard !isHolding else { return }
    isHolding = true
    CGAssociateMouseAndMouseCursorPosition(0)
    NSCursor.hide()
  }

  func letGo() {
    guard isHolding else { return }
    isHolding = false
    CGAssociateMouseAndMouseCursorPosition(1)
    NSCursor.unhide()
  }

  // MARK: The trackpad

  override func touchesBegan(with event: NSEvent) {
    let touching = event.touches(matching: .touching, in: self)
    if finger != nil {
      // A second finger right after the first means a scroll or a pinch, not a name.
      if touching.count > 1, event.timestamp - startTime < 0.08 { cancelStroke() }
      return
    }
    guard takesFinger, pen == nil, window?.isKeyWindow == true, touching.count == 1, let touch = touching.first,
      isTrackpad(touch)
    else { return }
    hold()
    finger = touch.identity
    begin(at: location(of: touch), time: event.timestamp)
  }

  override func touchesMoved(with event: NSEvent) {
    guard let touch = mine(event.touches(matching: .moved, in: self)) else { return }
    extend(to: location(of: touch), time: event.timestamp)
  }

  override func touchesEnded(with event: NSEvent) {
    guard mine(event.touches(matching: .ended, in: self)) != nil else { return }
    finishStroke()
  }

  override func touchesCancelled(with event: NSEvent) {
    guard finger != nil else { return }
    cancelStroke()
  }

  private func mine(_ touches: Set<NSTouch>) -> NSTouch? {
    guard let finger else { return nil }
    return touches.first { $0.identity.isEqual(finger) }
  }

  /// The top of a mouse can report touches too. It is taller than wide, and nobody signs on it.
  private func isTrackpad(_ touch: NSTouch) -> Bool { touch.deviceSize.width > touch.deviceSize.height }

  private func location(of touch: NSTouch) -> CGPoint {
    TrackpadMap(pad: bounds.size, inset: lineInset)
      .location(of: touch.normalizedPosition, device: touch.deviceSize)
  }

  // MARK: Mouse and pen

  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    guard !takesFinger else {
      // Pressing is how to stop writing with a finger.
      finishStroke()
      onFingerDone()
      return
    }
    if erases { return rub(to: location(of: event)) }
    NSEvent.isMouseCoalescingEnabled = false
    begin(at: location(of: event), time: event.timestamp, pressure: pressure(of: event))
  }

  override func mouseDragged(with event: NSEvent) {
    guard finger == nil else { return }
    if rubbed != nil { return rub(to: location(of: event)) }
    extend(to: location(of: event), time: event.timestamp, pressure: pressure(of: event))
  }

  override func mouseUp(with event: NSEvent) {
    guard finger == nil else { return }
    if rubbed != nil {
      rubbed = nil
      return onErase(strokes)
    }
    finishStroke()
  }

  /// Ink stays on the pad when the hand goes beyond it.
  private func location(of event: NSEvent) -> CGPoint {
    let place = convert(event.locationInWindow, from: nil)
    return CGPoint(
      x: min(max(place.x, 0), bounds.width), y: min(max(place.y, -Self.overshoot), bounds.height))
  }

  private func pressure(of event: NSEvent) -> Double? {
    event.subtype == .tabletPoint ? Double(event.pressure) : nil
  }

  // MARK: Keys

  override func keyDown(with event: NSEvent) {
    // Tab still goes on to the buttons.
    guard takesFinger, event.charactersIgnoringModifiers != "\t" else {
      super.keyDown(with: event)
      return
    }
    finishStroke()
    onFingerDone()
  }

  // MARK: Ink

  private func begin(at location: CGPoint, time: Double, pressure: Double? = nil) {
    startTime = time
    var pen = InkPen()
    pen.add(location, time: time, pressure: pressure)
    self.pen = pen
    drawLive(pen)
  }

  private func extend(to location: CGPoint, time: Double, pressure: Double? = nil) {
    guard var pen else { return }
    pen.add(location, time: time, pressure: pressure)
    self.pen = pen
    drawLive(pen)
  }

  private func drawLive(_ pen: InkPen) {
    let points = pen.preview.points
    let length = Self.partLength
    func draw(to end: Int) {
      let start = (liveLayers.count - 1) * length
      liveLayers.last?.path = Ink.part(of: points, from: start, to: end)
    }
    if liveLayers.isEmpty { liveLayers = [makeLayer()] }
    while liveLayers.count * length < points.count - Self.unsettled {
      draw(to: liveLayers.count * length)
      liveLayers.append(makeLayer())
    }
    draw(to: points.count - 1)
  }

  /// Ends the line where it is, and gives the pointer back.
  private func finishStroke() {
    NSEvent.isMouseCoalescingEnabled = true
    finger = nil
    letGo()
    end()
  }

  private func end() {
    guard var pen else { return }
    let stroke = pen.finish()
    self.pen = nil
    strokes.append(stroke)
    let parts = liveLayers
    liveLayers = []
    settlingLayers += parts
    let layer = makeLayer()
    inkLayers.append(layer)
    onStroke(stroke)
    // The parts stay until the clean outline is ready, so the line is never missing and the next one never waits.
    Task { [weak self, weak layer] in
      let outline = await Task.detached(priority: .userInitiated) { Outline(path: Ink.outline([stroke])) }.value
      layer?.path = outline.path
      parts.forEach { $0.removeFromSuperlayer() }
      self?.settlingLayers.removeAll { parts.contains($0) }
    }
  }

  /// Carries a finished path between threads. Nothing can change it any more.
  private struct Outline: @unchecked Sendable {
    let path: CGPath
  }

  private func cancelStroke() {
    letGo()
    pen = nil
    finger = nil
    liveLayers.forEach { $0.removeFromSuperlayer() }
    liveLayers = []
  }
}
