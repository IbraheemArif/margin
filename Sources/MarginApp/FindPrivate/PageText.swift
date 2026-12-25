import CoreGraphics
import Foundation
import MarginCore

/// The words of a page as somebody reads them: cells beside each other, and passages of lines under each other that belong
/// together, such as a paragraph, an address or what stands in one cell of a table.
struct PageText: Sendable {
  /// Words that stand next to each other on one line.
  struct Cell: Sendable {
    /// Among `tokens`.
    var tokens: Range<Int>
    let area: CGRect
    /// Of one of its lines. A heading is higher.
    let height: CGFloat
    /// Which of the passages it belongs to.
    var passage = 0
  }

  /// Something that was typed on the page.
  struct Typed: Sendable {
    var mark: Mark.ID
    var text: String
    var area: CGRect
    /// What its blank is called, if it was written in one.
    var asked: String?
  }

  /// Passage after passage, in reading order, each from its first line to its last.
  private(set) var tokens: [Token] = []
  private(set) var cells: [Cell] = []
  private(set) var passages: [Range<Int>] = []
  /// Which cell each token stands in.
  private(set) var cellOfToken: [Int] = []
  /// What the blanks are called in which something was typed, by its cell.
  private(set) var asked: [Int: String] = [:]

  init(_ words: [PageWord], typed: [Typed] = []) {
    let lean = Self.lean(of: words)
    var words = words
    if lean != 0 {
      words = words.map { $0.applying(CGAffineTransform(translationX: 0, y: -lean * $0.area.midX)) }
    }
    var rough = Self.cells(of: words).map { Rough(tokens: Self.tokens(of: $0)) }
    for (index, item) in typed.enumerated() {
      let area = item.area.offsetBy(dx: 0, dy: -lean * item.area.midX)
      let tokens = item.text.split(whereSeparator: \.isWhitespace).map {
        Token(String($0), in: area, line: -1 - index, mark: item.mark)
      }
      rough.append(Rough(tokens: tokens, asked: item.asked))
    }
    rough.removeAll { $0.tokens.isEmpty }
    rough = Self.withBoxesJoined(rough)
    Self.markRows(&rough)
    let next = Self.goingOn(rough)
    let isNext = Set(next.values)
    for first in rough.indices where !isNext.contains(first) {
      var chain = [first]
      while let below = next[chain[chain.count - 1]] { chain.append(below) }
      add(chain.map { rough[$0] })
    }
    if lean != 0 { for index in tokens.indices { tokens[index].lift = lean * tokens[index].area.midX } }
  }

  /// A cell before it is known what belongs together.
  private struct Rough {
    var tokens: [Token]
    let area: CGRect
    let height: CGFloat
    let asked: String?
    /// How many others stand beside it.
    var beside = 0
    /// It is a cell of a real table: two others at least begin at exactly the same height.
    var isInTable = false

    init(tokens: [Token], asked: String? = nil) {
      (self.tokens, self.asked) = (tokens, asked)
      area = tokens.reduce(CGRect.null) { $0.union($1.area) }
      height = tokens.map(\.area.height).max() ?? 0
    }
    var isTyped: Bool { tokens[0].mark != nil }
    var endsBroken: Bool { tokens.last?.text.last.map { "-\u{AD}\u{2010}".contains($0) } == true }
  }

  private mutating func add(_ chain: [Rough]) {
    let start = tokens.count
    let right = chain.map(\.area.maxX).max() ?? 0
    let width = right - (chain.map(\.area.minX).min() ?? 0)
    for (index, cell) in chain.enumerated() {
      let first = tokens.count
      tokens += cell.tokens
      tokens[first].gap = .passage
      if index > 0, let next = cell.tokens.first {
        let before = chain[index - 1]
        // A line that had room for the next word ends where somebody ended it.
        let isFull = before.area.maxX + next.area.width + before.height * 0.25 > right
        // In a paragraph, and in the narrow columns of a table. An address is broken where somebody wanted it.
        let isNarrow = chain[0].isInTable && chain.count < 7 && width < before.height * 14
        // *Animal: …* and *2. Name* begin something new.
        let isEntry =
          cell.tokens.prefix(2).contains { $0.back == ":" }
          || cell.tokens.count > 1 && cell.tokens[0].isDigits && cell.tokens[0].back == "." && cell.tokens[1].isLarge
        tokens[first].gap =
          before.endsBroken || !isEntry && isNarrow || !isEntry && isFull && width > before.height * 20
          ? .broken : .line
      }
      asked[cells.count] = cell.asked
      cells.append(Cell(tokens: first..<tokens.count, area: cell.area, height: cell.height, passage: passages.count))
      cellOfToken += Array(repeating: cells.count - 1, count: cell.tokens.count)
    }
    passages.append(start..<tokens.count)
  }

  /// How much higher the lines of a page end than they begin, for each point to the right. 0 unless it was scanned a little
  /// crooked. The boxes round the lines of such a page lie on each other, and nobody could tell which one goes on where.
  static func lean(of words: [PageWord]) -> CGFloat {
    var leans: [CGFloat] = []
    var start = 0
    for end in words.indices where end + 1 == words.count || words[end + 1].line != words[end].line {
      let (first, last) = (words[start].area, words[end].area)
      start = end + 1
      guard last.midX - first.midX > max(first.height, last.height) * 8 else { continue }
      leans.append((last.midY - first.midY) / (last.midX - first.midX))
    }
    guard leans.count > 2 else { return 0 }
    let usual = leans.sorted()[leans.count / 2]
    // Less makes no difference, and nobody lays a page into a scanner more crooked than that.
    return (0.003..<0.2).contains(abs(usual)) ? usual : 0
  }

  // MARK: Asking

  /// Whether a word goes on with the one before it, on its line or because the line was full.
  func isJoined(_ index: Int) -> Bool { tokens[index].gap == .space || tokens[index].gap == .broken }

  func passage(of index: Int) -> Range<Int> { passages[cells[cellOfToken[index]].passage] }

  /// Whether some words don't belong together, because another passage begins among them.
  func isApart(_ words: Range<Int>) -> Bool { words.dropFirst().contains { tokens[$0].gap == .passage } }

  func said(_ words: Range<Int>) -> String { written(words).withoutLoosePunctuation }

  /// As it is printed: what was cut out of one word has no space between it.
  func written(_ words: Range<Int>) -> String {
    words.reduce(into: "") { said, index in
      if index > words.lowerBound, !isCut(index) { said += " " }
      said += tokens[index].text
    }
  }

  /// Whether a token and the one before it are one printed word: *ELLIS/* and *NORA*.
  func isCut(_ index: Int) -> Bool {
    guard index > 0, let word = tokens[index].word, tokens[index].cut != nil, tokens[index - 1].cut != nil else {
      return false
    }
    return tokens[index].gap == .space && tokens[index - 1].word == word
  }

  // MARK: Cells

  private static func cells(of words: [PageWord]) -> [[PageWord]] {
    var cells: [[PageWord]] = []
    for word in words {
      if let last = cells.last?.last, last.line == word.line, word.area.minX >= last.area.minX,
        word.area.minX - last.area.maxX < max(last.area.height, word.area.height) * 1.1
      {
        cells[cells.count - 1].append(word)
      } else {
        cells.append([word])
      }
    }
    return cells
  }

  /// A digit in each box, or a few, are one number.
  private static func withBoxesJoined(_ cells: [Rough]) -> [Rough] {
    let rows = BoxedDigits.rows(
      among: cells.map { cell in
        BoxedDigits.Part(text: cell.tokens.map(\.text).joined(separator: " "), area: cell.area, asked: cell.asked)
      })
    guard !rows.isEmpty else { return cells }
    var cells = cells
    for row in rows {
      cells[row[0]] = Rough(tokens: row.flatMap { cells[$0].tokens }, asked: row.compactMap { cells[$0].asked }.first)
      for index in row.dropFirst() { cells[index].tokens = [] }
    }
    return cells.filter { !$0.tokens.isEmpty }
  }

  private static func markRows(_ cells: inout [Rough]) {
    for row in rows(of: cells.map(\.area)) {
      for index in row {
        cells[index].beside = row.count - 1
        cells[index].isInTable =
          row.count { abs(cells[$0].area.maxY - cells[index].area.maxY) < cells[index].height * 0.08 } > 2
      }
    }
  }

  private static func tokens(of words: [PageWord]) -> [Token] {
    var tokens: [Token] = []
    for word in joinedLetters(words) {
      // A point or a comma that a font sets a little apart belongs to the word before it.
      if let last = tokens.last, word.text.allSatisfy({ ".,;:’'”)".contains($0) }),
        word.area.minX - last.area.maxX < word.area.height * 0.4
      {
        var printed = last.word ?? word
        printed.join(word)
        tokens[tokens.count - 1] = Token(last.text + word.text, of: printed, in: last.area.union(word.area))
        continue
      }
      tokens += MachineLine.tokens(of: word) ?? parts(of: word)
    }
    return tokens
  }

  /// An email address has at most 254 letters, and nothing else that is looked for is as long.
  private static let longest = 300

  /// *Name:Miller* and *Miller—Director* are two words, *姓名0104* as well, and an endless one is cut. Where the second
  /// begins is reckoned by counting letters, which is enough for reading them and not for covering one, see `Token.place`.
  private static func parts(of word: PageWord) -> [Token] {
    let letters = Array(word.text)
    let cuts = cuts(in: letters)
    guard !cuts.isEmpty else { return [Token(word.text, of: word)] }
    return zip([0] + cuts, cuts + [letters.count]).map { from, to in
      let width = word.area.width / CGFloat(letters.count)
      let area = CGRect(
        x: word.area.minX + width * CGFloat(from), y: word.area.minY, width: width * CGFloat(to - from),
        height: word.area.height)
      return Token(String(letters[from..<to]), of: word, in: area, letters: from..<to)
    }
  }

  /// *MILLER/ANNA*, *ELLIS-HART/NORA* and *PENN/T*, as an airline writes it, also with a comma or a bracket.
  private static func isTicketName(_ letters: [Character]) -> Bool {
    let isSign: (Character) -> Bool = { "(),.;:".contains($0) }
    let letters = letters.drop(while: isSign).reversed().drop(while: isSign).reversed()
    let parts = letters.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0].count > (parts[1].count > 1 ? 1 : 2), !parts[1].isEmpty else { return false }
    return parts.allSatisfy { part in
      part.first?.isLetter == true && part.last?.isLetter == true
        && part.allSatisfy { $0.isLetter && !$0.isLowercase || "-'’".contains($0) }
    }
  }

  private static func cuts(in letters: [Character]) -> [Int] {
    // *EMP#*
    if letters.count > 2, letters.last == "#" { return [letters.count - 1] }
    if letters.count > 4, letters.contains("/"), isTicketName(letters) {
      return [(letters.firstIndex(of: "/") ?? 0) + 1]
    }
    func isEastern(_ letter: Character) -> Bool {
      letter.unicodeScalars.contains { (0x2E80..<0xD7B0).contains($0.value) }
    }
    guard letters.count > 2, letters.count > longest || letters.contains(where: { ":—–".contains($0) || isEastern($0) })
    else { return [] }
    let isAddress = Hidden.isAddress(String(letters.prefix(longest)))
    var (cuts, last): ([Int], Int) = ([], 0)
    for index in letters.indices.dropFirst() {
      let (before, here) = (letters[index - 1], letters[index])
      let isAfterSign =
        !isAddress && index > 1 && letters[index - 2].isLetter
        && (before == ":" ? here.isLetter || here.isNumber : "—–".contains(before) && here.isLetter)
      let isOtherScript =
        isEastern(before) != isEastern(here) && (before.isLetter || before.isNumber) && (here.isLetter || here.isNumber)
      guard isAfterSign || isOtherScript || index - last >= longest else { continue }
      cuts.append(index)
      last = index
    }
    return cuts
  }

  /// *N O R A  E L L I S* and a digit in each box, put together to the words they are.
  private static func joinedLetters(_ words: [PageWord]) -> [PageWord] {
    func isLetter(_ word: PageWord) -> Bool {
      let signs = word.text.count { $0.isLetter || $0.isNumber }
      return signs == 1 && word.text.count < 3 || signs == 0 && word.text.count == 1
    }
    var all: [PageWord] = []
    var start = 0
    while start < words.count {
      let end = words[start...].firstIndex { !isLetter($0) } ?? words.count
      let run = words[start..<max(end, start + 1)]
      start = run.endIndex
      guard run.count > 3, run.contains(where: { $0.text.contains { $0.isLetter || $0.isNumber } }) else {
        all += run
        continue
      }
      let gaps = zip(run, run.dropFirst()).map { $1.area.minX - $0.area.maxX }
      let usual = gaps.sorted()[gaps.count / 2]
      let isNumber = run.allSatisfy { !$0.text.contains(where: \.isLetter) }
      for (index, word) in run.enumerated() {
        let isNew = index > 0 && !isNumber && gaps[index - 1] > usual + max(word.area.height * 0.2, 1)
        if index > 0, !isNew, var last = all.popLast() {
          last.text += word.text
          last.join(word)
          all.append(last)
        } else {
          all.append(word)
        }
      }
    }
    return all
  }

  // MARK: Passages

  /// For each cell the one under it that goes on with it, if there is one.
  private static func goingOn(_ cells: [Rough]) -> [Int: Int] {
    let order = cells.indices.sorted { (cells[$1].area.maxY, $0) < (cells[$0].area.maxY, $1) }
    var (next, taken): ([Int: Int], Set<Int>) = ([:], [])
    for (place, index) in order.enumerated() {
      let cell = cells[index]
      guard !cell.isTyped else { continue }
      for below in order[(place + 1)...] {
        let other = cells[below]
        let gap = cell.area.minY - other.area.maxY
        if gap > cell.height { break }
        // A row with as many cells as the one above it is another entry of the table, and not its next line.
        let isEntry = cell.isInTable && other.isInTable && other.beside >= cell.beside
        guard gap > -cell.height * 0.35, !other.isTyped, !taken.contains(below), !isEntry || cell.endsBroken,
          max(cell.height, other.height) < min(cell.height, other.height) * 1.2
        else { continue }
        // Lines of a paragraph can be further apart than those in a cell of a table, and begin a little to the side.
        let isWide = cell.area.width > cell.height * 20 && cell.beside == 0 && other.beside == 0
        let isAligned =
          abs(cell.area.minX - other.area.minX) < cell.height * (isWide ? 3 : 0.4)
          || isWide && abs(cell.area.midX - other.area.midX) < 2
        guard isAligned, gap < cell.height * (isWide || cell.beside == 0 ? 0.75 : cell.isInTable ? 0.35 : 0.5) else {
          continue
        }
        next[index] = below
        taken.insert(below)
        break
      }
    }
    return next
  }

  /// Which areas stand beside each other, from the top down and from left to right.
  static func rows(of areas: [CGRect]) -> [[Int]] {
    var rows: [(middle: CGFloat, all: [Int])] = []
    for index in areas.indices.sorted(by: { (areas[$1].midY, $0) < (areas[$0].midY, $1) }) {
      if let last = rows.last, last.middle - areas[index].midY < areas[index].height * 0.4 {
        rows[rows.count - 1].all.append(index)
      } else {
        rows.append((areas[index].midY, [index]))
      }
    }
    return rows.map { $0.all.sorted { (areas[$0].minX, $0) < (areas[$1].minX, $1) } }
  }
}
