import AppKit
import SwiftUI

/// Scrolls the list, without a bar.
final class PrivateLinesScroll: NSScrollView {
  /// How far the first line lies under the edge where the list fades out, and the last one over the other.
  static let softTop: CGFloat = 8
  static let softFoot: CGFloat = 14

  let lines: PrivateLinesView

  init(_ content: PrivateLinesView.Content) {
    lines = PrivateLinesView(content)
    super.init(frame: .zero)
    drawsBackground = false
    contentView.drawsBackground = false
    (hasVerticalScroller, hasHorizontalScroller, horizontalScrollElasticity) = (false, false, .none)
    automaticallyAdjustsContentInsets = false
    contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: Self.softFoot, right: 0)
    documentView = lines
    contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      lines, selector: #selector(PrivateLinesView.hasScrolled), name: NSView.boundsDidChangeNotification,
      object: contentView)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { nil }

  override func tile() {
    super.tile()
    lines.fit()
  }
}

/// The lines of what was found, drawn by one view: only those that can be seen, however many there are. One stop for the
/// keyboard.
final class PrivateLinesView: NSView {
  typealias Line = PrivateLinesLayout.Line

  struct Content {
    var kinds: [PrivateList.Kind]
    var canHide: Bool
    /// The detail of which a place was gone to.
    var current: Int?
    var detail: (Int) -> PrivateList.Detail
    var actions: PrivateList.Actions
    var theme: Theme
  }

  private(set) var content: Content
  private(set) var layout: PrivateLinesLayout
  /// Where the keys are, while they are here.
  private(set) var line: Line?
  /// Under the last line, so that a kind stays under the pointer that closes it.
  private var slack: CGFloat = 0
  private var hovered: Line? { didSet { if hovered != oldValue { light(hovered, after: oldValue) } } }
  /// What the button of the mouse went down on: the box of a line, or its words.
  private var pressed: (line: Line, isBox: Bool, isInside: Bool)?
  private let light = CALayer()
  private var spoken: [PrivateLineElement]?

  init(_ content: Content) {
    (self.content, layout) = (content, PrivateLinesLayout(content.kinds, content.theme))
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    // It lies under the words, which are drawn by a view of their own.
    light.opacity = 0
    light.cornerCurve = .continuous
    light.cornerRadius = Corner.small
    layer?.addSublayer(light)
    addSubview(ink)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    setAccessibilityElement(true)
    setAccessibilityRole(.list)
    setAccessibilityLabel(Words.current.hiding.title)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { nil }

  private lazy var ink = PrivateLinesInk(self)

  override var isFlipped: Bool { true }

  // MARK: What is shown

  func show(_ new: Content) {
    let (before, old) = (content, layout)
    content = new
    let isOther = before.kinds != new.kinds
    if isOther || before.theme != new.theme {
      layout = PrivateLinesLayout(new.kinds, new.theme)
      if layout.foot < old.foot { keepPlace() }
      spoken = nil
      fit()
    }
    if let line, layout.top(of: line) == nil { self.line = layout.line(number: 0) }
    // Whoever goes round on the paper sees it here as well.
    if let detail = new.current, detail != before.current, let section = layout.section(of: detail) {
      let shown: Line = section.kind.isOpen ? .detail(detail) : .kind(section.kind.kind)
      reveal(shown)
      if isInHand { line = shown }
    }
    ink.needsDisplay = true
  }

  /// Whoever closes a kind far down in the list finds it where it was.
  private func keepPlace() {
    guard let scroll = enclosingScrollView else { return }
    let foot = scroll.contentView.bounds.maxY - PrivateLinesScroll.softFoot
    slack = scroll.contentView.bounds.minY > 0 ? max(foot - layout.foot, 0) : 0
  }

  func fit() {
    guard let scroll = enclosingScrollView else { return }
    let size = CGSize(width: scroll.contentSize.width, height: max(layout.foot + slack, 1))
    if frame.size != size { setFrameSize(size) }
    ink.frame = bounds
  }

  @objc func hasScrolled() {
    // The room that was only there to keep something in place goes as soon as nobody sees it.
    if slack > 0, let view = enclosingScrollView?.contentView {
      let needed = max(view.bounds.maxY - PrivateLinesScroll.softFoot - layout.foot, 0)
      if needed < slack - 0.5 {
        slack = needed
        fit()
      }
    }
    lookUnderPointer()
  }

  func isHeld(_ line: Line) -> Bool { pressed.map { $0.line == line && $0.isInside && !$0.isBox } ?? false }
  func hasKeys(_ line: Line) -> Bool { isInHand && self.line == line }

  private func area(of line: Line) -> CGRect? {
    layout.top(of: line).map { CGRect(x: 0, y: $0, width: bounds.width, height: layout.line) }
  }

  private func reveal(_ line: Line) {
    guard let area = area(of: line) else { return }
    scrollToVisible(
      CGRect(
        x: 0, y: area.minY - PrivateLinesScroll.softTop, width: 1,
        height: area.height + PrivateLinesScroll.softTop + PrivateLinesScroll.softFoot))
  }

  // MARK: The pointer

  /// The room of the box is all of it before the words.
  private func isBox(_ place: CGPoint, of line: Line) -> Bool { place.x < PrivateLinesInk.words(of: line) - 4 }

  private func line(under event: NSEvent) -> (line: Line, isBox: Bool)? {
    let place = convert(event.locationInWindow, from: nil)
    guard visibleRect.contains(place), let line = layout.line(at: place.y) else { return nil }
    return (line, isBox(place, of: line))
  }

  /// Only what a press on the words does something with is lit: a kind that is always open has none.
  private func isLit(_ line: Line) -> Bool {
    guard case .kind(let kind) = line else { return true }
    return !kind.isUsuallyPrivate
  }

  override func mouseMoved(with event: NSEvent) { hovered = line(under: event)?.line }
  override func mouseEntered(with event: NSEvent) { hovered = line(under: event)?.line }
  override func mouseExited(with event: NSEvent) { hovered = nil }

  private func lookUnderPointer() {
    guard let window, hovered != nil || pressed == nil, window.isKeyWindow else { return }
    let place = convert(window.mouseLocationOutsideOfEventStream, from: nil)
    hovered = visibleRect.contains(place) ? layout.line(at: place.y) : nil
  }

  private func light(_ line: Line?, after before: Line?) {
    let isShown = line.map(isLit) ?? false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if isShown, let line, let area = area(of: line) {
      light.frame = PrivateLinesInk.ground(area)
      light.backgroundColor = wash(content.theme.margin.hovered)
    }
    CATransaction.commit()
    let from = light.presentation()?.opacity ?? light.opacity
    light.opacity = isShown ? 1 : 0
    // From one line to the next it is there at once, and only comes and goes softly.
    if before.map(isLit) ?? false, isShown { return light.removeAllAnimations() }
    let fade = CABasicAnimation(keyPath: "opacity")
    (fade.fromValue, fade.duration) = (from, content.theme.reducesMotion ? Motion.fade : Motion.hover.seconds)
    light.add(fade, forKey: "opacity")
    if case .detail(let id) = line {
      let words = content.detail(id).words
      toolTip = ink.isCut(words, content.detail(id)) ? words : nil
    } else {
      toolTip = nil
    }
  }

  private func wash(_ tint: Tint) -> CGColor {
    (content.theme.reducesTransparency ? tint.over(Palette.margin) : tint).cgColor
  }

  override func mouseDown(with event: NSEvent) {
    guard let (line, isBox) = line(under: event) else { return }
    pressed = (line, isBox, true)
    ink.needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    guard let pressed else { return }
    let now = line(under: event)
    self.pressed?.isInside = now.map { $0.line == pressed.line && $0.isBox == pressed.isBox } ?? false
    ink.needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    defer { ink.needsDisplay = true }
    guard let pressed else { return }
    self.pressed = nil
    guard let now = line(under: event), now.line == pressed.line, now.isBox == pressed.isBox else { return }
    if pressed.isBox {
      tick(pressed.line, only: event.modifierFlags.contains(.option))
    } else {
      press(pressed.line)
    }
  }

  /// Whoever only wants the account numbers gone shouldn't have to untick everything else.
  override func menu(for event: NSEvent) -> NSMenu? {
    guard case .kind(let kind) = line(under: event)?.line else { return nil }
    let item = NSMenuItem(title: Words.current.hiding.only(kind), action: #selector(tickOnly), keyEquivalent: "")
    (item.target, item.representedObject) = (self, kind.rawValue)
    let menu = NSMenu()
    menu.addItem(item)
    return menu
  }

  @objc private func tickOnly(_ item: NSMenuItem) {
    (item.representedObject as? String).flatMap(PrivateKind.init).map(content.actions.tickOnly)
  }

  // MARK: What it does

  /// - Parameter only: Everything else is left as it is, if the line is a kind.
  func tick(_ line: Line, only: Bool = false) {
    switch line {
    case .kind(let kind) where only: content.actions.tickOnly(kind)
    case .kind(let kind): content.actions.tickKind(kind)
    case .detail(let id): content.actions.tick(id)
    }
  }

  /// A press on the words: goes to the next place, or opens a kind.
  func press(_ line: Line) {
    switch line {
    case .kind(let kind): if !kind.isUsuallyPrivate { content.actions.open(kind) }
    case .detail(let id): content.actions.show(id, false)
    }
  }

  // MARK: The keys

  /// A click on the list leaves the keys where they are.
  override var acceptsFirstResponder: Bool {
    NSApp.currentEvent.map { ![.leftMouseDown, .rightMouseDown].contains($0.type) } ?? true
  }
  var isInHand: Bool { window?.firstResponder === self }

  override func becomeFirstResponder() -> Bool {
    if line.map({ layout.top(of: $0) == nil }) ?? true {
      let current = content.current.map(Line.detail)
      line = current.flatMap { layout.top(of: $0) == nil ? nil : $0 } ?? layout.line(number: 0)
    }
    ink.needsDisplay = true
    return true
  }

  override func resignFirstResponder() -> Bool {
    ink.needsDisplay = true
    return true
  }

  override func keyDown(with event: NSEvent) {
    guard event.modifierFlags.isDisjoint(with: [.command, .control]), let line else {
      return super.keyDown(with: event)
    }
    if event.modifierFlags.contains(.option) {
      // As with a press on the box. The key says a wider space then.
      guard case .kind = line, event.keyCode == 49 else { return super.keyDown(with: event) }
      if !event.isARepeat { tick(line, only: true) }
    } else if !answers(event, at: line) {
      super.keyDown(with: event)
    }
  }

  /// Up and down from line to line, left and right from place to place of a detail, and a kind closes and opens, as
  /// everywhere on a Mac.
  private func answers(_ event: NSEvent, at line: Line) -> Bool {
    switch event.specialKey {
    case .upArrow: go(layout.line(-1, from: line))
    case .downArrow: go(layout.line(1, from: line))
    case .home: go(layout.line(number: 0))
    case .end: go(layout.line(number: layout.count - 1))
    case .leftArrow, .rightArrow:
      let isBack = event.specialKey == .leftArrow
      switch line {
      case .detail(let id): content.actions.show(id, isBack)
      case .kind(let kind):
        guard let section = layout.sections.first(where: { $0.kind.kind == kind }), section.kind.canClose,
          section.kind.isOpen == isBack
        else { return false }
        content.actions.open(kind)
      }
    case .carriageReturn, .enter:
      guard content.canHide else { return false }
      if !event.isARepeat { content.actions.hide() }
    default:
      guard event.charactersIgnoringModifiers == " " else { return false }
      if !event.isARepeat { tick(line) }
    }
    return true
  }

  func go(_ line: Line?) {
    guard let line else { return }
    self.line = line
    reveal(line)
    ink.needsDisplay = true
  }

  // MARK: VoiceOver

  /// More than anybody goes through one by one. Of a longer list these are the ones round what is seen.
  private static let mostSpoken = 4_000

  override func accessibilityChildren() -> [Any]? {
    if let spoken { return spoken }
    let count = layout.count
    var first = 0
    if count > Self.mostSpoken, let line = layout.line(at: visibleRect.midY), let here = layout.number(of: line) {
      first = min(max(here - Self.mostSpoken / 2, 0), count - Self.mostSpoken)
    }
    let made = (first..<min(first + Self.mostSpoken, count)).compactMap(layout.line(number:)).flatMap { line in
      [PrivateLineElement(line, isBox: true, in: self), PrivateLineElement(line, isBox: false, in: self)]
    }
    spoken = made
    return made
  }

  /// On the screen, for VoiceOver.
  func frame(of line: Line, isBox: Bool) -> CGRect {
    guard let window, let area = area(of: line) else { return .zero }
    let (start, words) = (MarginLine.leading, PrivateLinesInk.words(of: line) - 4)
    let part =
      isBox
      ? CGRect(x: start, y: area.minY, width: words - start, height: area.height)
      : CGRect(x: words, y: area.minY, width: area.width - words - MarginLine.trailing, height: area.height)
    return window.convertToScreen(convert(part, to: nil))
  }
}
