import CoreGraphics
import MarginCore

// One order for all words of a page, whoever wrote them: what is printed, what stands in the fields of the PDF, and what was
// typed here. A file has the words of its fields nowhere among its print, and knows nothing of what was typed here.

extension [PageWord] {
  /// With the words of the fields where a reader comes to them: *Name*, the answer, *Address*, and not all answers after all
  /// labels.
  var inOrder: [PageWord] {
    guard contains(where: \.isInField) else { return self }
    return WrittenLines(self).words
  }
}

extension Page {
  /// The words of the print and of its fields, with what was typed here between them, which whoever reads the page doesn't
  /// know. Each stands where a reader would come to it: on the line that it was written on, or on a line of its own.
  func words(among printed: [PageWord]) -> [PageWord] {
    let typed = typed
    guard !typed.isEmpty else { return printed.inOrder }
    var lines = WrittenLines(printed)
    for (mark, words) in typed {
      let turn = self[mark]?.turn ?? .none
      var line: Int?
      for word in words {
        var typed = PageWord(word.text, in: word.area, line: -1, isTyped: true)
        typed.more = word.more
        line = lines.place([typed], upright: turn.upright, after: line)
      }
    }
    return lines.words
  }

  /// Whether something typed is that near. It is asked at every move of the pointer.
  func isTyped(at point: CGPoint, within distance: CGFloat) -> Bool {
    marks.contains { mark in
      mark.frame.distance(to: point) <= distance * 2
        && mark.typedWords.contains { $0.areas.contains { $0.distance(to: point) <= distance } }
    }
  }
}

/// The lines of a page in the order in which somebody reads them.
private struct WrittenLines {
  private struct Line {
    var words: [PageWord]
    var area: CGRect

    init(_ words: [PageWord]) { (self.words, area) = (words, words.reduce(.null) { $0.union($1.area) }) }

    /// Where it comes among the words, which may be read from the right.
    mutating func put(_ word: PageWord, upright: (CGRect) -> CGRect) {
      func place(_ word: PageWord) -> CGFloat { upright(word.area).midX }
      let isFromRight = words.count > 1 && place(words[0]) > place(words[words.count - 1])
      let index = words.firstIndex { isFromRight ? place($0) < place(word) : place($0) > place(word) }
      words.insert(word, at: index ?? words.count)
      area = area.union(word.area)
    }
  }

  private var lines: [Line]

  /// - Parameter printed: With the words of the fields behind all others, as whoever reads a page finds them.
  init(_ printed: [PageWord]) {
    func byLine(_ words: [PageWord]) -> [[PageWord]] {
      words.reduce(into: []) { lines, word in
        if lines.last?[0].line == word.line { lines[lines.count - 1].append(word) } else { lines.append([word]) }
      }
    }
    let print = printed.filter { !$0.isInField }
    lines = byLine(print).map(Line.init)
    let turn = print.upright
    for line in byLine(printed.filter(\.isInField)) { place(line, upright: { $0.applying(turn) }, after: nil) }
  }

  /// Numbered from the first line on.
  var words: [PageWord] {
    lines.enumerated().flatMap { index, line in
      line.words.map { word in
        var word = word
        word.line = index
        return word
      }
    }
  }

  /// Finds the line that some words were written on. A form can have an answer far away on the same height, in another
  /// column, so it has to be near.
  ///
  /// - Parameter previous: The line of what was written right before that, if both are one text.
  /// - Returns: Their line.
  @discardableResult
  mutating func place(_ words: [PageWord], upright: (CGRect) -> CGRect, after previous: Int?) -> Int {
    let own = Line(words)
    let area = upright(own.area)
    let areas = lines.map { upright($0.area) }
    func isLevel(_ line: CGRect) -> Bool {
      min(area.maxY, line.maxY) - max(area.minY, line.minY) >= min(area.height, line.height) / 2
    }
    let near = areas.indices.filter { index in
      // Not one that runs the other way.
      areas[index].height <= max(areas[index].width, area.height * 2) && isLevel(areas[index])
        && areas[index].gap(to: area) <= area.height * 3
    }
    if let line = near.min(by: { areas[$0].gap(to: area) < areas[$1].gap(to: area) }) {
      for word in words { lines[line].put(word, upright: upright) }
      return line
    }
    func insert(at place: Int) -> Int {
      lines.insert(own, at: place)
      return place
    }
    if let previous { return insert(at: previous + 1) }
    // On a line of its own, before or after the nearest one. The label of an answer is rather far to the left of it than
    // above it.
    func far(_ line: CGRect) -> CGFloat {
      line.gap(to: area) + (isLevel(line) ? 0 : abs(line.midY - area.midY) * 4)
    }
    guard let nearest = areas.indices.min(by: { far(areas[$0]) < far(areas[$1]) }) else { return insert(at: 0) }
    let line = areas[nearest]
    let isAfter = isLevel(line) ? line.minX < area.minX : line.midY > area.midY
    return insert(at: isAfter ? nearest + 1 : nearest)
  }
}
