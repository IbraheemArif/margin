import Foundation
import os

/// A part of a file, and what in it is only how a PDF is written.
///
/// Every PDF is full of numbers that are nobody's: where its objects lie, how long they are, where a word is put on its
/// page, when it was made. One of them can be the very number that somebody covered, such as *000002* or the date of
/// today. What was left behind stands somewhere else: in a string, a name, a comment, or in a stream that has no numbers
/// of its own.
final class CopyPart: Sendable {
  private let bytes: Data
  /// Whether it follows the rules of PDF, as everything outside of the streams does and the instructions that draw.
  private let isWritten: Bool
  /// What each of its bytes is there for. Hardly ever does anybody have to know, and then it is worked out once.
  private let own = OSAllocatedUnfairLock<[OwnNumbers.Kind]?>(initialState: nil)

  init(_ bytes: Data, isWritten: Bool) { (self.bytes, self.isWritten) = (bytes, isWritten) }

  /// How often it says something, up to `most`.
  func count(of sought: SoughtWords, most: Int) -> Int {
    var count = 0
    for (index, form) in sought.forms.enumerated() {
      var from = 0
      while count < most, let place = bytes.offset(of: form, from: from) {
        let least: OwnNumbers.Kind = index == 0 ? .written : .colour
        if !isWritten || kinds(at: place..<place + form.count).contains(where: { $0 < least }) { count += 1 }
        from = place + 1
      }
    }
    return count
  }

  private func kinds(at place: Range<Int>) -> ArraySlice<OwnNumbers.Kind> {
    own.withLock { own in
      let all = own ?? OwnNumbers.marked(in: [UInt8](bytes))
      own = all
      return all[place]
    }
  }
}

extension [SoughtWords] {
  /// Which of them are said, in their order. A few are asked about at once, and many by several threads.
  func isSaid(threads: Int, _ isSaid: @Sendable (SoughtWords) -> Bool) -> [Bool] {
    let length = 64
    guard threads > 1, count > length else { return map(isSaid) }
    var answers = [Bool](repeating: false, count: count)
    answers.withUnsafeMutableBufferPointer { answers in
      nonisolated(unsafe) let answers = answers
      let line = OSAllocatedUnfairLock(initialState: 0)
      DispatchQueue.concurrentPerform(iterations: Swift.min(threads, (count + length - 1) / length)) { _ in
        while true {
          let start = line.withLock { next in
            defer { next += length }
            return next
          }
          guard start < count else { return }
          for index in start..<Swift.min(start + length, count) { answers[index] = isSaid(self[index]) }
        }
      }
    }
    return answers
  }
}

/// Words to look for in the bytes of a file: as they are, in the usual encodings and as hex digits.
struct SoughtWords: Sendable {
  let words: String
  /// How often each of these objects may say them, because they are the words of a page that someone left where they are.
  let known: [Int: Int]
  /// The first is as they are.
  let forms: [Data]

  init(_ words: String, besides known: [Int: Int] = [:]) {
    (self.words, self.known) = (words, known)
    let hex = words.utf8.map { String($0, radix: 16) }.joined()
    forms = [
      Data(words.utf8), words.data(using: .utf16BigEndian), words.data(using: .utf16LittleEndian), Data(hex.utf8),
      Data(hex.uppercased().utf8),
    ].compactMap { $0 }.filter { !$0.isEmpty }
  }
}

fileprivate enum OwnNumbers {
  /// What a byte is there for.
  enum Kind: UInt8, Comparable, Sendable {
    case somebodys
    /// How a PDF is written, so its letters and digits mean nothing. In another encoding they aren't what they look like.
    case written
    /// A part of a list of colours, which means nothing in any encoding: two greys are *000111*.
    case colour

    static func < (one: Kind, other: Kind) -> Bool { one.rawValue < other.rawValue }
  }

  /// What stands between the numbers: the words of the file itself, and those that draw on a page.
  private static let words = Set(
    """
    obj endobj stream endstream R xref trailer startxref n f true false null
    b B b* B* BDC BI BMC BT BX c cm CS cs d d0 d1 Do DP EI EMC ET EX F f* G g gs h i ID j J K k l m M MP q Q re RG rg ri s
    S SC sc SCN scn sh T* Tc Td TD Tf Tj TJ TL Tm Tr Ts Tw Tz v w W W* y
    """.split(whereSeparator: \.isWhitespace).map { [UInt8]($0.utf8) })

  static func marked(in bytes: [UInt8]) -> [Kind] {
    var own = Array(repeating: Kind.somebodys, count: bytes.count)
    var place = 0
    var name = ArraySlice<UInt8>()
    // How many brackets are open since */Indexed* in *[/Indexed /DeviceRGB 15 <000000ffffff…>]*. The string before the last
    // of them is closed is the list of colours.
    var listOfColours: Int?
    func end(from start: Int, where isEnd: (UInt8) -> Bool) -> Int {
      bytes[start...].firstIndex(where: isEnd) ?? bytes.count
    }
    while place < bytes.count {
      let start = place
      var isOwn = false
      switch bytes[start] {
      case UInt8(ascii: "%"): place = end(from: start) { $0 == 10 || $0 == 13 }
      case UInt8(ascii: "("):
        place = endOfString(in: bytes, from: start)
        isOwn = listOfColours != nil || isDate(bytes[start..<place], of: name)
      case UInt8(ascii: "/"):
        place = end(from: start + 1, where: isEndOfWord)
        name = bytes[start + 1..<place]
        if name.elementsEqual("Indexed".utf8) { listOfColours = 0 }
      case UInt8(ascii: "<") where start + 1 < bytes.count && bytes[start + 1] != UInt8(ascii: "<"):
        // Its digits stand for something else, and that is looked for by itself.
        place = min(end(from: start) { $0 == UInt8(ascii: ">") } + 1, bytes.count)
        isOwn = bytes[start + 1..<max(place - 1, start + 1)].allSatisfy { isSpace($0) || isHexDigit($0) }
      case UInt8(ascii: "<"): (place, isOwn) = (min(start + 2, bytes.count), true)
      case let byte where isEndOfWord(byte):
        (place, isOwn) = (start + 1, true)
        if byte == UInt8(ascii: "[") { listOfColours = listOfColours.map { $0 + 1 } }
        if byte == UInt8(ascii: "]") { listOfColours = listOfColours.flatMap { $0 > 0 ? $0 - 1 : nil } }
      default:
        place = end(from: start, where: isEndOfWord)
        isOwn = isNumber(bytes[start..<place]) || place - start < 10 && words.contains(Array(bytes[start..<place]))
      }
      let isString = bytes[start] == UInt8(ascii: "(") || place - start > 2 && bytes[start] == UInt8(ascii: "<")
      if isOwn { for index in start..<place { own[index] = listOfColours != nil && isString ? .colour : .written } }
      if isString { listOfColours = nil }
    }
    return own
  }

  private static func endOfString(in bytes: [UInt8], from start: Int) -> Int {
    var (place, open) = (start, 0)
    while place < bytes.count {
      switch bytes[place] {
      case UInt8(ascii: "\\"): place += 1
      case UInt8(ascii: "("): open += 1
      case UInt8(ascii: ")"):
        open -= 1
        if open == 0 { return place + 1 }
      default: break
      }
      place += 1
    }
    return bytes.count
  }

  /// When the copy was made, as macOS writes it: *(D:20261224093812Z00'00')*.
  private static func isDate(_ string: ArraySlice<UInt8>, of name: ArraySlice<UInt8>) -> Bool {
    guard name.elementsEqual("CreationDate".utf8) || name.elementsEqual("ModDate".utf8),
      string.starts(with: "(D:".utf8), string.last == UInt8(ascii: ")")
    else { return false }
    let date = string.dropFirst(3).dropLast()
    return date.prefix(14).count(where: isDigit) == 14 && date.count < 23
      && date.dropFirst(14).allSatisfy { isDigit($0) || "Z+-'".utf8.contains($0) }
  }

  private static func isNumber(_ word: ArraySlice<UInt8>) -> Bool {
    let digits = word.first.map { "+-".utf8.contains($0) } == true ? word.dropFirst() : word
    return digits.contains(where: isDigit) && digits.allSatisfy { isDigit($0) || $0 == UInt8(ascii: ".") }
      && digits.count { $0 == UInt8(ascii: ".") } < 2
  }

  private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }
  private static func isHexDigit(_ byte: UInt8) -> Bool {
    isDigit(byte) || (65...70).contains(byte) || (97...102).contains(byte)
  }
  private static func isSpace(_ byte: UInt8) -> Bool { [0, 9, 10, 12, 13, 32].contains(byte) }
  private static func isEndOfWord(_ byte: UInt8) -> Bool { isSpace(byte) || "()<>[]{}/%".utf8.contains(byte) }
}

extension Data {
  /// What a colour profile is called, if this is one. Whoever calibrates a screen can give it a name. The rest is numbers
  /// and says who made it: *Hewlett-Packard* stands in the one that macOS puts into every copy with colours.
  var namesOfProfile: Data? {
    func number(at place: Int) -> Int? {
      guard place + 4 <= count else { return nil }
      return self[startIndex + place..<startIndex + place + 4].reduce(0) { $0 << 8 | Int($1) }
    }
    func text(at place: Int) -> Data? {
      place + 4 <= count ? self[startIndex + place..<startIndex + place + 4] : nil
    }
    // Its head has a fixed form, and behind it is a list of its parts.
    guard text(at: 36) == Data("acsp".utf8), let parts = number(at: 128), parts < 200 else { return nil }
    var names = Data()
    for part in 0..<parts {
      let entry = 132 + part * 12
      guard let kind = text(at: entry), let from = number(at: entry + 4), let length = number(at: entry + 8),
        from + length <= count
      else { return nil }
      guard [Data("desc".utf8), Data("dscm".utf8)].contains(kind) else { continue }
      names += self[startIndex + from..<startIndex + from + length] + [0]
    }
    return names
  }

  /// Foundation's own search takes seconds for a page of pixels, and this a few milliseconds.
  func offset(of wanted: Data, from first: Int) -> Int? {
    withUnsafeBytes { all in
      wanted.withUnsafeBytes { wanted in
        guard let start = all.baseAddress, let sought = wanted.baseAddress, first < all.count
        else { return nil }
        return memmem(start + first, all.count - first, sought, wanted.count)
          .map { UnsafeRawPointer($0) - start }
      }
    }
  }
}
