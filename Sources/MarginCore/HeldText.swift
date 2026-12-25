import Foundation

/// One thing that was blacked out, made ready for looking for it on a page.
///
/// The same number can be written with spaces, dashes or neither, and someone who reads a picture
/// gets capitals and accents wrong. So only letters and digits count, and small differences between
/// them don't. Of a name each part counts, see `Hidden.Word`.
struct HeldText: Sendable {
  /// What it is called.
  let original: String
  private let ways: [String]
  private let others: [String]
  private let parts: [(letters: String, kind: Hidden.Word.Part.Kind)]
  /// *de*, *la*
  private let between: Set<String>
  let isName: Bool

  init(_ text: String) { self.init(Hidden.Word(text)) }

  init(_ word: Hidden.Word) {
    original = word.text
    isName = !word.parts.isEmpty
    // *Young, Grace Young* has two parts and not three.
    var seen: Set<String> = []
    parts = word.parts.filter { $0.kind != .between }.map { (Self.joined($0.text), $0.kind) }
      .filter { seen.insert($0.0).inserted }
    between = Set(word.parts.filter { $0.kind == .between }.map { Self.joined($0.text) })
    ways = isName ? [Self.joined(word.text)] : word.ways.map(Self.joined).filter { !$0.isEmpty }
    others = word.others.map(Self.joined)
    tellingParts = isName || ways.isEmpty ? [] : Self.tellingParts(of: word.text, ways)
  }

  /// Nothing in it can be looked for, such as a lone dash.
  var isEmpty: Bool { (ways + others).allSatisfy(\.isEmpty) }
  /// Too short to mean anything elsewhere. A name can have three letters, because it has a capital too.
  var isShort: Bool { !isName && !(ways + others).contains { $0.count >= 4 } }

  /// Says enough to be looked for in the bytes of a file. A single word such as *Page* or *Version*
  /// is part of how every PDF is written, and so is *Length 12*.
  var isDistinct: Bool {
    let words = Self.words(of: original)
    if ways.isEmpty, words.count < 3, original.contains(where: \.isNumber) { return false }
    return words.joined().count >= 6 && (words.count > 1 || original.contains(where: \.isNumber))
  }

  // MARK: Letters

  static func words(of text: String) -> [String] {
    plain(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  private static func joined(_ text: String) -> String { words(of: text).joined() }

  /// The same letter has many numbers: in one piece or in two, wide, joined with the next one, or with an accent that isn't
  /// one for the Mac.
  static func plain(_ text: String) -> String {
    if text.utf8.allSatisfy({ $0 < 0x80 }) { return text.lowercased() }
    let folded = text.precomposedStringWithCompatibilityMapping.folding(
      options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    return String(String.UnicodeScalarView(folded.unicodeScalars.compactMap(plain)))
  }

  /// Nil for what only says how a letter is read or joined: joiners, soft hyphens, the vowels of Arabic and Hebrew, the
  /// raised letters of phonetic script, among them the apostrophes of some languages.
  private static func plain(_ letter: Unicode.Scalar) -> Unicode.Scalar? {
    switch letter.value {
    case 0..<0x80: return letter
    case 0x0131: return "i"
    case 0x0142: return "l"
    case 0x00F8: return "o"
    case 0x0111: return "d"
    case 0x02B0...0x02FF, 0x0591...0x05C7, 0x0610...0x061A, 0x064B...0x065F, 0x0670: return nil
    default: return letter.properties.isDefaultIgnorableCodePoint ? nil : letter
    }
  }

  // MARK: Looking for it

  /// Some words of a page that say it.
  struct Found: Equatable {
    var words: Range<Int>
    /// All of it, and not only the family name or one long number out of it.
    var isWhole: Bool
  }

  /// Whether the letters of it are there at all, in one piece or in several, whatever words they belong to.
  func mayBeFound(among said: Said) -> Bool {
    telling.contains(where: said.has)
  }

  func isFound(in text: String) -> Bool { isFound(among: Said(text)) }

  func isFound(among said: Said) -> Bool { !places(among: said).isEmpty }

  /// Each time some words of a page say it.
  func places(among said: Said) -> [Found] { isName ? names(among: said) : numbers(among: said) }

  /// Wherever it stands the letters of one of these are there, one after another. So whoever looks for hundreds of things on
  /// thousands of pages needn't look where none of them is. `SoughtDetailsTests` holds it against `places`.
  var telling: [String] { isName ? parts.map(\.letters).filter { $0.count > 1 } : ways + others + tellingParts }

  // MARK: Numbers, and all that is looked for as it is

  private func numbers(among said: Said) -> [Found] {
    var found: [Range<Int>: Bool] = [:]
    for way in ways where said.has(way) { for range in Self.ranges(of: way, in: said) { found[range] = true } }
    // *12 High Street* is all there is to look for, and counts beside a bracket or a slash as well.
    for way in others where said.has(way) {
      for range in Self.whole(way, in: said) where ways.isEmpty || said.isApart(range) { found[range] = true }
    }
    for part in tellingParts where said.has(part) {
      for range in Self.ranges(of: part, in: said) where !found.keys.contains(where: { $0.overlaps(range) }) {
        found[range] = false
      }
    }
    // *AB 123 456* is one place, and not *123 456* in it as well.
    let all = found.keys
    return found.filter { one in
      !all.contains { $0 != one.key && $0.lowerBound <= one.key.lowerBound && $0.upperBound >= one.key.upperBound }
    }
    .map { Found(words: $0, isWhole: $1) }.sorted { $0.words.lowerBound < $1.words.lowerBound }
  }

  /// What can be a number by itself, the longest first: each piece without a space in it that has digits and is long enough
  /// to be someone's, and a few of them together. Two numbers can stand beside each other, *4417 1234 5678 9113 04/28*, and
  /// nothing says where one ends.
  let tellingParts: [String]

  private static func tellingParts(of original: String, _ ways: [String]) -> [String] {
    let pieces = original.split(whereSeparator: \.isWhitespace).map { joined(String($0)) }
    let digits = pieces.map { $0.count(where: \.isNumber) }
    let rows = pieces.indices.flatMap { start in
      // No number has more than eight groups.
      (start..<min(start + 8, pieces.count)).filter { end in
        if start == end { return pieces[start].count >= 6 && digits[start] > 0 }
        // How a number begins says little: *020 7946* is each phone of that part of the town.
        return digits[start...end].reduce(0, +) >= (end == pieces.count - 1 ? 7 : 9)
      }
      .map { pieces[start...$0].joined() }
    }
    return Set(rows).subtracting(ways).sorted { ($0.count, $0) > ($1.count, $1) }
  }

  private static func ranges(of wanted: String, in said: Said) -> [Range<Int>] {
    // Long enough that finding it inside something else is no coincidence.
    if wanted.count >= 6 { return inside(said, wanted) }
    // Otherwise it has to be whole words, or 1234 would be found in 512345.
    return whole(wanted, in: said)
  }

  private static func whole(_ wanted: String, in said: Said) -> [Range<Int>] {
    said.words.indices.compactMap { start in
      var candidate = ""
      for (index, word) in said.words[start...].enumerated() {
        candidate += word
        if candidate == wanted { return start..<start + index + 1 }
        if !wanted.hasPrefix(candidate) { break }
      }
      return nil
    }
  }

  /// As if the words had no spaces between them, because the same number can be written in groups.
  private static func inside(_ said: Said, _ wanted: String) -> [Range<Int>] {
    let all = said.joined
    return all.ranges(of: wanted).compactMap { range in
      let (from, to) = (range.lowerBound.utf16Offset(in: all), range.upperBound.utf16Offset(in: all))
      let first = said.word(at: from)
      // *9 June 1994* isn't in *19 June 1994*.
      guard from == said.begins(first) || wanted.allSatisfy(\.isNumber) || wanted.first?.isNumber == false else {
        return nil
      }
      return first..<said.word(at: to - 1) + 1
    }
  }

  // MARK: Names

  private typealias Hit = (part: Int, end: Int)

  /// Every part of a name that says who it is: by itself, or together with another one beside it, in either order and
  /// also with an initial or a second name between them.
  private func names(among said: Said) -> [Found] {
    let there = parts.indices.filter { said.has(parts[$0].letters) }
    guard there.contains(where: { parts[$0].letters.count > 1 }) else { return [] }
    let hits = said.words.indices.map { index -> [Hit] in
      there.compactMap { part in said.length(at: index, of: parts[part].letters).map { (part, index + $0) } }
    }
    /// Whether a part says it by itself there.
    func isAlone(_ part: Int, at index: Int) -> Bool {
      switch parts[part].kind {
      case .anywhere: true
      case .alone: said.isLarge(index)
      case .paired, .between: said.isLarge(index) && said.hasTitle(index)
      }
    }
    /// With capitals, or two that no dictionary has: *smith will* is nobody. Nor are two initials.
    func isPair(_ first: Hit, at start: Int, _ second: Hit, at next: Int) -> Bool {
      let (one, other) = (parts[first.part], parts[second.part])
      return first.part != second.part && abs(first.part - second.part) <= 2
        && max(one.letters.count, other.letters.count) > 1
        && (said.isLarge(start) && said.isLarge(next) || one.kind != .paired && other.kind != .paired)
    }
    /// All of it as it was covered, also without a capital: *grace young*.
    func whole(from index: Int) -> Int? {
      guard parts.count > 1 else { return nil }
      var next = index
      for part in parts.indices {
        if part > 0 { next = said.words[next...].firstIndex { !between.contains($0) } ?? said.words.count }
        guard next < said.words.count, let length = said.length(at: next, of: parts[part].letters) else { return nil }
        next += length
      }
      return next
    }
    // *N O R A  E L L I S*, and names of scripts that have no spaces.
    var found = Self.inside(said, ways[0]).filter { ways[0].count > 2 && said.words[$0].allSatisfy(Self.isUnspaced) }
    for index in said.words.indices where !hits[index].isEmpty {
      // *GraceYoung*, *grace.young@…*
      let isWhole = parts.count > 1 && said.says(ways[0], at: index) || hits[index].count > 1 && said.isLarge(index)
      if isWhole { found.append(index..<index + 1) }
      for hit in hits[index] where isAlone(hit.part, at: index) { found.append(index..<hit.end) }
    }
    found += together(hits, in: said) { isPair($0, at: $1, $2, at: $3) }
    // *Whitlock, Edith Whitlock* are two places, and not one that is said in both orders.
    let whole = said.words.indices.compactMap { index in whole(from: index).map { index..<$0 } }
    return joined(found.filter { range in !whole.contains { $0.overlaps(range) } } + whole, in: said)
  }

  /// The parts of one person, joined: first those that stand as they were covered, then those in the other order. Each time
  /// first what is beside each other, then what has an initial between it, and then two that have nobody else beside them
  /// and a second name between them. *Tenant* between two signatures is none, and nobody has a part twice.
  private func together(_ hits: [[Hit]], in said: Said, isPair: (Hit, Int, Hit, Int) -> Bool) -> [Range<Int>] {
    typealias Person = (words: Range<Int>, first: Hit, last: Hit, start: Int, parts: Set<Int>)
    var people: [Person] = hits.indices.compactMap { index in
      hits[index].first.map { (index..<$0.end, $0, $0, index, Set(hits[index].map(\.part))) }
    }
    for step in 0..<6 {
      var index = 0
      while index + 1 < people.count {
        let (one, next) = (people[index], people[index + 1])
        var beside = one.words.upperBound
        while beside < next.words.lowerBound, between.contains(said.words[beside]) { beside += 1 }
        let gap = next.words.lowerBound - beside
        let isAllowed =
          switch step % 3 {
          case 0: gap == 0
          case 1: gap == 1 && said.mayStandBetween(beside) && said.words[beside].count == 1
          default:
            gap == 1 && said.mayStandBetween(beside) && said.words[beside].count > 1
              && one.parts.count == 1 && next.parts.count == 1
          }
        if isAllowed, (one.last.part < next.first.part) == (step < 3), one.parts.isDisjoint(with: next.parts),
          isPair(one.last, one.start, next.first, next.words.lowerBound)
        {
          people[index] = (
            one.words.lowerBound..<next.words.upperBound, one.first, next.last, next.start, one.parts.union(next.parts)
          )
          people.remove(at: index + 1)
        } else {
          index += 1
        }
      }
    }
    return people.filter { $0.parts.count > 1 }.map(\.words)
  }

  /// Whether nothing says where a word ends: one letter of a line that is spread out, or Chinese, Japanese, Korean, Thai.
  private static func isUnspaced(_ word: String) -> Bool {
    word.count == 1
      || word.unicodeScalars.contains { (0x0E00..<0x0F00).contains($0.value) || (0x2E80..<0xD7B0).contains($0.value) }
  }

  /// Those that lie on each other are one, with an initial that belongs to it.
  private func joined(_ found: [Range<Int>], in said: Said) -> [Found] {
    var ranges: [Range<Int>] = []
    for range in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let last = ranges.last, range.lowerBound < last.upperBound {
        ranges[ranges.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
      } else {
        ranges.append(range)
      }
    }
    return ranges.map { range in
      let isAll = said.says(ways[0], at: range.lowerBound) || said.words[range].joined().contains(ways[0])
      let named = parts.indices.filter { part in
        isAll || range.contains { said.length(at: $0, of: parts[part].letters) != nil }
      }
      let rest = parts.indices.filter { !named.contains($0) }.compactMap { parts[$0].letters.first }
      func isInitial(_ index: Int) -> Bool {
        said.words.indices.contains(index) && said.words[index].count == 1 && said.isLarge(index)
          && rest.contains { said.words[index].first == $0 }
      }
      var (start, end) = (range.lowerBound, range.upperBound)
      while start > 0, between.contains(said.words[start - 1]) { start -= 1 }
      if isInitial(start - 1) { start -= 1 }
      if isInitial(end) { end += 1 }
      return Found(
        words: start..<end,
        isWhole: parts.indices.allSatisfy { named.contains($0) || parts[$0].letters.count < 2 })
    }
  }
}
