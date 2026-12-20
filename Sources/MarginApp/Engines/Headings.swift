import CoreGraphics
import FormReading
import MarginCore

// Whose a blank is, from the words over the part of the form it is in.

extension [FormBlank] {
  /// Nothing of the person's own is proposed where the blank's name or the heading over it speaks of somebody else or
  /// of another time: the address under *Your employer* is the employer's, and the rows under *Former addresses* are
  /// earlier ones. A blank that says *your* itself is the person's, whatever stands over it.
  ///
  /// - Parameters:
  ///   - words: Of the page, in the same space as the blanks.
  ///   - usual: How most of the page is printed. A heading stands out from it.
  func withOwnDetails(among words: [PageWord], usual: PrintedStyle?) -> [FormBlank] {
    let headings = Headings(words, usual: usual, rows: map(\.area))
    return map { blank in
      guard blank.detail != nil else { return blank }
      let isOwn = blank.name.lowercased().split { !$0.isLetter }.contains { ["your", "my", "you"].contains($0) }
      let heading = isOwn ? nil : headings.over(blank.area)
      guard Blank.Purpose.isAboutOthers(blank.name) || heading.map(Blank.Purpose.isAboutOthers) == true else {
        return blank
      }
      var other = blank
      other.detail = nil
      return other
    }
  }
}

/// The lines of a page that head a part of it: short, on a row of their own, and printed bolder, larger or in
/// capitals than the rest.
struct Headings {
  private var lines: [(text: String, area: CGRect)] = []

  /// - Parameter rows: Where the blanks are. A line beside one is its label.
  init(_ words: [PageWord], usual: PrintedStyle?, rows: [CGRect]) {
    var phrases: [(words: [PageWord], area: CGRect)] = []
    for word in words {
      if let last = phrases.last, last.words.last?.line == word.line,
        (-1...max(word.area.height * 1.2, 6)).contains(word.area.minX - last.area.maxX)
      {
        phrases[phrases.count - 1] = (last.words + [word], last.area.union(word.area))
      } else {
        phrases.append(([word], word.area))
      }
    }
    func standsOut(_ word: PageWord) -> Bool {
      let letters = word.text.filter(\.isLetter)
      if letters.count > 1, letters.allSatisfy(\.isUppercase) { return true }
      guard let style = word.style, let usual else { return false }
      return style.font != style.regular || style.size >= usual.size + 1.5
    }
    lines = phrases.compactMap { phrase in
      guard phrase.words.count <= 8, phrase.words.allSatisfy(standsOut),
        !rows.contains(where: { $0.minY <= phrase.area.midY && phrase.area.midY <= $0.maxY })
      else { return nil }
      return (phrase.words.map(\.text).joined(separator: " "), phrase.area)
    }
  }

  /// The nearest heading over an area that begins before the area ends, so that it is of the same column.
  func over(_ area: CGRect) -> String? {
    lines.filter { $0.area.minY >= area.maxY - 1 && $0.area.minX <= area.maxX }
      .min { $0.area.minY < $1.area.minY }?.text
  }
}
