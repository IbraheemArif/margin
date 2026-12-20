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

  public init(font: String? = nil, colour: PaperColour? = nil) {
    self.font = font
    self.colour = colour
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
    guard let name = look?.font, isInstalled(name) else { return font(ofSize: size) }
    return CTFontCreateWithName(name as CFString, size, nil)
  }
}
