import CoreGraphics
import Foundation

// Official forms number their questions, explain them in the same breath, and let a row of dots lead from the words to
// the place for the answer.
extension BlankFinder {
  /// `1`, `3a` and `12.`, which count the questions of a form.
  static func isQuestionNumber(_ text: String) -> Bool { text.wholeMatch(of: /[0-9]{1,2}[a-z]?[.)]?/) != nil }

  /// Whether the words that begin here are a question with a number, which may stand in a column of its own.
  func hasNumber(_ phrase: Phrase) -> Bool {
    if let first = phrase.words.first, phrase.words.count > 1, Self.isQuestionNumber(first.text) { return true }
    let before = CGRect(x: phrase.rect.minX - 24, y: phrase.baseline, width: 23, height: 2)
    return phraseBands.touching(before).contains {
      Self.isQuestionNumber($0.text) && $0.rect.maxX <= phrase.rect.minX && abs($0.baseline - phrase.baseline) < 2
    }
  }

  /// Whether this is a number in a column of its own, in front of the question that it counts.
  func onlyCounts(_ phrase: Phrase) -> Bool {
    guard Self.isQuestionNumber(phrase.text) else { return false }
    let behind = CGRect(x: phrase.rect.maxX, y: phrase.baseline, width: 20, height: 2)
    return phraseBands.touching(behind).contains {
      $0.rect.minX > phrase.rect.maxX && abs($0.baseline - phrase.baseline) < 2.5 && $0.text.contains(where: \.isLetter)
    }
  }

  /// Whether a number stands in front of some words that goes on from one further up or down in the same column. So these
  /// are one question of several, and not a heading that happens to have a rule below it.
  func isInNumberedForm(_ words: CGRect) -> Bool {
    let row = CGRect(x: words.minX - 24, y: words.maxY - textSize, width: 28, height: 2)
    let number = wordBands.touching(row).first { Self.isQuestionNumber($0.text) && $0.rect.minX < words.minX + 1 }
    guard let number, let count = Self.count(number.text) else { return false }
    let column = CGRect(x: number.rect.minX - 6, y: number.rect.minY - 160, width: 10, height: 320)
    return wordBands.touching(column).contains { other in
      guard Self.isQuestionNumber(other.text), let next = Self.count(other.text),
        abs(other.rect.minX - number.rect.minX) < 6
      else { return false }
      return next == count + 1 && other.baseline < number.baseline
        || next == count - 1 && other.baseline > number.baseline
    }
  }

  private static func count(_ number: String) -> Int? { Int(number.prefix(while: \.isNumber)) }

  /// Where the words of a line begin, behind the number of the question.
  static func start(of phrase: Phrase) -> CGFloat {
    guard phrase.words.count > 1, isQuestionNumber(phrase.words[0].text) else { return phrase.rect.minX }
    return phrase.words[1].rect.minX
  }

  /// The lines of words that end with this one, from the top: set alike, one right below the other, and no more than three.
  func lines(endingWith phrase: Phrase) -> [Phrase] {
    // A long line that leans a little on a scan is measured higher than it is, and its feet lower.
    let (closest, unlike): (CGFloat, CGFloat) = isScan ? (0.5, 7) : (0.8, 1.5)
    var lines = [phrase]
    while let first = lines.first, lines.count < 4 {
      let above = phraseBands.touching(
        CGRect(x: first.rect.minX - 2, y: first.baseline + first.size * 0.8, width: 6, height: first.size)
      ).first {
        abs(Self.start(of: $0) - first.rect.minX) < 3 && abs($0.size - first.size) < unlike
          && (first.size * closest...first.size * 1.7).contains($0.baseline - first.baseline)
      }
      guard let above else { return lines }
      lines.insert(above, at: 0)
    }
    return []
  }

  /// `1 Name of entity. An entry is required. (For a sole proprietor …)`, two or three lines over the place for the answer:
  /// what is asked, without the words that explain it. Nil for any other paragraph.
  func question(over phrase: Phrase) -> Phrase? {
    let lines = lines(endingWith: phrase)
    guard var whole = lines.first, lines.count > 1, whole.words.count > 3 else { return nil }
    let asked = Asking.firstPart(of: whole.text)
    let count = asked.split(separator: " ").count
    guard asked.count < whole.text.count, count <= 8, judge(asked).isClear,
      hasNumber(whole) || Asking.isNothingElse(asked)
    else { return nil }
    for line in lines.dropFirst() { whole = whole.joined(with: line) }
    return whole
  }

  /// `Tax withheld . . . . . . [   ]`: whether single dots lead from some words to a place on the same line.
  func dotsLead(from words: CGRect, to place: CGRect, line y: CGFloat) -> Bool {
    let between = CGRect(x: words.maxX, y: y - 2, width: max(0, place.minX - words.maxX), height: 8)
    // Those that stand closely enough are a line by now. On a scan that can be one to write on as well.
    if levelBands.touching(between).contains(where: { ($0.source == .dots || $0.isBroken) && $0.length > 24 }) {
      return !isScan
    }
    let printed = phraseBands.touching(between).filter { abs($0.baseline - y) < 4 && $0.rect.minX > words.maxX }
    // Nobody reads single dots on a scan, but there is something at the feet of the words and nothing over it.
    if isScan {
      guard between.width > 24, printed.isEmpty, !hasWall(in: between) else { return false }
      let third = (between.width - 8) / 3
      return (0..<3).allSatisfy { part in
        let feet = CGRect(x: between.minX + 4 + CGFloat(part) * third, y: y - 1.5, width: third, height: 4)
        return (0.003...0.2).contains(picture.look(at: feet)?.ink ?? 0) && hasNoInk(feet.offsetBy(dx: 0, dy: 4.5))
      }
    }
    return printed.filter { $0.text.allSatisfy { ". ".contains($0) } }.reduce(0) { $0 + $1.words.count } >= 3
  }
}
