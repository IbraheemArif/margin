import CoreGraphics
import MarginCore

extension [PageWord] {
  /// Turns them so that most lines run from left to right.
  var upright: CGAffineTransform {
    var ways = [0, 0, 0, 0]
    for (a, b) in zip(self, dropFirst()) where a.line == b.line {
      let (across, up) = (b.area.midX - a.area.midX, b.area.midY - a.area.midY)
      ways[abs(across) >= abs(up) ? across >= 0 ? 0 : 2 : up >= 0 ? 1 : 3] += 1
    }
    return switch ways.indices.max(by: { (ways[$0], $1) < (ways[$1], $0) }) ?? 0 {
    case 1: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
    case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
    case 3: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
    default: .identity
    }
  }

  func applying(_ move: CGAffineTransform) -> [PageWord] { map { $0.applying(move) } }
}

extension PageWord {
  /// The same word somewhere else: turned, laid upright or moved. How far its letters reach goes along, or the black over
  /// it would lie where they were. This is the only way to move a word.
  func applying(_ move: CGAffineTransform) -> PageWord {
    var word = self
    word.area = area.applying(move)
    word.more = more.map { $0.applying(move) }
    word.sizes = sizes.map { WordPart(area: $0.area.applying(move), letters: $0.letters?.applying(move)) }
    word.letters = letters?.applying(move)
    return word
  }
}
