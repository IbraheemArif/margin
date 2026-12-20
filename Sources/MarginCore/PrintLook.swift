import CoreGraphics
import CoreText
import Foundation
import os

/// How typed letters look, if not like the Mac's own: so that they match what is printed on the page.
public struct PrintLook: Equatable, Hashable, Sendable, Codable {
  /// The PostScript name of a font on this Mac. Without it, or if it is gone, the Mac's own font is used.
  public var font: String?
  /// Instead of one of the inks.
  public var colour: PaperColour?
  /// Nil leaves the font as it is, also if its name says that it is bold.
  public var isBold: Bool?
  public var isItalic: Bool?

  public init(font: String? = nil, colour: PaperColour? = nil, isBold: Bool? = nil, isItalic: Bool? = nil) {
    self.font = font
    self.colour = colour
    self.isBold = isBold
    self.isItalic = isItalic
  }

  /// Work that was kept can say anything.
  var isUsable: Bool { (font?.utf8.count ?? 0) <= Limits.nameLength }
}

extension Lettering {
  /// Which of the names that were asked for are fonts on this Mac. Core Text takes any name and gives another font.
  private static let known = OSAllocatedUnfairLock<[String: Bool]>(initialState: [:])

  public static func isInstalled(_ name: String) -> Bool {
    if let isKnown = known.withLock({ $0[name] }) { return isKnown }
    let font = CTFontCreateWithName(name as CFString, 12, nil)
    let isThere = CTFontCopyPostScriptName(font) as String == name
    known.withLock {
      // A file can name as many as it likes.
      if $0.count > 500 { $0 = [:] }
      $0[name] = isThere
    }
    return isThere
  }

  public static func font(ofSize size: CGFloat, _ look: PrintLook?) -> CTFont {
    let base =
      look?.font.flatMap { isInstalled($0) ? CTFontCreateWithName($0 as CFString, size, nil) : nil }
      ?? font(ofSize: size)
    var asked: CTFontSymbolicTraits = []
    var meant: CTFontSymbolicTraits = []
    for (isOn, trait) in [(look?.isBold, CTFontSymbolicTraits.traitBold), (look?.isItalic, .traitItalic)] {
      guard let isOn else { continue }
      meant.insert(trait)
      if isOn { asked.insert(trait) }
    }
    guard !meant.isEmpty else { return base }
    // Some fonts have no bold or no italic, and stay as they are.
    return CTFontCreateCopyWithSymbolicTraits(base, size, nil, asked, meant) ?? base
  }
}

/// Where the lines of a text begin or end.
public enum TextAlignment: String, Sendable, Codable, CaseIterable {
  case left, centre, right

  var coreText: CTTextAlignment {
    switch self {
    case .left: .natural
    case .centre: .center
    case .right: .right
    }
  }
}
