import CoreGraphics
import Foundation

/// Puts recognised lines into the order a person reads them: down one column, then down the next.
enum ReadingOrder {
  /// `rects` are in points with y going up. Returns their indexes in reading order.
  static func of(_ rects: [CGRect]) -> [Int] {
    order(Array(rects.indices), rects, depth: 0)
  }

  private static func order(_ lines: [Int], _ rects: [CGRect], depth: Int) -> [Int] {
    guard lines.count > 1 else { return lines }
    let heights = lines.map { rects[$0].height }.sorted()
    let height = max(heights[heights.count / 2], 1)
    // Deeply nested layouts don't exist on real pages, only in files made to exhaust the reader.
    guard depth < 60 else { return rows(lines, rects) }

    if let cut = widestGap(lines.map { (rects[$0].minX, rects[$0].maxX) }), cut.width > height * 0.8 {
      let left = lines.filter { rects[$0].midX < cut.middle }
      let right = lines.filter { rects[$0].midX >= cut.middle }
      if isColumn(left, rects, height), isColumn(right, rects, height) {
        return order(left, rects, depth: depth + 1) + order(right, rects, depth: depth + 1)
      }
    }
    if let cut = widestGap(lines.map { (rects[$0].minY, rects[$0].maxY) }), cut.width > 0 {
      let upper = lines.filter { rects[$0].midY >= cut.middle }
      let lower = lines.filter { rects[$0].midY < cut.middle }
      if !upper.isEmpty, !lower.isEmpty {
        return order(upper, rects, depth: depth + 1) + order(lower, rects, depth: depth + 1)
      }
    }
    return rows(lines, rects)
  }

  /// Running text fills its column. The cells of a table don't, and those are read across instead.
  private static func isColumn(_ lines: [Int], _ rects: [CGRect], _ height: CGFloat) -> Bool {
    guard lines.count >= 3 else { return false }
    let width = (lines.map { rects[$0].maxX }.max() ?? 0) - (lines.map { rects[$0].minX }.min() ?? 0)
    let widths = lines.map { rects[$0].width }.sorted()
    return width > height * 8 && widths[widths.count / 2] > width * 0.6
  }

  private static func widestGap(_ spans: [(CGFloat, CGFloat)]) -> (middle: CGFloat, width: CGFloat)? {
    var best: (middle: CGFloat, width: CGFloat)?
    var end: CGFloat?
    for span in spans.sorted(by: { $0.0 < $1.0 }) {
      if let end, span.0 - end > best?.width ?? 0 { best = ((span.0 + end) / 2, span.0 - end) }
      end = max(end ?? span.1, span.1)
    }
    return best
  }

  private static func rows(_ lines: [Int], _ rects: [CGRect]) -> [Int] {
    var rows: [[Int]] = []
    for line in lines.sorted(by: { rects[$0].midY > rects[$1].midY }) {
      if let first = rows.last?.first, abs(rects[first].midY - rects[line].midY) < rects[first].height * 0.5 {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }
    return rows.flatMap { $0.sorted { rects[$0].minX < rects[$1].minX } }
  }
}
