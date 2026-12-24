import Foundation

/// Which of the words to look for say nothing new, because more of the same was covered as well.
///
/// *Young* covered in *Dear Ms. Young* is a part of *Grace M Young*, which was covered too. By itself it would be looked
/// for by itself, and find *Young savers*. What was covered already says what a part of it is worth: there *Young* needs
/// company. The street of an address is the same, and so is a number in other groups. The end of a number isn't. It makes no difference who covered which of
/// them, on which page, or what came first.
struct CoveredParts {
  /// The numbers of the words that are left out.
  private(set) var isLeftOut: Set<Int> = []

  private let words: [Hidden.Word]
  private let held: [HeldText]
  /// The letters of the parts of each name, without initials.
  private let parts: [Set<String>]
  private var names: [String: [Int]] = [:]

  init(_ words: [Hidden.Word]) {
    self.words = words
    held = words.map { HeldText($0) }
    parts = words.map(Self.parts)
    guard words.count > 1 else { return }
    for index in words.indices { for part in parts[index] { names[part, default: []].append(index) } }
    leaveOutNames()
    leaveOutNumbers()
  }

  static func parts(of word: Hidden.Word) -> Set<String> {
    Set(word.parts.filter { $0.kind != .between }.map { stem($0.text) }.filter { $0.count > 1 })
  }

  /// *the Smiths* are called Smith.
  private static func stem(_ text: String) -> String {
    let letters = HeldText.words(of: text).joined()
    return letters.count > 4 && letters.hasSuffix("s") ? String(letters.dropLast()) : letters
  }

  // MARK: Names

  private mutating func leaveOutNames() {
    let (words, held, parts) = (words, held, parts)
    // *Grace M Young* and *Grace Anne Young* are found because of *Grace Young*, all of them.
    leaveOut { $0 != $1 && Self.isAll(of: words[$0].text, saidBecauseOf: held[$1]) }
    leaveOut { parts[$0].isSubset(of: parts[$1]) }
  }

  /// Leaves out each name that says nothing beside another one. Of two that say the same the shorter one stays, or the first.
  private mutating func leaveOut(_ saysNothing: (_ name: Int, _ beside: Int) -> Bool) {
    for index in words.indices where !parts[index].isEmpty && !isLeftOut.contains(index) {
      let near = Set(parts[index].flatMap { names[$0] ?? [] }).subtracting(isLeftOut)
      let isNothing = near.contains { other in
        guard other != index, saysNothing(index, other) else { return false }
        return (parts[other].count, other) < (parts[index].count, index) || !saysNothing(other, index)
      }
      if isNothing { isLeftOut.insert(index) }
    }
  }

  /// Whether each word of a text is found because of another name. *Holloway-Nakamura* is one word, and was covered as one
  /// because of *Holloway*.
  private static func isAll(of text: String, saidBecauseOf held: HeldText) -> Bool {
    var (said, words) = (HeldText.Said(), [Range<Int>]())
    for word in text.split(whereSeparator: \.isWhitespace) {
      let start = said.words.count
      for part in HeldText.Said.parts(of: String(word)) { said.add(part) }
      if said.words.count > start { words.append(start..<said.words.count) }
    }
    let found = held.places(among: said).map(\.words)
    return words.allSatisfy { word in found.contains { $0.overlaps(word) } }
  }

  // MARK: Numbers and addresses

  private mutating func leaveOutNumbers() {
    let whole = words.indices.filter { words[$0].parts.isEmpty }
    guard !whole.isEmpty else { return }
    let letters = words.map { HeldText.words(of: ($0.ways + $0.others).first ?? "").joined() }
    // *N O R A  E L L I S*
    let joined = Set(words.filter { !$0.parts.isEmpty }.map { HeldText.words(of: $0.text).joined() })
    var pieces: [String: [Int]] = [:]
    for index in whole {
      if joined.contains(letters[index]) { isLeftOut.insert(index) }
      let own =
        (words[index].ways + words[index].others).map { HeldText.words(of: $0).joined() }
        + HeldText.words(of: words[index].text)
      for piece in Set(own) { pieces[piece, default: []].append(index) }
    }
    for index in whole where !isLeftOut.contains(index) {
      let others = (pieces[letters[index]] ?? []).filter { $0 != index && !isLeftOut.contains($0) }
      // The same number in other groups, or the same day in another order. The first stays.
      let isNothing = others.contains { other in
        letters[other].count > letters[index].count
          ? Self.isAll(of: words[index].text, saidBecauseOf: held[other]) : other < index
      }
      if isNothing { isLeftOut.insert(index) }
    }
    // Its beginning or its end, if that is found because of it. *4417* by itself isn't: somebody who covers the end of a
    // card as well means it. In the order of the alphabet what goes on after it comes right behind it. A number over
    // another one is one by itself, and is called like that.
    for isEnd in [false, true] {
      let all = whole.filter { !isLeftOut.contains($0) }
        .map { (index: $0, letters: isEnd ? String(letters[$0].reversed()) : letters[$0]) }
        .sorted { ($0.letters, $0.index) < ($1.letters, $1.index) }
      for (one, next) in zip(all, all.dropFirst())
      where next.letters.count > one.letters.count && next.letters.hasPrefix(one.letters)
        && !(words[one.index].text.contains(" ") && held[next.index].tellingParts.contains(letters[one.index]))
        && Self.isAll(of: words[one.index].text, saidBecauseOf: held[next.index])
      {
        isLeftOut.insert(one.index)
      }
    }
  }
}
