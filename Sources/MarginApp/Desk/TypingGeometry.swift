import CoreGraphics
import MarginCore

/// Where the letters being typed are, as they are drawn: for the caret, the selection and clicks.
enum TypingGeometry {
  case note(LetterPlaces)
  /// Where the caret is before each letter of an answer.
  case answer([CGRect], area: CGRect)

  func caret(before index: Int) -> CGRect? {
    switch self {
    case .note(let places):
      let caret = places.caret(before: index)
      return caret.isNull ? nil : caret
    case .answer(let carets, _):
      return carets.isEmpty ? nil : carets[min(max(index, 0), carets.count - 1)]
    }
  }

  func areas(of letters: Range<Int>) -> [CGRect] {
    switch self {
    case .note(let places): return places.areas(of: letters)
    case .answer(let carets, _):
      guard !carets.isEmpty else { return [] }
      var areas: [CGRect] = []
      for index in letters where index + 1 < carets.count {
        let (here, next) = (carets[index], carets[index + 1])
        // In a comb every letter has a square to itself, and in a block the next can be lines away.
        let piece = here.union(next)
        guard piece.height <= here.height + 1 || piece.width <= here.width + 1 else { continue }
        if let last = areas.last, last.maxX >= piece.minX - 0.5, last.minY == piece.minY {
          areas[areas.count - 1] = last.union(piece)
        } else {
          areas.append(piece)
        }
      }
      return areas
    }
  }

  func index(at point: CGPoint) -> Int {
    switch self {
    case .note(let places): return places.index(at: point)
    case .answer(let carets, _):
      return carets.indices.min { a, b in
        Self.distance(carets[a], point) < Self.distance(carets[b], point)
      } ?? 0
    }
  }

  /// Being on the right line matters more than being near.
  private static func distance(_ caret: CGRect, _ point: CGPoint) -> CGFloat {
    let up = max(caret.minY - point.y, point.y - caret.maxY, 0)
    let across = max(caret.minX - point.x, point.x - caret.maxX, 0)
    return caret.width > caret.height ? up + across * 8 : across + up * 8
  }
}
