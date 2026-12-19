import CoreGraphics
import Foundation

/// Reads the path strings of the drawing, so an icon in the app is the same line as in the design.
///
/// It knows the commands the drawing uses: M, L, H, V, C, S, Q and Z, in both cases.
public enum PathData {
  /// Returns nil when the text is not a path, so a slip in an icon fails a test and not a person.
  public static func path(_ text: String) -> CGPath? {
    var reader = Reader(text)
    let path = CGMutablePath()
    var command: Character?
    var start = CGPoint.zero
    var hasPoint = false
    /// The last control point of a curve, which S carries on from.
    var control: CGPoint?

    while !reader.isAtEnd {
      if let letter = reader.command() {
        command = letter
      } else if command == nil || command == "Z" || command == "z" {
        return nil
      }
      guard let current = command, hasPoint || current == "M" || current == "m" else { return nil }
      let origin = current.isLowercase && hasPoint ? path.currentPoint : .zero

      switch current {
      case "M", "m":
        guard let point = reader.point(from: origin) else { return nil }
        path.move(to: point)
        start = point
        hasPoint = true
        // Further pairs after a move are lines.
        command = current == "M" ? "L" : "l"
      case "L", "l":
        guard let point = reader.point(from: origin) else { return nil }
        path.addLine(to: point)
      case "H", "h":
        guard let x = reader.number() else { return nil }
        path.addLine(to: CGPoint(x: origin.x + x, y: path.currentPoint.y))
      case "V", "v":
        guard let y = reader.number() else { return nil }
        path.addLine(to: CGPoint(x: path.currentPoint.x, y: origin.y + y))
      case "C", "c":
        guard let first = reader.point(from: origin), let second = reader.point(from: origin),
          let end = reader.point(from: origin)
        else { return nil }
        path.addCurve(to: end, control1: first, control2: second)
        control = second
        continue
      case "S", "s":
        guard let second = reader.point(from: origin), let end = reader.point(from: origin) else { return nil }
        let here = path.currentPoint
        let first = control.map { CGPoint(x: 2 * here.x - $0.x, y: 2 * here.y - $0.y) } ?? here
        path.addCurve(to: end, control1: first, control2: second)
        control = second
        continue
      case "Q", "q":
        guard let control = reader.point(from: origin), let end = reader.point(from: origin) else { return nil }
        path.addQuadCurve(to: end, control: control)
      case "Z", "z":
        path.closeSubpath()
        path.move(to: start)
      default:
        return nil
      }
      control = nil
    }
    return hasPoint ? path : nil
  }

  private struct Reader {
    private let text: [Character]
    private var index = 0

    init(_ text: String) {
      self.text = Array(text)
      skipSpace()
    }

    var isAtEnd: Bool { index >= text.count }

    mutating func command() -> Character? {
      guard !isAtEnd, text[index].isLetter else { return nil }
      defer {
        index += 1
        skipSpace()
      }
      return text[index]
    }

    mutating func point(from origin: CGPoint) -> CGPoint? {
      guard let x = number(), let y = number() else { return nil }
      return CGPoint(x: origin.x + x, y: origin.y + y)
    }

    /// Numbers may touch: `-6.6-5` is two of them, and so is `.2.4`.
    mutating func number() -> CGFloat? {
      let start = index
      if !isAtEnd, text[index] == "-" || text[index] == "+" { index += 1 }
      var hasDot = false
      while !isAtEnd, text[index].isNumber || (text[index] == "." && !hasDot) {
        if text[index] == "." { hasDot = true }
        index += 1
      }
      defer { skipSpace() }
      return Double(String(text[start..<index])).map { CGFloat($0) }
    }

    private mutating func skipSpace() {
      while !isAtEnd, text[index].isWhitespace || text[index] == "," { index += 1 }
    }
  }
}
