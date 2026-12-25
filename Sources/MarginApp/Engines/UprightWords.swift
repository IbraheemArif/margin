import CoreGraphics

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

  func applying(_ turn: CGAffineTransform) -> [PageWord] {
    map { word in
      var word = word
      word.area = word.area.applying(turn)
      word.more = word.more.map { $0.applying(turn) }
      return word
    }
  }
}
