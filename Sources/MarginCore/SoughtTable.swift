import Foundation

/// Which of very many things are in a text at all, found by going through the text once.
///
/// A long list has a number of its own in each line, and each of them is looked for on every page. Asking each page for each
/// of them would take a hundred times as long for ten times as many pages. Here the text is asked instead: at each of its
/// letters, whether one of them begins there.
struct SoughtTable: Sendable {
  /// All that begin with the same letters.
  private struct Group: Sendable {
    /// Those that have no more letters than these.
    var short: [Int] = []
    /// The longer ones, by how many letters they have.
    var long: [Int: [[UInt8]: [Int]]] = [:]
  }

  /// By how many letters are looked at, up to eight, and then by these letters as one number.
  private var groups: [[UInt64: Group]] = Array(repeating: [:], count: 9)
  private var counts: [Int] = []
  /// Whether any of them begins with two letters. Most places in a text are done with that.
  private var begins = [Bool](repeating: false, count: 1 << 16)

  /// - Parameter wanted: For each thing the letters of which some have to be there.
  init(_ wanted: [[String]]) {
    for (index, all) in wanted.enumerated() { for letters in all { add(Array(letters.utf8), for: index) } }
    counts = groups.indices.filter { !groups[$0].isEmpty }
  }

  private mutating func add(_ letters: [UInt8], for index: Int) {
    guard let first = letters.first else { return }
    let count = min(letters.count, 8)
    let key = letters.prefix(count).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    if letters.count > count {
      groups[count][key, default: Group()].long[letters.count, default: [:]][letters, default: []].append(index)
    } else {
      groups[count][key, default: Group()].short.append(index)
    }
    if letters.count > 1 {
      begins[Int(first) << 8 | Int(letters[1])] = true
    } else {
      for next in 0..<256 { begins[Int(first) << 8 | next] = true }
    }
  }

  /// Those of which some letters are in a text, in their order.
  func here(in text: String) -> [Int] {
    var text = text
    var found: Set<Int> = []
    text.withUTF8 { letters in
      // The next eight letters as one number.
      var next: UInt64 = 0
      for index in 0..<min(letters.count, 7) { next |= UInt64(letters[index]) << UInt64(48 - 8 * index) }
      for index in letters.indices {
        next = next << 8 | (index + 7 < letters.count ? UInt64(letters[index + 7]) : 0)
        guard begins[Int(next >> 48)] else { continue }
        for count in counts where index + count <= letters.count {
          guard let group = groups[count][next >> (64 - 8 * UInt64(count))] else { continue }
          found.formUnion(group.short)
          for (length, all) in group.long where index + length <= letters.count {
            if let same = all[Array(letters[index..<index + length])] { found.formUnion(same) }
          }
        }
      }
    }
    return found.sorted()
  }
}
