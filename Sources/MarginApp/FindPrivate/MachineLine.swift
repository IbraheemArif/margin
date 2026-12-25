import CoreGraphics
import Foundation

/// The lines at the foot of a passport or an identity card that a machine reads. Every sign in them has its place, and all of
/// them are equally wide, so each part of a line can be covered by itself.
enum MachineLine {
  enum Field: Sendable { case family, given, number, birth, other }

  /// The lines of each kind of document: how long they are, how they begin and what stands where.
  private static let kinds: [(length: Int, begins: Finder, fields: [(Range<Int>, Field)])] = [
    // A passport, first and second line.
    (44, Finder(#"^P[A-Z<][A-Z<]{3}[A-Z<]+$"#), []),
    (
      44, Finder(#"^[A-Z0-9<]{9}[0-9<][A-Z<]{3}\d{6}"#),
      [(0..<9, .number), (9..<13, .other), (13..<19, .birth), (19..<28, .other), (28..<42, .number), (42..<44, .other)]
    ),
    // A visa or a smaller passport.
    (36, Finder(#"^[A-Z][A-Z<][A-Z<]{3}[A-Z<]+$"#), []),
    (
      36, Finder(#"^[A-Z0-9<]{9}[0-9<][A-Z<]{3}\d{6}"#),
      [(0..<9, .number), (9..<13, .other), (13..<19, .birth), (19..<28, .other), (28..<35, .number), (35..<36, .other)]
    ),
    // A card, in three lines.
    (
      30, Finder(#"^[ACI][A-Z<][A-Z<]{3}[A-Z0-9<]{9}"#),
      [(0..<5, .other), (5..<14, .number), (14..<15, .other), (15..<30, .number)]
    ),
    (
      30, Finder(#"^\d{6}[0-9<][MFX<]\d{6}"#),
      [(0..<6, .birth), (6..<18, .other), (18..<29, .number), (29..<30, .other)]
    ),
    (30, Finder(#"^[A-Z<]+<<[A-Z<]+$"#), []),
  ]

  /// Nil if it is an ordinary word.
  static func tokens(of word: PageWord) -> [Token]? {
    guard word.text.count > 27, word.text.count < 47, word.text.contains("<") else { return nil }
    let letters = Array(word.text)
    // Whoever reads a picture gets the row of signs at the end wrong now and then.
    guard let kind = kinds.first(where: { abs($0.length - letters.count) < 3 && $0.begins.isIn(word.text) }) else {
      return nil
    }
    let fields = kind.fields.isEmpty ? names(in: letters, hasState: kind.length > 30) : kind.fields
    return fields.compactMap { range, field in
      let range = range.clamped(to: 0..<letters.count)
      // What says nothing stands beside it: *<<<<*
      let part = letters[range]
      guard let first = part.firstIndex(where: { $0 != "<" }), let last = part.lastIndex(where: { $0 != "<" }) else {
        return nil
      }
      let width = word.area.width / CGFloat(letters.count)
      let area = CGRect(
        x: word.area.minX + width * CGFloat(first), y: word.area.minY, width: width * CGFloat(last + 1 - first),
        height: word.area.height)
      let said = String(letters[first...last]).replacing("<", with: "-")
      // On a scan nobody can say more than that all of them are equally wide.
      var token =
        word.letters == nil
        ? Token(said, in: area, line: word.line) : Token(said, of: word, in: area, letters: first..<last + 1)
      token.field = field
      return token
    }
  }

  /// *P<UTOMILLER<<ANNA<MARIA<<<<*
  private static func names(in letters: [Character], hasState: Bool) -> [(Range<Int>, Field)] {
    let start = hasState ? 5 : 0
    guard
      let end = letters.indices.dropFirst(start).first(where: {
        $0 + 1 < letters.count && letters[$0] == "<" && letters[$0 + 1] == "<"
      })
    else { return [(0..<letters.count, .other)] }
    return (hasState ? [(0..<5, .other)] : []) + [(start..<end, .family), (end..<letters.count, .given)]
  }
}
