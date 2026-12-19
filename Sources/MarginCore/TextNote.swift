import CoreGraphics
import CoreText
import Foundation

/// Words typed on a page. The lines break where the frame ends, and the frame is always as high as
/// the words need, so that none are cut off.
public struct TextNote: Equatable, Sendable, Codable {
  public static let usualSize: CGFloat = 12
  /// Narrow enough for a word, wide enough to get hold of.
  static let leastWidth: CGFloat = 24

  public var text: String { didSet { fit() } }
  /// Of the letters, in points.
  public var size: CGFloat { didSet { fit() } }
  /// On the page as it is seen.
  public internal(set) var frame: CGRect
  /// Which way the words run in the frame, if the page was turned under them.
  public internal(set) var turn = QuarterTurn.none

  public init(_ text: String, topLeft: CGPoint, width: CGFloat, size: CGFloat = usualSize) {
    self.text = text
    self.size = size
    frame = CGRect(x: topLeft.x, y: topLeft.y, width: width, height: 0)
    fit()
  }

  var isUsable: Bool {
    !text.isEmpty && text.utf8.count <= Limits.textLength && Limits.textSize.contains(size)
  }

  /// Keeps the first line where it is and gives the frame the height the words need.
  mutating func fit() {
    let upright = frame.applying((-turn).aboutOrigin)
    guard Limits.textSize.contains(size), upright.width.isFinite, upright.width > 0 else { return }
    let height = Lettering.height(of: text, size: size, width: upright.width)
    frame = CGRect(
      x: upright.minX, y: upright.maxY - height, width: upright.width, height: height
    ).applying(turn.aboutOrigin)
  }
}

/// The one font for everything people type, and how it is set.
///
/// Whoever works out where the letters of an answer go has to measure them with this font.
public enum Lettering {
  public static func font(ofSize size: CGFloat) -> CTFont {
    CTFontCreateUIFontForLanguage(.system, size, nil)
      ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
  }

  static func height(of text: String, size: CGFloat, width: CGFloat) -> CGFloat {
    let fitted = CTFramesetterSuggestFrameSizeWithConstraints(
      framesetter(text, size: size, colour: nil), CFRange(), nil,
      CGSize(width: width, height: .greatestFiniteMagnitude), nil)
    // A little more than that, or rounding can make Core Text leave out the last line.
    return ceil(fitted.height) + 4
  }

  static func framesetter(_ text: String, size: CGFloat, colour: CGColor?) -> CTFramesetter {
    CTFramesetterCreateWithAttributedString(attributed(text, size: size, colour: colour))
  }

  static func attributed(_ text: String, size: CGFloat, colour: CGColor?) -> CFAttributedString {
    var attributes: [CFString: Any] = [kCTFontAttributeName: font(ofSize: size)]
    attributes[kCTForegroundColorAttributeName] = colour
    return CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)
  }
}
