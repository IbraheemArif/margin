import CoreGraphics
import CoreText
import Foundation

extension Page {
  /// The words that someone typed on the page, with their places: each text and each answer by
  /// itself. Whoever reads the page doesn't know about them, because they aren't in the file.
  public var typedWords: [[FoundWord]] {
    marks.compactMap { mark in
      let words: [FoundWord] =
        switch mark.kind {
        case .text(let note): note.words
        case .answer(let answer): answer.words
        default: []
        }
      return words.isEmpty ? nil : words
    }
  }
}

extension TextNote {
  fileprivate var words: [FoundWord] {
    let places = letterPlaces
    return text.split(whereSeparator: \.isWhitespace).compactMap { word in
      let letters = NSRange(word.startIndex..<word.endIndex, in: text)
      guard let area = places.areas(of: letters.lowerBound..<letters.upperBound).first else {
        return nil
      }
      return FoundWord(String(word), in: area)
    }
  }
}

extension Answer {
  fileprivate var words: [FoundWord] {
    guard case .letters(let runs, let size, _) = place else { return [] }
    var lines: [(text: String, area: CGRect, isOfSingles: Bool)] = []
    for run in runs {
      let line = CTLineCreateWithAttributedString(
        Lettering.attributed(run.text, size: size, look, colour: nil))
      let area = CGRect(
        x: 0, y: -size * 0.25, width: CTLineGetTypographicBounds(line, nil, nil, nil),
        height: size * 1.2
      ).applying(turn.aboutOrigin).offsetBy(dx: run.origin.x, dy: run.origin.y)
      // One letter in each square is one word.
      if run.text.count == 1, let last = lines.last, last.isOfSingles {
        lines[lines.count - 1] = (last.text + run.text, last.area.union(area), true)
      } else {
        lines.append((run.text, area, run.text.count == 1))
      }
    }
    return lines.map { FoundWord($0.text, in: $0.area) }
  }
}
