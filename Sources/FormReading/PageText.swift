import CoreGraphics
import Foundation
import PDFKit

struct Word {
  var text: String
  var rect: CGRect
  /// Where the feet of its letters are.
  var baseline: CGFloat

  /// Roughly the size it is set in.
  var size: CGFloat { rect.height * 0.9 }
}

extension Word {
  /// Whether the letter that was read where a closed shape lies has such a shape itself, as an O and a D do. An O in
  /// front of a capital, or after a small letter, is a circle.
  func isRound(at box: CGRect) -> Bool {
    let letters = Array(text)
    let place = min(letters.count - 1, max(0, Int((box.midX - rect.minX) / rect.width * CGFloat(letters.count))))
    guard letters.indices.contains(place), "ODQ0CGoabdegpq689".contains(letters[place]) else { return false }
    if place == 0 { return letters.count > 1 && !letters[1].isUppercase }
    return letters[place] != "O" || !letters[place - 1].isLowercase
  }

  /// What is left of a word without the box to tick that was read as part of it.
  fileprivate func parted(by box: CGRect) -> [Word] {
    if rect.midX > box.minX - 2, rect.midX < box.maxX + 2, rect.width < box.width * 1.9 { return [] }
    let (before, after) = (box.minX - rect.minX, rect.maxX - box.maxX)
    guard text.count > 1, max(before, after) > 3 else { return [self] }
    var (left, right) = (self, self)
    left.rect.size.width = max(0, before - 1)
    right.rect = CGRect(x: box.maxX + 1, y: rect.minY, width: max(0, after - 1), height: rect.height)
    let reach = box.width * 1.5
    if before < reach, before <= after {
      // `OOther` is a circle and the word after it.
      let next = text.dropFirst().first
      if let first = text.first, !first.isLetter || !first.isASCII || next?.isUppercase == true || next == nil {
        right.text.removeFirst()
      }
      return [right]
    }
    if after < reach {
      if let last = text.last, !last.isLetter || !last.isASCII || last.isUppercase { left.text.removeLast() }
      return [left]
    }
    // `eighteen?[Yes` is two words with a box between them.
    let place = Int((before + box.width / 2) / rect.width * CGFloat(text.count))
    let signs = text.indices.enumerated().filter {
      abs($0.offset - place) <= 3 && "[]|•(){}□☐".contains(text[$0.element])
    }
    guard let sign = signs.min(by: { abs($0.offset - place) < abs($1.offset - place) })?.element else { return [self] }
    left.text = String(text[..<sign])
    right.text = String(text[text.index(after: sign)...])
    return [left, right]
  }
}

/// Words that belong together on one line.
struct Phrase {
  private(set) var words: [Word]
  private(set) var rect: CGRect
  private(set) var text: String
  /// A line of a paragraph or a list, which names nothing.
  var isRunning = false
  /// A letter of words that run up or down the page, which name nothing beside them.
  var isSideways = false

  init(_ word: Word) {
    words = [word]
    rect = word.rect
    text = word.text
  }

  mutating func append(_ word: Word) {
    words.append(word)
    rect = rect.union(word.rect)
    text += " " + word.text
  }

  func joined(with other: Phrase) -> Phrase { other.words.reduce(into: self) { $0.append($1) } }

  var baseline: CGFloat { words.first?.baseline ?? rect.minY }
  var size: CGFloat { rect.height * 0.9 }
}

/// The words on a page, with the lines and boxes that were typed as characters taken out of them.
struct PageText {
  var words: [Word] = []
  var rules: [Rule] = []
  var frames: [Frame] = []
  var characterCount = 0
  private var looks = 0

  private static let underscores: Set<Character> = ["_", "\u{FF3F}", "\u{2017}"]
  private static let dots: [Character: Int] = [".": 1, "\u{2024}": 1, "\u{00B7}": 1, "\u{2025}": 2, "\u{2026}": 3]
  private static let squares: Set<Character> = [
    "\u{2610}", "\u{25A1}", "\u{25A2}", "\u{25FB}", "\u{25FD}", "\u{2B1C}", "\u{274F}", "\u{2750}", "\u{2751}",
    "\u{2752}", "\u{F0A8}", "\u{F06F}", "\u{F071}", "\u{F072}",
  ]
  private static let circles: Set<Character> = ["\u{25CB}", "\u{25EF}", "\u{26AA}", "\u{274D}", "\u{2B58}"]

  init() {}

  init(_ page: PDFPage, in space: PageSpace, picture: Picture, watch: Watch) throws {
    self.init(try LetterReader.read(page, in: space, watch: watch), picture: picture)
  }

  init(_ letters: [Letter], picture: Picture) {
    characterCount = letters.count { $0.character != " " }
    split(letters, picture: picture)
  }

  init(recognized words: [Word]) {
    for word in words {
      characterCount += word.text.count
      // Printed lines and boxes come back as odd characters. The picture already has the real thing.
      let cleaned = word.text.trimmingCharacters(in: CharacterSet(charactersIn: "_|[]{}□☐○◯■▢=~—–-.…·•"))
      let isSign = word.text.count == 1 && "=+×÷/%&$€£".contains(word.text)
      if isSign {
        self.words.append(word)
        continue
      }
      let isBox = word.text.count == 1 && ["O", "0", "o", "D", "C", "口", "ロ", "Q"].contains(word.text)
      guard !cleaned.isEmpty, !isBox, cleaned.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
      var kept = word
      let keepsColon = word.text.contains(":")
      kept.text = word.text.trimmingCharacters(in: CharacterSet(charactersIn: "_|□☐○◯■▢…"))
      // A word read together with the line after it is only as long as its letters.
      if kept.text.count < word.text.count, !keepsColon || kept.text.count + 2 < word.text.count {
        let share = CGFloat(kept.text.count) / CGFloat(max(1, word.text.count))
        kept.rect.size.width *= share
      }
      self.words.append(kept)
    }
    // `Meals £  Hotel £`: the sign often comes back as a letter, though seldom all along the row.
    let pounds = Bands(self.words.filter { $0.text.contains("£") }) { $0.rect }
    for index in self.words.indices where self.words[index].text == "E" {
      let row = CGRect(x: -Limits.pageOffset, y: self.words[index].rect.midY, width: Limits.pageOffset * 2, height: 0)
      if !pounds.touching(row).isEmpty { self.words[index].text = "£" }
    }
  }

  /// The same with what `other` has in places where nothing is known.
  func filled(with other: PageText) -> PageText {
    let known = Bands(words) { $0.rect }
    var whole = self
    whole.words += other.words.filter { word in
      !known.touching(word.rect).contains { $0.rect.overlap(with: word.rect) > 0.2 * min($0.rect.area, word.rect.area) }
    }
    whole.rules += other.rules
    whole.frames += other.frames
    whole.characterCount += other.characterCount
    return whole
  }

  /// The lines that aren't the strokes of letters. Large bold type is full of short straight ones.
  func withoutLetters(_ rules: [Rule], area: (Rule) -> CGRect) -> [Rule] {
    let words = Bands(self.words) { $0.rect }
    return rules.filter { rule in
      guard rule.length < 60 else { return true }
      let rect = area(rule)
      return !words.touching(rect).contains { word in
        // A line below the feet of the letters is an underline, so only the letters themselves count.
        let letters = CGRect(
          x: word.rect.minX - 1.5, y: word.rect.minY + word.rect.height * 0.14, width: word.rect.width + 3,
          height: word.rect.height * 0.86)
        return (word.text.count > 1 || word.text == "=") && letters.contains(rect.middle) && rect.minX > letters.minX
          && rect.maxX < letters.maxX
      }
    }
  }

  /// The short walls of an open comb get read as letters made of straight strokes. This takes those
  /// words out again.
  mutating func removeCombs(lines: [Rule], walls: [Rule]) {
    let floors = Bands(lines.filter { $0.length > 18 && $0.isSolid }) { $0.levelRect() }
    let posts = Bands(walls.filter { $0.length < 16 }) {
      CGRect(x: $0.near, y: $0.lo, width: $0.thickness, height: $0.length)
    }
    // No wall is ever read as a round letter. The feet of letters with serifs, though, can look like a line.
    let round = Set("abcdegopqsBCDGOPQRS035689")
    words.removeAll { word in
      guard !word.text.contains(where: round.contains) else { return false }
      return floors.touching(word.rect).contains { floor in
        guard overlap(floor.along, word.rect.minX...word.rect.maxX) > word.rect.width * 0.35,
          floor.across < word.rect.midY, floor.across > word.rect.minY - 1
        else { return false }
        let standing = posts.touching(CGRect(x: floor.lo - 2, y: floor.across, width: floor.length + 4, height: 2))
        return standing.filter { abs($0.lo - floor.across) < 2.5 }.count >= 3
      }
    }
  }

  /// Takes printed lines and boxes back out of the words they were read as part of. `isBox` tells a box from the
  /// inside of a letter.
  mutating func remove(lines: [Rule], boxes: [CGRect], isBox: (CGRect, Word) -> Bool) {
    let long = Bands(lines.filter { $0.length > 18 }) { $0.levelRect() }
    let small = Bands(boxes.filter { $0.width < 26 && $0.height < 30 }) { $0 }
    words = words.flatMap { word -> [Word] in
      var word = word
      // `Name......` ends where the dots begin. A line that leaves no room for the letters runs below them.
      let feet = CGRect(
        x: word.rect.minX, y: word.rect.minY - 1, width: word.rect.width, height: word.rect.height * 0.45)
      for line in long.touching(feet)
      where line.lo > word.rect.minX + max(3, CGFloat(word.text.count { $0.isLetter }) * word.rect.height * 0.25)
        && line.lo < word.rect.maxX - 1 && line.hi > word.rect.maxX - 3
      {
        word.rect.size.width = line.lo - 1 - word.rect.minX
        word.text = String(word.text.reversed().drop { ".…·_-–— ".contains($0) }.reversed())
      }
      // Small print close to a line is often read together with the line.
      for line in long.touching(word.rect)
      where overlap(line.along, word.rect.minX...word.rect.maxX) > word.rect.width * 0.7 {
        let height = (line.across - word.rect.minY) / word.rect.height
        if height > 0.7 {
          word.rect.size.height = max(2, line.near - 0.3 - word.rect.minY)
        } else if height < 0.3 {
          word.rect = CGRect(
            x: word.rect.minX, y: line.far + 0.3, width: word.rect.width,
            height: max(2, word.rect.maxY - line.far - 0.3))
        }
        word.baseline = word.rect.minY + word.rect.height * 0.22
      }
      var parts = [word]
      for box in small.touching(word.rect).sorted(by: { $0.minX < $1.minX }) where box.width > 4 {
        guard let last = parts.last, last.rect.minX < box.maxX, last.rect.maxX > box.minX,
          overlap(box.minY...box.maxY, last.rect.minY...last.rect.maxY) > box.height * 0.5, isBox(box, last)
        else { continue }
        parts.removeLast()
        parts += last.parted(by: box)
      }
      return parts.filter { !$0.text.isEmpty }
    }
  }

  // MARK: - Sorting characters into words, lines and boxes

  private mutating func split(_ letters: [Letter], picture: Picture) {
    var index = 0
    var word: [Letter] = []
    func flush(_ text: inout PageText) {
      text.add(word, picture: picture)
      word = []
    }
    while index < letters.count {
      let letter = letters[index]
      if letter.character == " " {
        // `T oday`: where letters are set closer together than usual, PDFKit sees a space that isn't there.
        if let last = word.last(where: { !$0.rect.isNull })?.rect, index + 1 < letters.count,
          !letters[index + 1].rect.isNull, Self.touches(letters[index + 1].rect, last)
        {
          index += 1
          continue
        }
        flush(&self)
        index += 1
      } else if Self.underscores.contains(letter.character) {
        let run = run(in: letters, from: index, gap: 0.12) { Self.underscores.contains($0) }
        // Two of them belong to a name in a program, unless they are part of a date: `__/__/__`.
        let around = [letters[..<index].last, letters[run.end...].first].compactMap { $0?.character }
        if run.letters.count >= 3 || run.letters.count == 1 && around.allSatisfy({ $0 == " " })
          || around.contains(where: { "/-.".contains($0) })
          || around.count == 2 && around.allSatisfy({ " ()".contains($0) })
        {
          flush(&self)
          addRule(run.letters, source: .underscores, picture: picture)
        } else {
          word += run.letters
        }
        index = run.end
      } else if Self.dots[letter.character] != nil {
        let run = run(in: letters, from: index, gap: 1.3) { Self.dots[$0] != nil }
        let weight = run.letters.reduce(0) { $0 + (Self.dots[$1.character] ?? 0) }
        if weight >= 5, run.letters.last.map({ $0.rect.maxX - letter.rect.minX > 12 }) == true {
          flush(&self)
          addRule(run.letters, source: .dots, picture: picture)
          index = run.end
        } else {
          word.append(letter)
          index += 1
        }
      } else if Self.squares.contains(letter.character) || Self.circles.contains(letter.character) {
        flush(&self)
        addFrame(letter, picture: picture)
        index += 1
      } else if let pair = brackets(in: letters, from: index) {
        flush(&self)
        frames.append(pair.frame)
        index = pair.end
      } else {
        if let last = word.last(where: { !$0.rect.isNull }), !letter.rect.isNull, !Self.follows(letter.rect, last.rect)
        {
          flush(&self)
        }
        word.append(letter)
        index += 1
      }
    }
    flush(&self)
  }

  /// `[ ]` or `( )` standing on its own: a place to tick, typed.
  private func brackets(in letters: [Letter], from start: Int) -> (frame: Frame, end: Int)? {
    let open = letters[start]
    guard let closing: Character = ["[": "]", "(": ")"][open.character], !open.rect.isNull else { return nil }
    if let before = letters[..<start].last, before.character != " ", !before.rect.isNull,
      open.rect.minX - before.rect.maxX < open.rect.height * 0.15, abs(before.rect.midY - open.rect.midY) < 3
    {
      return nil
    }
    var end = start + 1
    while end < letters.count, end - start < 10, letters[end].character == " " { end += 1 }
    guard end > start + 1, end < letters.count, letters[end].character == closing else { return nil }
    let close = letters[end]
    let room = close.rect.minX - open.rect.maxX
    guard !close.rect.isNull, abs(close.rect.midY - open.rect.midY) < 1, (1...32).contains(room) else { return nil }
    if end + 1 < letters.count, "([{;,.:".contains(letters[end + 1].character) { return nil }
    let side = max(open.rect.height * 0.5, min(room, open.rect.height * 0.9))
    let ink = [open.ink, close.ink].compactMap { $0 }
    let middle = CGPoint(
      x: (open.rect.maxX + close.rect.minX) / 2,
      y: ink.isEmpty ? open.rect.midY : ink.map(\.midY).reduce(0, +) / CGFloat(ink.count))
    let place = CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
    return (Frame(rect: place, isTyped: true), end + 1)
  }

  /// Whether a letter carries on from the one before instead of starting somewhere else.
  private static func follows(_ rect: CGRect, _ last: CGRect) -> Bool {
    let height = max(rect.height, last.height)
    let gap = rect.minX - last.maxX
    return abs(rect.midY - last.midY) < height * 0.6 && gap > -height && gap < height * 0.35
  }

  /// Whether there is no room for a space between two letters on one line.
  private static func touches(_ rect: CGRect, _ last: CGRect) -> Bool {
    abs(rect.midY - last.midY) < last.height * 0.2 && (-0.3...0.06).contains((rect.minX - last.maxX) / last.height)
  }

  /// The letters of one kind from here on, if they stand in one row.
  private func run(
    in letters: [Letter], from start: Int, gap: CGFloat, _ belongs: (Character) -> Bool
  ) -> (letters: [Letter], end: Int) {
    var found = [letters[start]]
    var end = start + 1
    var index = start + 1
    while index < letters.count {
      let letter = letters[index]
      index += 1
      if letter.character == " " {
        // Only dots are ever printed with spaces between them and still meant as one line.
        if gap < 0.5 { break }
        continue
      }
      guard belongs(letter.character), let last = found.last, !letter.rect.isNull,
        abs(letter.rect.midY - last.rect.midY) < last.rect.height * 0.3,
        letter.rect.minX - last.rect.maxX < max(0.6, last.rect.height * gap), letter.rect.minX > last.rect.minX
      else { break }
      found.append(letter)
      end = index
    }
    return (found, end)
  }

  private mutating func add(_ letters: [Letter], picture: Picture) {
    let rect = letters.reduce(CGRect.null) { $0.union($1.rect) }
    guard !rect.isNull, rect.width > 0 else { return }
    let text = String(letters.map(\.character))
    // Symbol fonts often report a box as some unrelated letter, so a letter on its own gets a look.
    if letters.count == 1, rect.width >= 5, looks < Limits.looksAtLetters, !"aeiyAI0123456789".contains(text) {
      looks += 1
      if let inside = picture.hollowSquare(in: rect.insetBy(dx: -1, dy: -1)) {
        frames.append(Frame(rect: inside))
        return
      }
    }
    // Where the tail of a y ends says less about the line than the foot of any other letter.
    let all = letters.compactMap(\.baseline)
    let sure = letters.filter { !"gpqyQ,;".contains($0.character) }.compactMap(\.baseline)
    let feet = !sure.isEmpty && abs(sure.median - all.median) > 1.5 ? sure : all
    words.append(Word(text: text, rect: rect, baseline: feet.isEmpty ? rect.minY + rect.height * 0.22 : feet.median))
  }

  private mutating func addRule(_ letters: [Letter], source: Rule.Source, picture: Picture) {
    let rect = letters.reduce(CGRect.null) { $0.union($1.rect) }
    guard !rect.isNull, rect.width > 4 else { return }
    // Neighbouring letters reach into this box at both ends, so the ink is measured in the middle.
    let middle = rect.insetBy(dx: min(rect.width * 0.2, 3), dy: source == .underscores ? -rect.height * 0.15 : 0)
    let inks: [CGRect] = letters.compactMap { $0.ink }
    var rule = Rule(
      lo: rect.minX, hi: rect.maxX, near: inks.map(\.minY).median, far: inks.map(\.maxY).median, source: source,
      isBroken: source == .dots)
    if inks.count * 2 <= letters.count || rule.thickness > rect.height * 0.3 || !picture.shows(level: rule) {
      // For some fonts PDFKit says the ink is somewhere else than it is. What can be seen is right.
      guard let ink = picture.inkEdges(in: middle), ink.top - ink.bottom < rect.height * 0.4 else { return }
      (rule.near, rule.far) = (ink.bottom, ink.top)
    }
    rules.append(rule)
  }

  private mutating func addFrame(_ letter: Letter, picture: Picture) {
    guard !letter.rect.isNull else { return }
    let around = letter.rect.insetBy(dx: -1, dy: -1)
    if Self.circles.contains(letter.character) {
      let side = min(letter.rect.width, letter.rect.height) * 0.72
      let middle = letter.rect.middle
      let rect = CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
      if picture.look(at: around).map({ $0.ink > 0.01 }) != false { frames.append(Frame(rect: rect, shape: .circle)) }
    } else if let inside = picture.hollowSquare(in: around) {
      frames.append(Frame(rect: inside))
    }
  }

  // MARK: - Phrases

  /// The lines of the words in one box, from the top, each from left to right.
  static func lines(_ words: [Word]) -> [Phrase] {
    let found = phrases(words, upright: Bands([]) { $0.levelRect() }, frames: Bands([]) { $0 })
      .sorted { $0.baseline > $1.baseline }
    var rows: [[Phrase]] = []
    for phrase in found {
      // Where letters are measured less exactly, words on one line seem to stand at slightly different heights.
      if let first = rows.last?.first, first.baseline - phrase.baseline < min(first.size, phrase.size) * 0.3 {
        rows[rows.count - 1].append(phrase)
      } else {
        rows.append([phrase])
      }
    }
    return rows.flatMap { row in
      let row = row.sorted { $0.rect.minX < $1.rect.minX }
      var joined: [Phrase] = []
      for phrase in row {
        if let last = joined.last, phrase.rect.minX - last.rect.maxX < min(last.size, phrase.size) {
          joined[joined.count - 1] = last.joined(with: phrase)
        } else {
          joined.append(phrase)
        }
      }
      return joined
    }
  }

  /// Joins words into phrases, but never across a printed line or a box.
  static func phrases(_ words: [Word], upright: Bands<Rule>, frames: Bands<CGRect>) -> [Phrase] {
    var phrases: [Phrase] = []
    var rows: [Int: [Int]] = [:]
    for word in words.sorted(by: { $0.rect.minX < $1.rect.minX }) {
      let row = Int((word.baseline / 4).rounded(.down))
      var best: Int?
      for key in row - 2...row + 2 {
        for index in (rows[key] ?? []).suffix(64) {
          let phrase = phrases[index]
          let height = max(phrase.rect.height, word.rect.height)
          let gap = word.rect.minX - phrase.rect.maxX
          guard abs(phrase.baseline - word.baseline) < height * 0.28, gap > -height * 0.5, gap < height * 0.75,
            min(phrase.rect.height, word.rect.height) > height * 0.6
          else { continue }
          if best.map({ phrases[$0].rect.maxX < phrase.rect.maxX }) ?? true { best = index }
        }
      }
      if let index = best {
        let between = CGRect(
          x: phrases[index].rect.maxX - 0.5, y: word.rect.midY - 1,
          width: max(1, word.rect.minX - phrases[index].rect.maxX + 1),
          height: 2)
        // A box around all the words doesn't part them, one standing between them does.
        let isParted = frames.touching(between).contains {
          // Between them, or around the second one only.
          $0.minX > phrases[index].rect.maxX - 3 && ($0.maxX < word.rect.minX + 3 || $0.minX < word.rect.minX + 3)
        }
        if !isParted, upright.touching(between).isEmpty {
          phrases[index].append(word)
          continue
        }
      }
      phrases.append(Phrase(word))
      rows[row, default: []].append(phrases.count - 1)
    }
    return phrases
  }

  /// Marks the letters of words that run up or down the page. Each of them stands alone there, one over the other, all as
  /// wide as their line is high and as high as each letter is wide. The numbers of a list are all as high as each other.
  static func withSidewaysText(_ phrases: [Phrase]) -> [Phrase] {
    let short = phrases.indices.filter { phrases[$0].text.count <= 3 }
      .sorted {
        (phrases[$0].rect.minX.rounded(), phrases[$0].rect.minY) < (
          phrases[$1].rect.minX.rounded(), phrases[$1].rect.minY
        )
      }
    var marked = phrases
    var run: [Int] = []
    func close() {
      let heights = run.map { phrases[$0].rect.height }.sorted()
      guard run.count >= 5, let least = heights.first, heights[heights.count / 2] > least * 1.2 else { return }
      for index in run { marked[index].isSideways = true }
    }
    for index in short {
      let rect = phrases[index].rect
      if let last = run.last.map({ phrases[$0].rect }), abs(rect.minX - last.minX) < 0.6,
        abs(rect.width - last.width) < 0.6,
        (-0.5...last.width * 1.2).contains(rect.minY - last.maxY)
      {
        run.append(index)
      } else {
        close()
        run = [index]
      }
    }
    close()
    return marked
  }

  /// Marks the lines of paragraphs: long ones that start below each other, closer together than anyone could write.
  static func withRunningText(_ phrases: [Phrase]) -> [Phrase] {
    let long = phrases.indices.filter { phrases[$0].text.count >= 18 }
    let bands = Bands(long) { phrases[$0].rect }
    var next: [Int: Int] = [:]
    for index in long {
      let phrase = phrases[index]
      let below = CGRect(
        x: phrase.rect.minX - 2, y: phrase.baseline - phrase.size * 1.6, width: 6, height: phrase.size * 1.2)
      next[index] = bands.touching(below).first { other in
        let drop = phrase.baseline - phrases[other].baseline
        return drop > phrase.size * 0.8 && drop < phrase.size * 1.55 && abs(phrases[other].size - phrase.size) < 1.5
          && abs(phrases[other].rect.minX - phrase.rect.minX) < 3
      }
    }
    var marked = phrases
    let followers = Set(next.values)
    for start in long where !followers.contains(start) {
      var chain = [start]
      while let last = chain.last, let following = next[last], chain.count < 400 { chain.append(following) }
      let letters = chain.reduce(0) { $0 + phrases[$1].text.count }
      // Two long lines can be a question that didn't fit on one.
      guard chain.count >= 3 && letters >= 90 || chain.count == 2 && letters >= 120 else { continue }
      for index in chain { marked[index].isRunning = true }
    }
    return marked
  }
}
