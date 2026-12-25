import CoreGraphics

/// The words of a page, ready for asking which of them stand at some height. A drag asks that for each line, at every move.
struct WordsByHeight {
  /// From the lowest up.
  private let order: [(index: Int, area: CGRect)]
  private let highest: CGFloat

  init(_ words: [PageWord]) {
    order = words.enumerated().map { ($0.offset, $0.element.area) }.sorted { $0.1.minY < $1.1.minY }
    highest = words.reduce(0) { max($0, $1.area.height) }
  }

  /// The places of the words in the order of the page.
  func words(at area: CGRect, where isWanted: (Int, CGRect) -> Bool) -> [Int] {
    guard !area.isNull else { return [] }
    let start = order.partitioningIndex { $0.area.minY >= area.minY - highest }
    let end = order.partitioningIndex { $0.area.minY > area.maxY }
    guard start < end else { return [] }
    return order[start..<end].filter { $0.area.maxY >= area.minY && isWanted($0.index, $0.area) }.map(\.index).sorted()
  }

  func hasWord(at area: CGRect, where isWanted: (Int, CGRect) -> Bool) -> Bool {
    guard !area.isNull else { return false }
    let start = order.partitioningIndex { $0.area.minY >= area.minY - highest }
    return order[start...].prefix { $0.area.minY <= area.maxY }.contains {
      $0.area.maxY >= area.minY && isWanted($0.index, $0.area)
    }
  }
}

extension Array {
  /// The first place from which on something is so, if it is so for all that come later.
  func partitioningIndex(where isSo: (Element) -> Bool) -> Int {
    var (low, high) = (startIndex, endIndex)
    while low < high {
      let middle = (low + high) / 2
      if isSo(self[middle]) { high = middle } else { low = middle + 1 }
    }
    return low
  }
}
