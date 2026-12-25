import CoreGraphics

/// Puts blanks in the order a person would fill them in: along each row, but one column after another
/// where the page really has columns.
enum ReadingOrder {
  struct Item {
    var rect: CGRect
    /// The blank and its label together.
    var extent: CGRect
  }

  /// The positions of `items` in reading order. `walls` are printed lines from top to bottom that part the page.
  static func order(_ items: [Item], walls: [CGRect] = []) -> [Int] {
    // Two boxes with one label between them have the same extent, so they go in by where they start.
    let start = items.indices.sorted { items[$0].rect.minX < items[$1].rect.minX }
    return order(start, items, walls: walls)
  }

  /// One side of a wall after the other, whatever is level with what.
  private static func order(_ items: [Int], _ all: [Item], walls: [CGRect]) -> [Int] {
    for (place, wall) in walls.enumerated() {
      let beside = items.filter { all[$0].rect.midY > wall.minY && all[$0].rect.midY < wall.maxY }
      let left = beside.filter { all[$0].rect.maxX <= wall.maxX + 1 }
      let right = beside.filter { all[$0].rect.minX >= wall.minX - 1 }
      guard left.count >= 2, right.count >= 2, left.count + right.count == beside.count else { continue }
      let rest = Array(walls[(place + 1)...])
      let above = items.filter { all[$0].rect.midY >= wall.maxY }
      let below = items.filter { all[$0].rect.midY <= wall.minY }
      return [above, left, right, below].flatMap { order($0, all, walls: rest) }
    }
    return order(items, all, depth: 0)
  }

  private static func order(_ items: [Int], _ all: [Item], depth: Int) -> [Int] {
    guard items.count > 2, depth < 24 else { return rows(items, all) }
    let area = items.reduce(CGRect.null) { $0.union(all[$1].extent) }

    if let gutter = gutter(items, all, in: area) {
      let last = closingRow(items, all, across: gutter)
      let left = items.filter { all[$0].extent.midX < gutter && !last.contains($0) }
      let right = items.filter { all[$0].extent.midX >= gutter && !last.contains($0) }
      return order(left, all, depth: depth + 1) + order(right, all, depth: depth + 1) + rows(last, all)
    }
    // Something wide divides what is above it from what is below.
    let wide = items.filter { all[$0].extent.width > area.width * 0.6 }
      .min { abs(all[$0].extent.midY - area.midY) < abs(all[$1].extent.midY - area.midY) }
    if let wide {
      let same = items.filter { areLevel(all[$0], all[wide]) }
      let rest = items.filter { !same.contains($0) }
      let above = rest.filter { all[$0].extent.midY >= all[wide].extent.midY }
      let below = rest.filter { all[$0].extent.midY < all[wide].extent.midY }
      if !above.isEmpty || !below.isEmpty {
        return order(above, all, depth: depth + 1) + rows(same, all) + order(below, all, depth: depth + 1)
      }
    }
    return rows(items, all)
  }

  /// An upright gap between two columns whose rows don't line up.
  private static func gutter(_ items: [Int], _ all: [Item], in area: CGRect) -> CGFloat? {
    // Nobody puts this many blanks on a page, and comparing them all with each other would take too long.
    guard items.count <= 800 else { return nil }
    let sorted = items.sorted { all[$0].extent.minX < all[$1].extent.minX }
    var reach = -CGFloat.infinity
    for (place, item) in sorted.enumerated() {
      let start = all[item].extent.minX
      if place >= 2, sorted.count - place >= 2, start - reach > 6 {
        // A last row across both columns says nothing about the rows above it.
        let last = closingRow(items, all, across: (reach + start) / 2)
        let left = sorted[..<place].filter { !last.contains($0) }.map { all[$0] }
        let right = sorted[place...].filter { !last.contains($0) }.map { all[$0] }
        guard left.count >= 2, right.count >= 2 else {
          reach = max(reach, all[item].extent.maxX)
          continue
        }
        let fewer = left.count < right.count ? left : right
        let more = left.count < right.count ? right : left
        let aligned = fewer.filter { one in more.contains { areLevel($0, one) } }
        let isBeside = min(height(left), height(right)) > 0.4 * max(height(left), height(right))
        if aligned.count * 10 < fewer.count * 6, isBeside { return (reach + start) / 2 }
      }
      reach = max(reach, all[item].extent.maxX)
    }
    return nil
  }

  private static func areLevel(_ one: Item, _ other: Item) -> Bool {
    // Rows that merely overlap are not level: two columns side by side do that all the way down.
    let (a, b) = (one.extent, other.extent)
    return abs(a.minY - b.minY) < 2.5 || abs(a.midY - b.midY) < 4 || abs(a.maxY - b.maxY) < 2.5
      || abs(one.rect.minY - other.rect.minY) < 2.5
  }

  /// A last row that runs across both columns, such as a signature and a date.
  private static func closingRow(_ items: [Int], _ all: [Item], across gutter: CGFloat) -> [Int] {
    guard let lowest = items.min(by: { all[$0].extent.minY < all[$1].extent.minY }) else { return [] }
    let row = items.filter { areLevel(all[$0], all[lowest]) }
    let top = row.map { all[$0].extent.maxY }.max() ?? 0
    let above = items.filter { !row.contains($0) }.map { all[$0].extent.minY }.min() ?? top
    let isOnBothSides = row.contains { all[$0].extent.midX < gutter } && row.contains { all[$0].extent.midX >= gutter }
    return isOnBothSides && above - top > 36 ? row : []
  }

  private static func height(_ items: [Item]) -> CGFloat {
    items.reduce(CGRect.null) { $0.union($1.extent) }.height
  }

  /// Along each row. A tall box at the right of several rows is level with all of them, and comes after the last one.
  private static func rows(_ items: [Int], _ all: [Item]) -> [Int] {
    guard items.count <= 300 else { return level(items, all) }
    /// What stands at the left of a box that is much higher, in rows of its own.
    func beside(_ box: Int) -> [Int] {
      let rect = all[box].rect
      let left = items.filter { item in
        let other = all[item].rect
        return other.maxX <= rect.minX + 2 && other.height < rect.height * 0.7
          && (rect.minY - 2...rect.maxY + 2).contains(other.midY)
      }
      let heights = left.map { all[$0].rect.midY }
      return (heights.max() ?? 0) - (heights.min() ?? 0) > 8 ? left : []
    }
    let tall = items.map { (box: $0, left: beside($0)) }.filter { !$0.left.isEmpty }
    guard !tall.isEmpty else { return level(items, all) }
    var order = level(items.filter { item in !tall.contains { $0.box == item } }, all)
    for (box, left) in tall { order.insert(box, at: (order.lastIndex { left.contains($0) } ?? order.count - 1) + 1) }
    return order
  }

  private static func level(_ items: [Int], _ all: [Item]) -> [Int] {
    var rows: [(area: CGRect, items: [Int])] = []
    for item in items.sorted(by: { all[$0].extent.maxY > all[$1].extent.maxY }) {
      let rect = all[item].extent
      let place = rows.lastIndex { row in
        let shared = overlap(row.area.minY...row.area.maxY, rect.minY...rect.maxY)
        return shared > 0.5 * min(row.area.height, rect.height)
          || row.items.contains { abs(all[$0].rect.minY - all[item].rect.minY) < 1.5 }
      }
      if let place, place >= rows.count - 2 {
        rows[place].items.append(item)
        // A tall box must not swallow all the rows beside it.
        if rect.height < rows[place].area.height { rows[place].area = rect }
      } else {
        rows.append((rect, [item]))
      }
    }
    let place = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.element, $0.offset) })
    return rows.flatMap { row in row.items.sorted { place[$0, default: 0] < place[$1, default: 0] } }
  }
}
