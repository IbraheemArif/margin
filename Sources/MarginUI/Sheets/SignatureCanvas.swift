import AppKit
import SwiftUI

/// The part of the pad that takes ink. It is AppKit because only a view there can see where on the trackpad a finger
/// is, and it draws straight into layers so that ink never waits for SwiftUI.
struct SignatureCanvas: NSViewRepresentable {
  let strokes: [InkStroke]
  let lineInset: CGFloat
  let onStroke: (InkStroke) -> Void
  /// True while the trackpad draws and the pointer is held still.
  let onHold: (Bool) -> Void

  func makeNSView(context: Context) -> SignatureCanvasView {
    SignatureCanvasView()
  }

  func updateNSView(_ view: SignatureCanvasView, context: Context) {
    view.lineInset = lineInset
    view.onStroke = onStroke
    view.onHold = onHold
    view.show(strokes)
  }

  static func dismantleNSView(_ view: SignatureCanvasView, coordinator: ()) {
    view.letGo()
  }
}

final class SignatureCanvasView: NSView {
  var lineInset: CGFloat = 60
  var onStroke: (InkStroke) -> Void = { _ in }
  var onHold: (Bool) -> Void = { _ in }

  /// One layer for each finished line.
  private var inkLayers: [CAShapeLayer] = []
  /// The line being drawn, in parts. Only the last part changes, so a long name is as quick to draw as a short one.
  private var liveLayers: [CAShapeLayer] = []
  private static let partLength = 24
  /// The newest points may still move a little when the next ones arrive.
  private static let unsettled = 10

  private var strokes: [InkStroke] = []
  private var pen: InkPen?

  private var finger: (any NSCopying & NSObjectProtocol)?
  private var startTime = 0.0
  private var isHolding = false
  /// A key was pressed. From then on the finger moves the pointer again, to reach the buttons, and draws nothing until
  /// the pad is clicked or cleared.
  private var isFinished = false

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
    if strokes.isEmpty { isFinished = false }
    inkLayers.forEach { $0.removeFromSuperlayer() }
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
    // After the sheet has its place.
    DispatchQueue.main.async { [weak self] in self?.bringPointer() }
  }

  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

  @objc private func lostWindow() {
    cancelStroke()
    letGo()
  }

  // MARK: The pointer

  /// Touches go to the view under the pointer. Without this, the first thing a finger would do is look for the pad.
  private func bringPointer() {
    guard let window, window.isKeyWindow, window.isVisible, NSApp.isActive, let primary = NSScreen.screens.first
    else { return }
    let frame = window.convertToScreen(convert(bounds, to: nil))
    guard !frame.contains(NSEvent.mouseLocation) else { return }
    CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY))
  }

  /// Keeps the pointer still and out of sight while the finger draws with it.
  private func hold() {
    guard !isHolding else { return }
    isHolding = true
    CGAssociateMouseAndMouseCursorPosition(0)
    NSCursor.hide()
    onHold(true)
  }

  func letGo() {
    guard isHolding else { return }
    isHolding = false
    CGAssociateMouseAndMouseCursorPosition(1)
    NSCursor.unhide()
    onHold(false)
  }

  // MARK: The trackpad

  override func touchesBegan(with event: NSEvent) {
    let touching = event.touches(matching: .touching, in: self)
    if finger != nil {
      // A second finger right after the first means a scroll or a pinch, not a name.
      if touching.count > 1, event.timestamp - startTime < 0.08 { cancelStroke() }
      return
    }
    guard !isFinished, window?.isKeyWindow == true, touching.count == 1, let touch = touching.first, isTrackpad(touch)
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
    finger = nil
    end()
  }

  override func touchesCancelled(with event: NSEvent) {
    finger = nil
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
    // Pressing the trackpad while drawing on it is not a second way to draw.
    guard !isHolding else { return }
    window?.makeFirstResponder(self)
    guard !isFinished else {
      isFinished = false
      return
    }
    NSEvent.isMouseCoalescingEnabled = false
    begin(at: convert(event.locationInWindow, from: nil), time: event.timestamp, pressure: pressure(of: event))
  }

  override func mouseDragged(with event: NSEvent) {
    guard !isHolding else { return }
    extend(to: convert(event.locationInWindow, from: nil), time: event.timestamp, pressure: pressure(of: event))
  }

  override func mouseUp(with event: NSEvent) {
    guard !isHolding else { return }
    NSEvent.isMouseCoalescingEnabled = true
    end()
  }

  private func pressure(of event: NSEvent) -> Double? {
    event.subtype == .tabletPoint ? Double(event.pressure) : nil
  }

  // MARK: Keys

  override func keyDown(with event: NSEvent) {
    // Tab still goes on to the buttons.
    guard event.charactersIgnoringModifiers != "\t", isHolding || !strokes.isEmpty else {
      super.keyDown(with: event)
      return
    }
    end()
    isFinished = isHolding
    if isHolding { letGo() } else { onHold(false) }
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

  private func end() {
    guard var pen else { return }
    let stroke = pen.finish()
    self.pen = nil
    strokes.append(stroke)
    let parts = liveLayers
    liveLayers = []
    let layer = makeLayer()
    inkLayers.append(layer)
    onStroke(stroke)
    // The parts stay until the clean outline is ready, so the line is never missing and the next one never waits.
    Task { [weak layer] in
      let outline = await Task.detached(priority: .userInitiated) { Outline(path: Ink.outline([stroke])) }.value
      layer?.path = outline.path
      parts.forEach { $0.removeFromSuperlayer() }
    }
  }

  /// Carries a finished path between threads. Nothing can change it any more.
  private struct Outline: @unchecked Sendable {
    let path: CGPath
  }

  private func cancelStroke() {
    pen = nil
    finger = nil
    liveLayers.forEach { $0.removeFromSuperlayer() }
    liveLayers = []
  }
}
