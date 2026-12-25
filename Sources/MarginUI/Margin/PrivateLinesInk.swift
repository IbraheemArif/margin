import AppKit
import SwiftUI

/// The words, boxes and numbers of the lines that can be seen.
final class PrivateLinesInk: NSView {
  private unowned let list: PrivateLinesView

  init(_ list: PrivateLinesView) {
    self.list = list
    super.init(frame: .zero)
    wantsLayer = true
    layerContentsRedrawPolicy = .onSetNeedsDisplay
    setAccessibilityElement(false)
  }

  @available(*, unavailable) required init?(coder: NSCoder) { nil }

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func accessibilityChildren() -> [Any]? { [] }

  /// From the edge of a box to that of the words behind it, and as much again to those of a detail.
  private static let indent: CGFloat = 26.5
  private static let trailing: CGFloat = Measure.noteTrailing + 2

  static func box(of line: PrivateLinesView.Line) -> CGFloat {
    if case .detail = line { Measure.noteLeading + indent } else { Measure.noteLeading }
  }
  static func words(of line: PrivateLinesView.Line) -> CGFloat { box(of: line) + indent }
  static func ground(_ area: CGRect) -> CGRect {
    CGRect(
      x: MarginLine.leading, y: area.minY, width: area.width - MarginLine.leading - MarginLine.trailing,
      height: area.height)
  }

  private var theme: Theme { list.content.theme }

  override func draw(_ dirty: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    let height = list.layout.line
    for line in list.layout.lines(from: dirty.minY, to: dirty.maxY) {
      guard let top = list.layout.top(of: line) else { continue }
      let area = CGRect(x: 0, y: top, width: bounds.width, height: height)
      switch line {
      case .kind(let kind):
        guard let kind = list.layout.sections.first(where: { $0.kind.kind == kind })?.kind else { continue }
        draw(kind, line, area, context)
      case .detail(let id): draw(list.content.detail(id), line, area, context)
      }
    }
  }

  private func draw(_ kind: PrivateList.Kind, _ line: PrivateLinesView.Line, _ area: CGRect, _ context: CGContext) {
    ground(line, isCurrent: false, area, context)
    box(kind.tick, line, area, context)
    let name = NSAttributedString(
      string: Words.current.hiding.kinds(kind.kind),
      attributes: [.font: font(12.5, kind.canClose ? 500 : 600), .foregroundColor: theme.margin.text.nsColor])
    let start = Self.words(of: line)
    draw(name, at: start, in: area, room: area.width - start - Self.trailing)
    guard kind.canClose else { return }
    chevron(isOpen: kind.isOpen, at: CGPoint(x: start + name.size().width + 10, y: area.midY), context)
    let count = count(kind.covered, of: kind.places, isPart: kind.tick == .some, isStrong: false)
    draw(count, at: area.width - Self.trailing - count.size().width, in: area, room: .infinity)
  }

  private func draw(_ detail: PrivateList.Detail, _ line: PrivateLinesView.Line, _ area: CGRect, _ context: CGContext) {
    ground(line, isCurrent: detail.isCurrent, area, context)
    box(detail.tick, line, area, context)
    let count = count(of: detail)
    let start = Self.words(of: line)
    let width = count.size().width
    draw(count, at: area.width - Self.trailing - width, in: area, room: .infinity)
    draw(words(of: detail), at: start, in: area, room: area.width - start - Self.trailing - width - 8)
  }

  private func words(of detail: PrivateList.Detail) -> NSAttributedString {
    let isStrong = detail.tick != .none || detail.isCurrent
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingMiddle
    return NSAttributedString(
      string: detail.words,
      attributes: [
        .font: font(12.5, 400), .foregroundColor: (isStrong ? theme.margin.text : theme.margin.soft).nsColor,
        .paragraphStyle: style,
      ])
  }

  private func count(of detail: PrivateList.Detail) -> NSAttributedString {
    count(
      detail.current ?? detail.covered, of: detail.places, isPart: detail.current != nil || detail.tick == .some,
      isStrong: detail.isCurrent)
  }

  /// How often it stands there: *24*. Where somebody is, or how many of them go: *3 of 24*.
  private func count(_ number: Int, of all: Int, isPart: Bool, isStrong: Bool) -> NSAttributedString {
    NSAttributedString(
      string: isPart ? Words.current.hiding.part(number, all) : all.formatted(),
      attributes: [
        .font: font(ControlType.second.size, ControlType.second.weight),
        .foregroundColor: (isStrong ? theme.margin.text : theme.margin.soft).nsColor,
      ])
  }

  /// Whether the words don't fit on their line.
  func isCut(_ words: String, _ detail: PrivateList.Detail) -> Bool {
    let start = Self.words(of: .detail(0))
    let room = bounds.width - start - Self.trailing - count(of: detail).size().width - 8
    return self.words(of: detail).size().width > room
  }

  private func draw(_ text: NSAttributedString, at x: CGFloat, in area: CGRect, room: CGFloat) {
    let size = text.size()
    let y = (area.midY - size.height / 2).rounded()
    text.draw(
      with: CGRect(x: x, y: y, width: min(room, size.width.rounded(.up) + 1), height: size.height),
      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
  }

  private static var fonts: [String: NSFont] = [:]
  /// Its digits are all as wide as each other, so that numbers stand under each other and don't move when they change.
  private func font(_ size: CGFloat, _ weight: CGFloat) -> NSFont {
    let key = "\(size * theme.textScale) \(weight)"
    if let font = Self.fonts[key] { return font }
    let plain = SystemFont.nsFont(size: size * theme.textScale, weight: weight)
    let digits: [NSFontDescriptor.FeatureKey: Int] = [
      .typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector,
    ]
    let font =
      NSFont(descriptor: plain.fontDescriptor.addingAttributes([.featureSettings: [digits]]), size: plain.pointSize)
      ?? plain
    Self.fonts[key] = font
    return font
  }

  // MARK: What isn't words

  private func fill(_ area: CGRect, corner: CGFloat, _ tint: Tint, _ context: CGContext) {
    let isWash = tint.cgColor.alpha < 1 && theme.reducesTransparency
    context.setFillColor((isWash ? tint.over(Palette.margin) : tint).cgColor)
    context.addPath(RoundedRectangle.rounded(corner).path(in: area).cgPath)
    context.fillPath()
  }

  private func stroke(_ area: CGRect, corner: CGFloat, _ tint: Tint, width: CGFloat, _ context: CGContext) {
    context.setStrokeColor(tint.cgColor)
    context.setLineWidth(width)
    let inside = area.insetBy(dx: width / 2, dy: width / 2)
    context.addPath(RoundedRectangle.rounded(max(corner - width / 2, 0)).path(in: inside).cgPath)
    context.strokePath()
  }

  /// Of the line in hand, darker while it is pressed, and with the ring of the keyboard inside, because it reaches from one
  /// edge of the margin to the other.
  private func ground(_ line: PrivateLinesView.Line, isCurrent: Bool, _ area: CGRect, _ context: CGContext) {
    let ground = Self.ground(area)
    if isCurrent { fill(ground, corner: Corner.small, theme.margin.chosen, context) }
    if list.isHeld(line) { fill(ground, corner: Corner.small, theme.margin.pressed, context) }
    if list.hasKeys(line) {
      stroke(ground, corner: Corner.small, Ground.warm.focus, width: Measure.focusWidth, context)
    }
  }

  private func box(_ tick: PrivateList.Tick, _ line: PrivateLinesView.Line, _ area: CGRect, _ context: CGContext) {
    let side = MarginBox.side
    let box = CGRect(x: Self.box(of: line), y: (area.midY - side / 2).rounded(), width: side, height: side)
    guard tick != .none else {
      fill(box, corner: MarginBox.corner, Palette.paper.opacity(0.5), context)
      return stroke(box, corner: MarginBox.corner, theme.margin.box, width: 1.5, context)
    }
    fill(box, corner: MarginBox.corner, Palette.deep, context)
    if tick == .some {
      return fill(CGRect(x: box.midX - 4, y: box.midY - 1, width: 8, height: 2), corner: 1, Palette.cream, context)
    }
    lines(
      [(4.2, 8.9), (7.1, 11.7), (12.6, 5.6)].map { CGPoint(x: box.minX + $0.0, y: box.minY + $0.1) }, 1.9,
      Palette.cream, context)
  }

  /// Points to the right, and down once the kind is open.
  private func chevron(isOpen: Bool, at middle: CGPoint, _ context: CGContext) {
    let points = isOpen ? [(-3.5, -1.75), (0, 1.75), (3.5, -1.75)] : [(-1.75, -3.5), (1.75, 0), (-1.75, 3.5)]
    lines(points.map { CGPoint(x: middle.x + $0.0, y: middle.y + $0.1) }, 1.3, theme.margin.soft, context)
  }

  private func lines(_ points: [CGPoint], _ width: CGFloat, _ tint: Tint, _ context: CGContext) {
    context.setStrokeColor(tint.cgColor)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.addLines(between: points)
    context.strokePath()
  }
}
