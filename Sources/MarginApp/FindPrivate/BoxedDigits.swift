import CoreGraphics
import Foundation
import MarginUI

/// Digits that each have a box of their own, or a box for each group of them, as on a tax form. They are one number if a
/// label beside them, over them or under them asks for one.
enum BoxedDigits {
  /// Something on a page that can be one of the boxes.
  struct Part {
    let text: String
    let area: CGRect
    /// What its blank asks for, if somebody wrote it in one.
    var asked: String? = nil

    fileprivate var digits: Int { text.count(where: \.isNumber) }
    fileprivate var isBox: Bool {
      !area.isEmpty && area.height < tallest && text.allSatisfy { ("0"..."9").contains($0) || "-‐‑‒–—−. ".contains($0) }
    }
  }

  /// No box for a digit is higher.
  private static let tallest: CGFloat = 60

  /// Which parts belong together, from left to right.
  static func rows(among parts: [Part]) -> [[Int]] {
    let boxes = parts.indices.filter { parts[$0].isBox }
    guard boxes.count > 1 else { return [] }
    var rows: [[Int]] = []
    // A page can have thousands of them, so only the rows at about the same height are looked through.
    var near: [CGFloat: [Int]] = [:]
    for index in boxes.sorted(by: { (parts[$0].area.minX, $0) < (parts[$1].area.minX, $1) }) {
      let area = parts[index].area
      let level = (area.midY / tallest).rounded()
      let row = [level - 1, level, level + 1].flatMap { near[$0] ?? [] }.filter { row in
        let last = parts[rows[row][rows[row].count - 1]].area
        let height = max(last.height, area.height)
        return abs(last.midY - area.midY) < height * 0.5 && area.minX - last.maxX < height * 3.5
      }.min()
      if let row {
        rows[row].append(index)
      } else {
        near[level, default: []].append(rows.count)
        rows.append([index])
      }
    }
    // Only the usual nine. Anything else in a row could be the columns of a table.
    rows = rows.filter { row in row.count > 1 && row.reduce(0) { $0 + parts[$1].digits } == 9 }
    guard !rows.isEmpty else { return [] }
    let labels = parts.compactMap { part -> (isTax: Bool, area: CGRect)? in
      guard part.text.count < 80, !part.isBox else { return nil }
      return isTax(part.text).map { ($0, part.area) }
    }
    return rows.filter { row in
      let asked = row.compactMap { parts[$0].asked.flatMap(isTax) }
      if let first = asked.first { return first }
      let area = row.reduce(CGRect.null) { $0.union(parts[$1].area) }
      let nearest = labels.compactMap { label in distance(from: label.area, to: area).map { (label.isTax, $0) } }
        .min { $0.1 < $1.1 }
      return nearest?.0 == true
    }
  }

  /// Nil if it asks for nothing.
  private static func isTax(_ text: String) -> Bool? {
    let tokens = text.split(whereSeparator: \.isWhitespace).map { Token(String($0), in: .zero, line: 0) }
    let answers = AskedFor.labels(in: tokens[...]).map(\.answer)
    return answers.isEmpty ? nil : answers.contains(.kind(.tax))
  }

  /// How far a label is, if it can be about what stands in an area. One before it on its line comes first, then the one
  /// over it, and then the one under it.
  private static func distance(from label: CGRect, to area: CGRect) -> CGFloat? {
    if abs(label.midY - area.midY) < max(label.height, area.height) * 0.6, label.maxX <= area.minX + 2 {
      let gap = area.minX - label.maxX
      return gap < 220 ? gap : nil
    }
    guard label.minX - 24 < area.maxX, label.maxX > area.minX - 24 else { return nil }
    let isOver = label.midY > area.midY
    let gap = isOver ? label.minY - area.maxY : area.minY - label.maxY
    return gap > -4 && gap < max(label.height * 1.6, 18) ? (isOver ? 1_000 : 2_000) + gap : nil
  }
}
