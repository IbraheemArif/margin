import CoreGraphics
import CoreText
import Foundation

/// A word that stands on a page as if it had been stamped there, or large and pale across all of it.
public struct Stamp: Equatable, Sendable, Codable {
  public var text: String
  /// All of it lies in here, however it is slanted.
  public var rect: CGRect
  /// How far its words rise to the right, in radians.
  public var angle: CGFloat
  public var hasFrame: Bool
  /// From 0 to 1. A word across the page must not hide what is under it.
  public var strength: CGFloat
  public internal(set) var turn = QuarterTurn.none
  /// Its font, if not the one of stamps.
  public var look: PrintLook?

  public init(_ text: String, in rect: CGRect, angle: CGFloat = 0, hasFrame: Bool = true, strength: CGFloat = 0.85) {
    self.text = text
    self.rect = rect
    self.angle = angle
    self.hasFrame = hasFrame
    self.strength = strength
  }

  /// A stamp with its middle at a point, as large as stamps are.
  public static func usual(_ text: String, at middle: CGPoint) -> Stamp {
    let word = size(of: text, height: 22)
    let angle = CGFloat.pi / 22
    let room = CGSize(width: word.width + 22, height: word.height + 12)
    let box = CGSize(
      width: room.width * cos(angle) + room.height * sin(angle),
      height: room.width * sin(angle) + room.height * cos(angle))
    return Stamp(
      text, in: CGRect(x: middle.x - box.width / 2, y: middle.y - box.height / 2, width: box.width, height: box.height),
      angle: angle)
  }

  /// Large and pale from one corner of a page towards the other.
  public static func across(_ page: CGSize, _ text: String) -> Stamp {
    let area = CGRect(origin: .zero, size: page).insetBy(dx: page.width * 0.08, dy: page.height * 0.08)
    return Stamp(text, in: area, angle: atan2(area.height, area.width), hasFrame: false, strength: 0.08)
  }

  private static func font(_ size: CGFloat, _ look: PrintLook?) -> CTFont {
    look.map { Lettering.font(ofSize: size, $0) } ?? CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
  }

  private static func line(_ text: String, _ size: CGFloat, _ look: PrintLook?, _ colour: CGColor?) -> CTLine {
    var attributes: [CFString: Any] = [kCTFontAttributeName: font(size, look), kCTKernAttributeName: size * 0.06]
    attributes[kCTForegroundColorAttributeName] = colour
    return CTLineCreateWithAttributedString(
      CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary))
  }

  /// Of the word itself, with capitals of this height.
  private static func size(of text: String, height: CGFloat, _ look: PrintLook? = nil) -> CGSize {
    let size = height / capitals(look)
    return CGSize(
      width: CGFloat(CTLineGetTypographicBounds(line(text, size, look, nil), nil, nil, nil)), height: height)
  }

  /// How high capitals are, for each point of the size of the letters.
  private static func capitals(_ look: PrintLook?) -> CGFloat { max(CTFontGetCapHeight(font(100, look)) / 100, 0.1) }

  /// What `rect` has to be for letters of `size` points, or for letters as large as fit in it now.
  func box(ofSize size: CGFloat?) -> CGSize {
    let word = Self.size(of: text, height: 100, look)
    let edge = hasFrame ? CGSize(width: 100, height: 55) : .zero
    let whole = CGSize(width: word.width + edge.width, height: word.height + edge.height)
    let (sine, cosine) = (abs(sin(angle)), abs(cos(angle)))
    let wide = max(whole.width * cosine + whole.height * sine, 1)
    let high = max(whole.width * sine + whole.height * cosine, 1)
    let scale = size.map { $0 * Self.capitals(look) / 100 } ?? min(rect.width / wide, rect.height / high)
    return CGSize(width: wide * scale, height: high * scale)
  }

  func draw(in context: CGContext, colour: CGColor) {
    let box = turn.size(rect.size)
    context.concatenate(turn.placing(box, in: rect))
    context.setAlpha(strength)
    // The word and its frame are one thing, and no darker where they meet.
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    defer { context.endTransparencyLayer() }
    context.translateBy(x: box.width / 2, y: box.height / 2)
    context.rotate(by: angle)
    let (sine, cosine) = (abs(sin(angle)), abs(cos(angle)))
    let word = Self.size(of: text, height: 100, look)
    let edge = hasFrame ? CGSize(width: 100, height: 55) : .zero
    let whole = CGSize(width: word.width + edge.width, height: word.height + edge.height)
    // As large as it can be with all of it in the box.
    let scale = min(
      box.width / (whole.width * cosine + whole.height * sine),
      box.height / (whole.width * sine + whole.height * cosine))
    context.scaleBy(x: scale, y: scale)
    let size = 100 / Self.capitals(look)
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: -word.width / 2, y: -word.height / 2)
    CTLineDraw(Self.line(text, size, look, colour), context)
    guard hasFrame else { return }
    context.setLineWidth(9)
    context.setStrokeColor(colour)
    let frame = CGRect(x: -whole.width / 2, y: -whole.height / 2, width: whole.width, height: whole.height)
    let outline = CGMutablePath()
    outline.addContinuousCorners(of: frame.insetBy(dx: 5, dy: 5), radius: 18)
    outline.closeSubpath()
    context.addPath(outline)
    context.strokePath()
  }

  var isUsable: Bool {
    !text.isEmpty && text.utf8.count <= Limits.nameLength && angle.isFinite && (0...1).contains(strength)
      && look?.isUsable != false
  }
}
