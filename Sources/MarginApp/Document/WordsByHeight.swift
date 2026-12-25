import CoreGraphics

/// The words of a page, ready for asking which of them stand at some height. A drag asks that for each line, at every move.
struct WordsByHeight {
  /// From the lowest up. What the file says about a word needn't hold all of its letters: the ring of an *Å* can stand above
  /// it.
  private let order: [(index: Int, area: CGRect, all: CGRect)]
  private let highest: CGFloat

  init(_ words: [PageWord]) {
    order = words.enumerated().map { index, word in
      (index, word.area, word.parts.reduce(word.area) { $0.union($1.letters ?? $1.area) })
    }.sorted { $0.2.minY < $1.2.minY }
    highest = order.reduce(0) { max($0, $1.all.height) }
  }

  /// The places of the words in the order of the page.
  func words(at area: CGRect, where isWanted: (Int, CGRect) -> Bool) -> [Int] {
    guard !area.isNull else { return [] }
    let start = order.partitioningIndex { $0.all.minY >= area.minY - highest }
    let end = order.partitioningIndex { $0.all.minY > area.maxY }
    guard start < end else { return [] }
    return order[start..<end].filter { $0.all.maxY >= area.minY && isWanted($0.index, $0.area) }.map(\.index).sorted()
  }

  func hasWord(at area: CGRect, where isWanted: (Int, CGRect) -> Bool) -> Bool {
    guard !area.isNull else { return false }
    let start = order.partitioningIndex { $0.all.minY >= area.minY - highest }
    return order[start...].prefix { $0.all.minY <= area.maxY }.contains {
      $0.all.maxY >= area.minY && isWanted($0.index, $0.area)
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
