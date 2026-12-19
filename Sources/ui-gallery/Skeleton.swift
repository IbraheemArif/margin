import CoreGraphics
import MarginUI

/// Finds the middle lines of a filled shape, to get pen strokes back from an outline.
struct Skeleton {
  private(set) var strokes: [InkStroke] = []

  init(of outline: CGPath, size: CGSize, fine: Double) {
    let width = Int(size.width * fine)
    let height = Int(size.height * fine)
    var grid = [UInt8](repeating: 0, count: width * height)
    grid.withUnsafeMutableBytes { bytes in
      guard
        let context = CGContext(
          data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return }
      context.translateBy(x: 0, y: CGFloat(height))
      context.scaleBy(x: fine, y: -fine)
      context.setFillColor(gray: 1, alpha: 1)
      context.addPath(outline)
      context.fillPath()
    }
    let inside = grid.map { $0 > 127 }
    let distance = Self.distance(inside, width: width, height: height)
    strokes = Self.walked(Self.thinned(inside, width: width), distance: distance, width: width, fine: fine)
  }

  /// How far each cell is from the outside.
  private static func distance(_ inside: [Bool], width: Int, height: Int) -> [Double] {
    var result = inside.map { $0 ? 1e6 : 0 }
    let diagonal = 2.0.squareRoot()
    for y in 1..<(height - 1) {
      for x in 1..<(width - 1) {
        let i = y * width + x
        result[i] = min(
          result[i], result[i - 1] + 1, result[i - width] + 1, result[i - width - 1] + diagonal,
          result[i - width + 1] + diagonal)
      }
    }
    for y in (1..<(height - 1)).reversed() {
      for x in (1..<(width - 1)).reversed() {
        let i = y * width + x
        result[i] = min(
          result[i], result[i + 1] + 1, result[i + width] + 1, result[i + width + 1] + diagonal,
          result[i + width - 1] + diagonal)
      }
    }
    return result
  }

  /// Takes cells off the edges until lines of one cell are left (Zhang and Suen).
  private static func thinned(_ inside: [Bool], width: Int) -> [Bool] {
    var cells = inside
    var left = cells.indices.filter { cells[$0] }
    let around = [-width, -width + 1, 1, width + 1, width, width - 1, -1, -width - 1]
    var hasChanged = true
    while hasChanged {
      hasChanged = false
      for phase in 0..<2 {
        let gone = left.filter { i in
          let n = around.map { cells[i + $0] }
          guard (2...6).contains(n.count { $0 }) else { return false }
          guard (0..<8).count(where: { !n[$0] && n[($0 + 1) % 8] }) == 1 else { return false }
          return phase == 0
            ? !(n[0] && n[2] && n[4]) && !(n[2] && n[4] && n[6])
            : !(n[0] && n[2] && n[6]) && !(n[0] && n[4] && n[6])
        }
        guard !gone.isEmpty else { continue }
        hasChanged = true
        for i in gone { cells[i] = false }
        left.removeAll { !cells[$0] }
      }
    }
    return cells
  }

  /// Walks along the lines until every step between two cells has been taken once. Where the name crosses itself a
  /// walk may take another way than the pen did, but together the walks cover all of it.
  private static func walked(
    _ cells: [Bool], distance: [Double], width: Int, fine: Double
  ) -> [InkStroke] {
    struct Step: Hashable {
      let low: Int
      let high: Int
      init(_ a: Int, _ b: Int) { (low, high) = (min(a, b), max(a, b)) }
    }
    /// Straight neighbours, and slanted ones that no straight one leads to.
    func neighbours(_ i: Int) -> [Int] {
      let straight = [-width, 1, width, -1].filter { cells[i + $0] }
      let slanted = [(-width, 1), (width, 1), (width, -1), (-width, -1)]
        .filter { cells[i + $0.0 + $0.1] && !cells[i + $0.0] && !cells[i + $0.1] }
        .map { $0.0 + $0.1 }
      return (straight + slanted).map { i + $0 }
    }
    var taken = Set<Step>()
    var strokes: [InkStroke] = []
    let all = cells.indices.filter { cells[$0] }
    // Ends first, so that the long lines stay whole.
    for start in all.filter({ neighbours($0).count == 1 }) + all {
      var line = [start]
      while let last = line.last, let next = neighbours(last).first(where: { !taken.contains(Step(last, $0)) }) {
        taken.insert(Step(last, next))
        line.append(next)
      }
      guard line.count > 1 else { continue }
      let kept = line.enumerated().filter { $0.offset % 7 == 0 || $0.offset == line.count - 1 }.map(\.element)
      strokes.append(
        InkStroke(
          points: kept.map {
            InkPoint(
              x: (Double($0 % width) + 0.5) / fine, y: (Double($0 / width) + 0.5) / fine,
              width: max(distance[$0] * 2 - 1, 1) / fine)
          }))
    }
    return strokes
  }
}
