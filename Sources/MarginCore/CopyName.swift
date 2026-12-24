import Foundation

/// What a copy is called where others can read it: as a file, in a mail, or in the list of a printer.
///
/// Only `Hidden` makes one, and whatever writes, sends or prints a copy takes nothing else. So no way out can be added
/// that forgets to ask whether the name says something that is blacked out.
public struct CopyName: Equatable, Sendable {
  public let text: String
  /// The parts of it that are blacked out in the document, as they are written in it.
  public let says: [String]

  fileprivate init(_ text: String, says: [String] = []) {
    self.text = text
    self.says = says
  }

  /// The same with an ending of ours, such as *copy*, which can't say anything.
  /// One that has nothing to do with the document, such as *Document*.
  static func neutral(_ text: String) -> CopyName { CopyName(text) }

  public func with(ending: String) -> CopyName { CopyName(text + ending, says: says) }
}

extension Hidden {
  /// A name as somebody gave it, and what it says.
  public func name(_ text: String) -> CopyName {
    CopyName(text, says: places(inName: text).map { String(text[$0]) })
  }

  /// The same name without what is blacked out in the document.
  ///
  /// - Parameters:
  ///   - other: What it is called if nothing is left of it.
  ///   - isSeen: Whether somebody sees the name before the file is there. Otherwise it is `other` as well while nobody could
  ///     read what is under some black, because it may be the name.
  public func cleaned(_ text: String, orElse other: String, isSeen: Bool = true) -> CopyName {
    if !isSeen, !unread(in: []).isEmpty { return CopyName(other) }
    var name = text
    // What is left can say something again, once what stood in between is gone.
    for _ in 0..<5 {
      let places = places(inName: name)
      if places.isEmpty { return CopyName(name) }
      name = Self.cut(places, from: name)
      if !name.contains(where: { $0.isLetter || $0.isNumber }) { break }
    }
    return CopyName(other)
  }

  /// Where a name says something that is hidden. People write a name of a file in every way: *Ellis, Nora*,
  /// *nora_ellis*, *NoraEllis2027*. So each part of somebody's name counts here, also without a capital, and the whole of it
  /// without spaces. Only a word that everybody uses needs another part of the same name in it, or a title.
  private func places(inName name: String) -> [Range<String.Index>] {
    let letters = NameLetters(name, initials: Set(notInNames.filter { $0.value == 2 }.compactMap(\.key.first)))
    let paired = pairedInNames.filter { part, others in
      others.union(Self.titles).contains { !letters.places(of: $0, least: 2).isEmpty }
    }
    return letters.joined(
      notInNames.flatMap { letters.places(of: $0.key, least: $0.value) }
        + paired.keys.flatMap { letters.places(of: $0, least: 2) })
  }

  // MARK: Taking it out

  private static let between = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—_,.;:&+/"))
  private static let brackets: [(Character, Character)] = [("(", ")"), ("[", "]")]
  /// They lead to what was taken out, and would hang in the air.
  private static let leading: Set = [
    "for", "of", "to", "from", "by", "and", "with", "für", "von", "an", "de", "pour", "à",
  ]

  private static func cut(_ places: [Range<String.Index>], from name: String) -> String {
    var pieces: [String] = []
    var start = name.startIndex
    for place in places {
      pieces.append(String(name[start..<place.lowerBound]))
      start = place.upperBound
    }
    pieces.append(String(name[start...]))
    var result = pieces.removeFirst()
    for piece in pieces {
      var piece = piece[...]
      // *Nora Ellis's*
      for ending in ["'s", "’s"] where piece.lowercased().hasPrefix(ending) { piece = piece.dropFirst(ending.count) }
      result = joined(result, String(piece))
    }
    result = result.trimmingCharacters(in: between)
    // A name began with a capital, and still does.
    guard name.first(where: \.isLetter)?.isUppercase == true else { return result }
    return result.prefix(1).uppercased() + result.dropFirst()
  }

  /// What stood before and after something that was taken out, with one of the signs that parted them.
  private static func joined(_ before: String, _ after: String) -> String {
    var (head, tail) = (before, after)
    var gap = ""
    func isSign(_ letter: Character) -> Bool { letter.unicodeScalars.allSatisfy(between.contains) }
    func trim() {
      while let last = head.last, isSign(last) { gap = String(head.removeLast()) + gap }
    }
    trim()
    let word = head.split(whereSeparator: { !$0.isLetter }).last.map(String.init) ?? ""
    if head.hasSuffix(word), leading.contains(word.lowercased()), !gap.isEmpty {
      head.removeLast(word.count)
      gap = ""
      trim()
    }
    var parted = ""
    while let first = tail.first, isSign(first) { parted.append(tail.removeFirst()) }
    for (open, close) in brackets {
      // *(Nora Ellis)* leaves nothing, and *(Nora Ellis, 2027)* leaves the year in its brackets.
      if head.last == open, tail.first == close {
        head.removeLast()
        tail.removeFirst()
        gap = ""
        trim()
      } else if head.last == open {
        return head + tail
      } else if tail.first == close {
        return head + tail
      }
    }
    if head.isEmpty || tail.isEmpty { return head + tail }
    return head + (gap.isEmpty ? parted.isEmpty ? " " : parted : gap) + tail
  }
}

/// The letters and digits of a name, without capitals and accents, and where each of them stands in it.
private struct NameLetters {
  private let name: String
  private var letters: [Character] = []
  private var places: [Range<String.Index>] = []
  /// Whether a word begins with a letter, or ends with it.
  private var begins: [Bool] = []
  private var ends: [Bool] = []
  /// What the parts of the names that are looked for begin with.
  private let initials: Set<Character>

  init(_ name: String, initials: Set<Character>) {
    (self.name, self.initials) = (name, initials)
    var isInWord = false
    var last: Character = " "
    for index in name.indices {
      let plain = HeldText.words(of: String(name[index])).joined()
      // *NoraEllis* is two words, and so is *Ellis2027*.
      let isNew = !isInWord || last.isLowercase && name[index].isUppercase || last.isNumber != name[index].isNumber
      if plain.isEmpty || isNew, !ends.isEmpty { ends[ends.count - 1] = true }
      for (number, letter) in plain.enumerated() {
        letters.append(letter)
        places.append(index..<name.index(after: index))
        begins.append(isNew && number == 0)
        ends.append(false)
      }
      isInWord = !plain.isEmpty
      last = name[index]
    }
    if !ends.isEmpty { ends[ends.count - 1] = true }
  }

  /// As whole words, wherever one begins. Something long is found inside of other words as well, and something as short as
  /// *Li* only where it has a capital.
  func places(of wanted: String, least: Int) -> [Range<Int>] {
    let wanted = Array(wanted)
    guard wanted.count >= least || wanted.count > 1 && !wanted.allSatisfy(\.isASCII), wanted.count <= letters.count
    else { return [] }
    var found: [Range<Int>] = []
    var start = 0
    while start + wanted.count <= letters.count {
      var end = start + wanted.count
      let isIt = letters[start..<end].elementsEqual(wanted)
      // *The Smiths*
      if isIt, wanted.count > 3, !ends[end - 1], end < letters.count, letters[end] == "s", ends[end] { end += 1 }
      let isWhole =
        begins[start] && ends[end - 1] && (wanted.count > 2 || name[places[start]].first?.isLowercase == false)
      if isIt, isWhole || wanted.count >= 8 {
        found.append(start..<end)
        start = end
      } else {
        start += 1
      }
    }
    return found
  }

  /// Whether a letter stands by itself and begins one of the names.
  private func isInitial(_ index: Int) -> Bool {
    letters.indices.contains(index) && begins[index] && ends[index] && initials.contains(letters[index])
  }

  /// In the order of the name, and as one where nothing but signs is between them.
  func joined(_ found: [Range<Int>]) -> [Range<String.Index>] {
    var all: [Range<Int>] = []
    // *N. Ellis* and *Ellis, N*
    let found = found.map { range in
      let start = isInitial(range.lowerBound - 1) ? range.lowerBound - 1 : range.lowerBound
      return start..<(isInitial(range.upperBound) ? range.upperBound + 1 : range.upperBound)
    }
    for range in found.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let last = all.last, range.lowerBound <= last.upperBound {
        all[all.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
      } else {
        all.append(range)
      }
    }
    return all.map { places[$0.lowerBound].lowerBound..<places[$0.upperBound - 1].upperBound }
  }
}
