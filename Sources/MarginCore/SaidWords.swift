import Foundation

extension HeldText {
  /// The words of a page or of a name, made ready for looking among them.
  struct Said: Sendable {
    /// As they are compared.
    private(set) var words: [String] = []
    /// After how many letters of each word something else begins, as in *Cooper2027* and *CooperJane*.
    private var breaks: [[Int]] = []
    private var areInAddress: [Bool] = []
    private var areSmall: [Bool] = []
    /// Broken at the end of a line, so that the next one belongs to it.
    private var goOn: [Bool] = []
    /// Whether it is the first or the last of what stands together, as *04* and *2026* of *04/02/2026*.
    private var areFirst: [Bool] = []
    private var areLast: [Bool] = []
    /// All words without the spaces between them, and where each begins, in UTF-16.
    private(set) var joined = ""
    private var starts: [Int] = []
    /// It has nothing but the letters of English, and digits.
    private var isPlain = true

    init(_ text: String) {
      for part in Self.parts(of: text) { add(part) }
    }

    init() {}

    struct Part {
      /// Only letters and digits, as they are written.
      let word: Substring
      /// Where it stands in the text, with an apostrophe that it has.
      let source: Substring
      let isInAddress: Bool
      let goesOn: Bool
      let isFirst: Bool
      let isLast: Bool
    }

    mutating func add(_ part: Part) {
      let (plain, breaks) = Self.simple(part.word) ?? Self.any(part.word)
      guard !plain.isEmpty else { return }
      words.append(plain)
      self.breaks.append(breaks)
      areInAddress.append(part.isInAddress)
      areSmall.append(part.word.first?.isLowercase == true)
      goOn.append(part.goesOn)
      areFirst.append(part.isFirst)
      areLast.append(part.isLast)
      starts.append(joined.utf16.count)
      joined += plain
      isPlain = isPlain && plain.utf8.allSatisfy { $0 < 0x80 }
    }

    private static func any(_ word: Substring) -> (plain: String, breaks: [Int]) {
      var plain = ""
      var breaks: [Int] = []
      var last: Character?
      for letter in word {
        if let last, last.isNumber != letter.isNumber || last.isLowercase && letter.isUppercase {
          breaks.append(plain.count)
        }
        plain += HeldText.words(of: String(letter)).joined()
        last = letter
      }
      return (plain, breaks)
    }

    /// The same for a word of plain letters and digits, as nearly all are, in one go. Nil for any other. Every word of a
    /// page comes by here a few times for each copy.
    private static func simple(_ word: Substring) -> (plain: String, breaks: [Int])? {
      enum Kind { case small, capital, digit }
      var plain: [UInt8] = []
      var breaks: [Int] = []
      var last: Kind?
      for byte in word.utf8 {
        let kind: Kind
        switch byte {
        case 0x61...0x7A: kind = .small
        case 0x41...0x5A: kind = .capital
        case 0x30...0x39: kind = .digit
        default: return nil
        }
        if let last, (last == .digit) != (kind == .digit) || last == .small && kind == .capital {
          breaks.append(plain.count)
        }
        plain.append(kind == .capital ? byte + 0x20 : byte)
        last = kind
      }
      return (String(decoding: plain, as: UTF8.self), breaks)
    }

    private static let apostrophes: Set<Character> = ["'", "’", "‘", "ʼ", "ʻ", "`", "´", "′", "＇"]
    /// The Mac doesn't take the Chinese radicals for letters, which some files have in the place of these.
    private static func isPart(_ letter: Character) -> Bool {
      letter.isLetter || letter.isNumber || isWithin(letter)
        || letter.unicodeScalars.contains { (0x2E80..<0x2FE0).contains($0.value) }
    }

    /// What is within a word and no letter of it: an apostrophe, as in *O’Brien*, a soft hyphen, a joiner.
    private static func isWithin(_ letter: Character) -> Bool {
      apostrophes.contains(letter) || letter.unicodeScalars.allSatisfy(\.properties.isDefaultIgnorableCodePoint)
    }

    private static let hyphens: Set<Character> = ["-", "\u{2010}", "\u{2011}", "\u{AD}"]

    /// Letters and digits that stand together, whether that is in an address of a mail or of the web, and whether they go
    /// on in the next line.
    static func parts(of text: String) -> [Part] {
      text.split(whereSeparator: \.isWhitespace).flatMap { raw -> [Part] in
        let isInAddress = Hidden.isAddress(raw)
        let parts = raw.split { !isPart($0) }
        let isBroken = raw.last.map(hyphens.contains) == true
        return parts.enumerated().map { index, part in
          let word = part.contains(where: isWithin) ? part.filter { !isWithin($0) }[...] : part
          let isLast = index == parts.count - 1
          return Part(
            word: word, source: part, isInAddress: isInAddress, goesOn: isBroken && isLast, isFirst: index == 0,
            isLast: isLast)
        }
      }
    }

    // MARK: Asking

    /// Whether some letters are in it at all. Mostly they aren't, and this says so a hundred times faster than looking
    /// where.
    func has(_ letters: String) -> Bool {
      var (all, wanted) = (joined, letters)
      return all.withUTF8 { all in
        wanted.withUTF8 { wanted in
          guard let from = all.baseAddress, let what = wanted.baseAddress, !wanted.isEmpty else { return false }
          return memmem(from, all.count, what, wanted.count) != nil
        }
      }
    }

    /// Where some letters begin and end in `joined`, each time. A page can have thousands of numbers, each of which is looked
    /// for on all of it.
    func places(of letters: String) -> [(from: Int, to: Int)] {
      // Of plain letters each is one byte, and then the Mac finds them a good deal quicker.
      guard isPlain else {
        return joined.ranges(of: letters).map {
          ($0.lowerBound.utf16Offset(in: joined), $0.upperBound.utf16Offset(in: joined))
        }
      }
      var (all, wanted) = (joined, letters)
      return all.withUTF8 { all in
        wanted.withUTF8 { wanted in
          guard let from = all.baseAddress, let what = wanted.baseAddress, !wanted.isEmpty else { return [] }
          var (places, start): ([(from: Int, to: Int)], Int) = ([], 0)
          while start < all.count, let next = memmem(from + start, all.count - start, what, wanted.count) {
            let place = UnsafeRawPointer(from).distance(to: UnsafeRawPointer(next))
            start = place + wanted.count
            places.append((place, start))
          }
          return places
        }
      }
    }

    /// Whether nothing stands together with some words that isn't one of them.
    func isApart(_ range: Range<Int>) -> Bool { areFirst[range.lowerBound] && areLast[range.upperBound - 1] }

    func begins(_ word: Int) -> Int { starts[word] }

    /// The word that a letter of `joined` belongs to.
    func word(at offset: Int) -> Int {
      var (low, high) = (0, starts.count - 1)
      while low < high {
        let middle = (low + high + 1) / 2
        if starts[middle] <= offset { low = middle } else { high = middle - 1 }
      }
      return low
    }

    /// Written as a name is. In an address nobody writes capitals.
    func isLarge(_ word: Int) -> Bool { !areSmall[word] || areInAddress[word] }

    /// *Ms Winter*, and *Winter, Ms* in a list.
    func hasTitle(_ word: Int) -> Bool {
      !areInAddress[word]
        && [word - 1, word + 1].contains { words.indices.contains($0) && Hidden.titles.contains(words[$0]) }
    }

    /// An initial or a second name. With a title somebody else begins: *12 High Street, Ms Ellis*.
    func mayStandBetween(_ word: Int) -> Bool {
      isLarge(word) && !areInAddress[word] && !words[word].contains(where: \.isNumber)
        && !Hidden.titles.contains(words[word])
    }

    /// Over how many words a part of a name goes that begins in this one: two if it is broken at the end of a line. Nil if
    /// the word says something else.
    func length(at index: Int, of part: String) -> Int? {
      let word = words[index]
      if word == part { return 1 }
      // An initial.
      if part.count < 2 { return nil }
      if areInAddress[index] { return begins(word, part, index) || part.count > 3 && word.hasSuffix(part) ? 1 : nil }
      if begins(word, part, index) { return 1 }
      for start in breaks[index] where word.dropFirst(start).hasPrefix(part) && mayEnd(index, after: start + part.count)
      {
        return 1
      }
      guard goOn[index], index + 1 < words.count, part.hasPrefix(word) else { return nil }
      let rest = part.dropFirst(word.count)
      return words[index + 1].hasPrefix(rest) && mayEnd(index + 1, after: rest.count) ? 2 : nil
    }

    /// Whether one word says all of it without a space: *noraellis*, *NoraEllis2027*.
    func says(_ whole: String, at index: Int) -> Bool {
      whole.count > 5 && (begins(words[index], whole, index) || areInAddress[index] && words[index].contains(whole))
    }

    private func begins(_ word: String, _ part: String, _ index: Int) -> Bool {
      word.hasPrefix(part) && mayEnd(index, after: part.count)
    }

    /// Whether what stands after some letters of a word doesn't belong to them. Small letters that go on do: *Cooper* isn't
    /// in *cooperate*. A digit or a capital doesn't, nor an *s*, and in an address nothing says where a name ends.
    private func mayEnd(_ word: Int, after count: Int) -> Bool {
      count >= words[word].count || areInAddress[word] || breaks[word].contains(count)
        || words[word].dropFirst(count) == "s"
    }
  }
}

extension Hidden {
  /// Of a mail or of the web. Whatever words it is made of, it belongs to somebody.
  public static func isAddress(_ word: some StringProtocol) -> Bool {
    guard word.utf8.contains(where: { $0 == UInt8(ascii: "@") || $0 == UInt8(ascii: ".") || $0 == UInt8(ascii: ":") })
    else { return false }
    return word.contains("@") || word.contains("://") || word.lowercased().hasPrefix("www.")
      // Not *N.Ellis* and *Dr.Ellis*, which only have no space.
      || word.range(
        of: #"(\p{L}\.\p{Ll}{2,}|\p{L}{2}\.\p{Lu}{2,3})(/|[.,;:)]*$)"#, options: .regularExpression) != nil
  }
}
