import CoreGraphics
import CoreText
import Foundation

extension Page {
  /// The words that someone typed on the page, with their places: each text and each answer by
  /// itself. Whoever reads the page doesn't know about them, because they aren't in the file.
  public var typed: [(mark: Mark.ID, words: [FoundWord])] {
    marks.compactMap { mark in
      let words = mark.typedWords
      return words.isEmpty ? nil : (mark.id, words)
    }
  }

  /// The watermark, the page number and the stamps, whose words nobody who reads the page finds for certain.
  var stamped: [Mark] {
    [watermark, number].compactMap(\.self) + marks.filter { if case .stamp = $0.kind { true } else { false } }
  }
}

extension Mark {
  /// What was typed, as one piece.
  private var typedText: String? {
    switch kind {
    case .text(let note): note.text
    case .answer(let answer): answer.value
    default: nil
    }
  }

  var isTyped: Bool { typedText != nil }

  /// Its words and where they stand on the page.
  public var typedWords: [FoundWord] {
    switch kind {
    case .text(let note): note.words
    case .answer(let answer): answer.words
    default: []
    }
  }

  /// What was typed under a black area. A word counts as a whole, also if only a part of it is covered.
  func typed(under black: CGRect) -> String? {
    guard let typedText, frame.intersects(black) else { return nil }
    let words = typedWords
    let covered = words.filter { $0.areas.contains(where: black.hidesPart) }
    guard !covered.isEmpty else { return nil }
    // In a row of squares nobody sees where one word ends, and the answer knows it.
    return covered.count == words.count ? typedText : covered.map(\.text).joined(separator: " ")
  }

  /// What one of `Page.stamped` says.
  var stampedText: String? {
    switch kind {
    case .stamp(let stamp): stamp.text
    case .text(let note): note.text
    default: nil
    }
  }
}

extension TextNote {
  fileprivate var words: [FoundWord] {
    let places = letterPlaces
    return text.split(whereSeparator: \.isWhitespace).compactMap { word in
      let letters = NSRange(word.startIndex..<word.endIndex, in: text)
      let areas = places.areas(of: letters.lowerBound..<letters.upperBound)
      return areas.first.map { FoundWord(String(word), in: $0, and: Array(areas.dropFirst())) }
    }
  }
}

extension Answer {
  fileprivate var words: [FoundWord] {
    guard case .letters(let runs, let size, let angle) = place else { return [] }
    var words: [FoundWord] = []
    var isOfSingles = false
    for run in runs {
      // One letter in each square is one word.
      let isSingle = run.text.count == 1
      let line = CTLineCreateWithAttributedString(Lettering.attributed(run.text, size: size, look, colour: nil))
      for word in run.text.split(whereSeparator: \.isWhitespace) {
        let letters = NSRange(word.startIndex..<word.endIndex, in: run.text)
        let from = CTLineGetOffsetForStringIndex(line, letters.lowerBound, nil)
        let to = CTLineGetOffsetForStringIndex(line, letters.upperBound, nil)
        let area = CGRect(x: from, y: -size * 0.25, width: to - from, height: size * 1.2)
          .applying(CGAffineTransform(rotationAngle: angle)).applying(turn.aboutOrigin).offsetBy(
            dx: run.origin.x, dy: run.origin.y)
        if isSingle, isOfSingles, let last = words.popLast() {
          words.append(FoundWord(last.text + word, in: last.area.union(area)))
        } else {
          words.append(FoundWord(String(word), in: area))
        }
      }
      isOfSingles = isSingle
    }
    return words
  }
}
