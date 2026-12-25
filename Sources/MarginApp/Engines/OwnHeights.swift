import CoreGraphics
import Foundation

/// PDFKit says of every word that it is as high as its line, and a line is as high as the heading or the large first letter
/// on it. An account number beside the name of the bank would be as high as that name, and whoever covers it would cover the
/// line under it as well. So on such a line each word gets the height that its font has on the other lines of the page.
struct OwnHeights {
  struct Word {
    let letters: NSRange
    let box: CGRect
    let line: Int
    /// About how large its letters are, if anybody can say it.
    let sizes: ClosedRange<CGFloat>?
    let way: LetterShapes.Way?
    /// Its line is one of several that PDFKit takes for one. How high that is says nothing about a font.
    var isJoined = false
  }

  /// Letters of one font and size that follow each other.
  typealias Run = (letters: NSRange, font: String, size: CGFloat)

  /// How much higher than its letters a line may be before somebody looks why.
  private static let usual: CGFloat = 1.2
  /// No font of a paper makes its own lines higher than that.
  private static let most: CGFloat = 1.7

  private let words: [Word]
  /// The runs of each word, and how high its line is.
  private let runs: [[Run]]
  private let heights: [CGFloat]
  /// For each font the word on the lowest line, measured by its size.
  private var lowest: [String: (word: Int, ratio: CGFloat)] = [:]

  /// - Parameter fonts: The runs of the page, from its first letter on.
  init(_ words: [Word], _ fonts: [Run]) {
    self.words = words
    var next = 0
    runs = words.map { word in
      while next < fonts.count, fonts[next].letters.upperBound <= word.letters.location { next += 1 }
      return fonts[next...].prefix { $0.letters.location < word.letters.upperBound }.compactMap { font in
        NSIntersectionRange(font.letters, word.letters).length > 0
          ? (NSIntersectionRange(font.letters, word.letters), font.font, font.size) : nil
      }
    }
    heights = Self.heights(words)
    for (index, runs) in runs.enumerated() where runs.count == 1 && !words[index].isJoined {
      let ratio = heights[index] / runs[0].size
      if ratio < lowest[runs[0].font]?.ratio ?? .infinity { lowest[runs[0].font] = (index, ratio) }
    }
  }

  /// Whether there is such a line on a page. It goes by the letters alone, because what their fonts are takes long to find
  /// out, and nearly no page needs it.
  static func areUneven(_ words: [Word]) -> Bool {
    if words.contains(where: \.isJoined) { return true }
    var largest: [Int: CGFloat] = [:]
    for word in words {
      if let sizes = word.sizes { largest[word.line] = max(largest[word.line] ?? 0, sizes.upperBound) }
    }
    return zip(words, heights(words)).contains { word, height in
      guard let least = word.sizes?.lowerBound, let most = largest[word.line] else { return false }
      return height > least * 1.5 || height > least * 1.3 && most > least * 1.25
    }
  }

  /// Marks the words of lines that PDFKit takes for one. It says of all of them that they stand equally high.
  ///
  /// - Parameter jumps: The words with which a line begins that it has added to the one above.
  static func markJoined(_ words: inout [Word], after jumps: Set<Int>) {
    guard !jumps.isEmpty else { return }
    func isBeside(_ one: CGRect, _ other: CGRect) -> Bool {
      abs(one.minY - other.minY) < 0.01 && abs(one.maxY - other.maxY) < 0.01
        || abs(one.minX - other.minX) < 0.01 && abs(one.maxX - other.maxX) < 0.01
    }
    var start = 0
    while start < words.count {
      let end = words[start...].firstIndex { !isBeside($0.box, words[start].box) } ?? words.count
      if (start..<end).contains(where: jumps.contains) {
        for index in start..<end { words[index].isJoined = true }
      }
      start = max(end, start + 1)
    }
  }

  /// All words of a line are said to be equally high, or equally wide if it runs up the page.
  private static func heights(_ words: [Word]) -> [CGFloat] {
    var heights: [CGFloat] = []
    while heights.count < words.count {
      let line = words[heights.count...].prefix { $0.line == words[heights.count].line }.map(\.box.size)
      let (wide, high) = (line.map(\.width), line.map(\.height))
      func spread(_ sides: [CGFloat]) -> CGFloat { (sides.max() ?? 0) - (sides.min() ?? 0) }
      let isLevel = line.count > 1 ? spread(high) <= spread(wide) : wide[0] >= high[0]
      heights += isLevel ? high : wide
    }
    return heights
  }

  /// Where the words stand that aren't as high as their line, by their place in the list. More than one area if a word has
  /// letters of several sizes.
  func corrected(_ letters: LetterShapes) -> [Int: [LetterShapes.Own]] {
    var rises: [String: LetterShapes.Rise] = [:]
    var corrected: [Int: [LetterShapes.Own]] = [:]
    for (index, runs) in runs.enumerated() {
      guard let most = runs.map(\.size).max(), let least = runs.map(\.size).min(), least > 0 else { continue }
      let isMixed = most > least * 1.25
      let ratio = min(lowest[runs[0].font]?.ratio ?? 1, Self.most)
      guard isMixed || words[index].isJoined || heights[index] > most * ratio * Self.usual else { continue }
      let parts = isMixed ? runs : [(words[index].letters, runs[0].font, most)]
      let own = parts.compactMap { part -> LetterShapes.Own? in
        let rise = rises[part.font] ?? rise(of: part.font, letters)
        rises[part.font] = rise
        return letters.own(
          part.letters, size: part.size, rise, font: part.font, isPart: isMixed,
          joined: words[index].isJoined ? (words[index].box, words[index].way) : nil)
      }
      // However high PDFKit says that it is, a word stands where it says. Otherwise the black would lie somewhere else, and
      // then it is better as high as all of the line.
      let box = words[index].box.insetBy(dx: -most * 0.5, dy: -most * 0.5)
      if own.count == parts.count, own.allSatisfy({ box.contains($0.ink) }) { corrected[index] = own }
    }
    return corrected
  }

  private func rise(of font: String, _ letters: LetterShapes) -> LetterShapes.Rise {
    guard let lowest = lowest[font], lowest.ratio <= Self.most, let run = runs[lowest.word].first else { return .usual }
    return letters.rise(of: run.letters, in: words[lowest.word].box, size: run.size) ?? .usual
  }
}
