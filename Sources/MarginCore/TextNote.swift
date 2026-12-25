import CoreGraphics
import CoreText
import Foundation

/// Words typed on a page. The lines break where the frame ends, and the frame is always as high as
/// the words need, so that none are cut off.
public struct TextNote: Equatable, Sendable, Codable {
  public static let usualSize: CGFloat = 12
  /// Narrow enough for a word, wide enough to get hold of.
  static let leastWidth: CGFloat = 24
  /// Near the edge of the paper a text moves away from it until it has this much room for a line.
  private static let leastRoom: CGFloat = 230
  /// What it keeps free at the edge when it breaks there.
  private static let edge: CGFloat = 12

  public var text: String { didSet { fit() } }
  /// Of the letters, in points.
  public var size: CGFloat { didSet { fit() } }
  /// On the page as it is seen.
  public internal(set) var frame: CGRect
  /// Which way the words run in the frame, if the page was turned under them.
  public internal(set) var turn = QuarterTurn.none
  /// It is as wide as its words, wherever it stands, and goes on in the next line where the paper
  /// ends. False once someone gave it a width.
  public internal(set) var followsWords = false
  /// If it matches the page, or was given a font.
  public var look: PrintLook? { didSet { fit() } }
  public var alignment = TextAlignment.left
  /// From one line to the next, if it isn't what the font asks for.
  public var pitch: CGFloat? { didSet { fit() } }
  /// What lies behind the words, so that they can be read over a picture.
  public var ground: PaperColour?

  public init(_ text: String, topLeft: CGPoint, width: CGFloat, size: CGFloat = usualSize, look: PrintLook? = nil) {
    self.text = text
    self.size = size
    self.look = look
    frame = CGRect(x: topLeft.x, y: topLeft.y, width: width, height: 0)
    fit()
  }

  /// Work that was kept before doesn't say `followsWords`. A text in it keeps the width it has.
  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    text = try values.decode(String.self, forKey: .text)
    size = try values.decode(CGFloat.self, forKey: .size)
    frame = try values.decode(CGRect.self, forKey: .frame)
    turn = try values.decode(QuarterTurn.self, forKey: .turn)
    followsWords = try values.decodeIfPresent(Bool.self, forKey: .followsWords) ?? false
    look = try values.decodeIfPresent(PrintLook.self, forKey: .look)
    alignment = try values.decodeIfPresent(TextAlignment.self, forKey: .alignment) ?? .left
    pitch = try values.decodeIfPresent(CGFloat.self, forKey: .pitch)
    ground = try values.decodeIfPresent(PaperColour.self, forKey: .ground)
  }

  var isUsable: Bool {
    !text.isEmpty && text.utf8.count <= Limits.textLength && Limits.textSize.contains(size)
      && look?.isUsable != false && pitch.map { (1...500).contains($0) } ?? true
  }

  /// Keeps the first line where it is and gives the frame the height the words need.
  mutating func fit() {
    let upright = frame.applying((-turn).aboutOrigin)
    guard Limits.textSize.contains(size), upright.width.isFinite, upright.width > 0 else { return }
    let height = Lettering.height(of: text, size: size, look, pitch: pitch, width: upright.width)
    frame = CGRect(
      x: upright.minX, y: upright.maxY - height, width: upright.width, height: height
    ).applying(turn.aboutOrigin)
  }
}

extension TextNote {
  /// The same text with other words, or with letters of another size.
  public func with(
    _ text: String? = nil, size: CGFloat? = nil, look: PrintLook?? = nil, on page: CGSize
  ) -> TextNote {
    var note = self
    if let look { note.look = look }
    if let size { note.size = size }
    if let text { note.text = text }
    return followsWords ? note.asWideAsItsWords(on: page) : note
  }

  func asWideAsItsWords(on page: CGSize) -> TextNote {
    let upright = frame.applying((-turn).aboutOrigin)
    let width = usualWidth(on: page)
    var note = self
    note.followsWords = true
    // Set anew it would be a hair off, and a drag back to where it was would be something to undo.
    guard abs(width - upright.width) > 0.01 else { return note }
    note.frame = CGRect(
      x: upright.minX, y: upright.minY, width: width, height: upright.height
    ).applying(turn.aboutOrigin)
    note.fit()
    return note
  }

  private func usualWidth(on page: CGSize) -> CGFloat {
    let paper = CGRect(origin: .zero, size: page).applying((-turn).aboutOrigin)
    let left = frame.applying((-turn).aboutOrigin).minX
    let room = max(paper.maxX - left - Self.edge, min(Self.leastRoom, paper.width))
    return min(max(Lettering.width(of: text, size: size, look), size), room)
  }

  /// The same, but as wide as its words from now on, with its beginning where it is.
  public func growing(on page: CGSize) -> TextNote { asWideAsItsWords(on: page) }

  /// Whether all of it can lie on a page.
  public func fits(on page: CGSize) -> Bool {
    frame.width <= page.width && frame.height <= page.height
  }

  /// Where it is meant when someone points at it: its lines, each with the room for one more letter.
  /// Its frame can be a lot larger than its words.
  public var lineAreas: [CGRect] { letterPlaces.lineAreas }
}

/// The one font for everything people type, and how it is set.
///
/// Whoever works out where the letters of an answer go has to measure them with this font.
public enum Lettering {
  public static func font(ofSize size: CGFloat) -> CTFont {
    CTFontCreateUIFontForLanguage(.system, size, nil)
      ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
  }

  static func height(of text: String, size: CGFloat, _ look: PrintLook? = nil, pitch: CGFloat? = nil, width: CGFloat)
    -> CGFloat
  {
    let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
      framesetter(text, size: size, look, pitch: pitch, colour: nil), CFRange(), nil,
      CGSize(width: width, height: .greatestFiniteMagnitude), nil)
    // A little more than that, or rounding can make Core Text leave out the last line.
    return ceil(fitted.height) + 4
  }

  /// How far some letters of a line reach from where it begins: with the ring of an *Å* and the end of a slanted *f*.
  static func reach(of letters: Range<Int>, in line: CTLine) -> CGRect {
    let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
    return runs.reduce(CGRect.null) { reach, run in
      let count = CTRunGetGlyphCount(run)
      let attributes = CTRunGetAttributes(run) as? [CFString: AnyObject] ?? [:]
      // Another one than was asked for where that one has no such letter.
      guard count > 0, let font = attributes[kCTFontAttributeName], CFGetTypeID(font) == CTFontGetTypeID() else {
        return reach
      }
      var glyphs = [CGGlyph](repeating: 0, count: count)
      var places = [CGPoint](repeating: .zero, count: count)
      var indices = [CFIndex](repeating: 0, count: count)
      var shapes = [CGRect](repeating: .null, count: count)
      CTRunGetGlyphs(run, CFRange(), &glyphs)
      CTRunGetPositions(run, CFRange(), &places)
      CTRunGetStringIndices(run, CFRange(), &indices)
      CTFontGetBoundingRectsForGlyphs(unsafeDowncast(font, to: CTFont.self), .horizontal, glyphs, &shapes, count)
      return (0..<count).filter { letters.contains(indices[$0]) && !shapes[$0].isEmpty }.reduce(reach) {
        $0.union(shapes[$1].offsetBy(dx: places[$1].x, dy: places[$1].y))
      }
    }
  }

  /// The width of the longest line, if none is broken.
  static func width(of text: String, size: CGFloat, _ look: PrintLook? = nil) -> CGFloat {
    let longest = text.split(whereSeparator: \.isNewline).map { line in
      CTLineGetTypographicBounds(
        CTLineCreateWithAttributedString(attributed(String(line), size: size, look, colour: nil)), nil,
        nil, nil)
    }.max()
    // A hair more, or rounding can make Core Text break the line after all.
    return ceil(longest ?? 0) + 1
  }

  static func framesetter(
    _ text: String, size: CGFloat, _ look: PrintLook? = nil, _ alignment: TextAlignment = .left,
    pitch: CGFloat? = nil, colour: CGColor?
  ) -> CTFramesetter {
    CTFramesetterCreateWithAttributedString(attributed(text, size: size, look, alignment, pitch: pitch, colour: colour))
  }

  static func attributed(
    _ text: String, size: CGFloat, _ look: PrintLook? = nil, _ alignment: TextAlignment = .left,
    pitch: CGFloat? = nil, colour: CGColor?
  ) -> CFAttributedString {
    var attributes: [CFString: Any] = [kCTFontAttributeName: font(ofSize: size, look)]
    attributes[kCTForegroundColorAttributeName] = colour
    if alignment != .left || pitch != nil { attributes[kCTParagraphStyleAttributeName] = style(alignment, pitch) }
    return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
  }

  private static func style(_ alignment: TextAlignment, _ pitch: CGFloat?) -> CTParagraphStyle {
    var value = alignment.coreText
    var height = pitch ?? 0
    return withUnsafePointer(to: &value) { value in
      withUnsafePointer(to: &height) { height in
        var settings = [
          CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: value)
        ]
        if pitch != nil {
          for spec in [CTParagraphStyleSpecifier.minimumLineHeight, .maximumLineHeight] {
            settings.append(CTParagraphStyleSetting(spec: spec, valueSize: MemoryLayout<CGFloat>.size, value: height))
          }
        }
        return CTParagraphStyleCreate(settings, settings.count)
      }
    }
  }
}
