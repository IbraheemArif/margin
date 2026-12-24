import Compression
import Foundation

/// The bytes of a finished copy, read without any PDF library.
///
/// A library shows what a file means to show. This looks at everything that is in it, also what
/// nothing refers to any more, because that is where editors leave things behind.
struct CopyFile {
  indirect enum Value {
    case name(String)
    case reference(Int)
    case array([Value])
    case dictionary([String: Value])
    case other

    subscript(key: String) -> Value? {
      if case .dictionary(let entries) = self { entries[key] } else { nil }
    }
    var name: String? { if case .name(let name) = self { name } else { nil } }
    /// Of the object that it refers to.
    var number: Int? { if case .reference(let number) = self { number } else { nil } }

    fileprivate func found(in objects: [Int: Value]) -> Value? {
      if let number { objects[number] } else { self }
    }
  }

  struct Object {
    let number: Int
    let value: Value
    /// What follows the dictionary of a stream.
    let body: Data?

    var isPicture: Bool { value["Subtype"]?.name == "Image" }
  }

  private(set) var objects: [Object] = []
  private(set) var trailers: [Value] = []
  /// Everything outside the streams.
  private(set) var plain = Data()
  /// Whether anything follows the first end of the file, as after a later save.
  private(set) var hasLaterVersion = false
  /// Newer files can pack objects into streams. Copies have never done that, but a later macOS may.
  private(set) var isPacked = false

  init(_ data: Data) {
    let bytes = [UInt8](data)
    var reader = Reader(bytes)
    var ends = 0
    var plainFrom = 0
    while let found = reader.nextKeyword() {
      switch found.word {
      case "obj":
        guard let number = found.number else { continue }
        let value = reader.value()
        var body: Data?
        if let range = reader.streamBody() {
          plain += data[data.startIndex + plainFrom..<data.startIndex + range.lowerBound]
          plainFrom = range.upperBound
          body = data[data.startIndex + range.lowerBound..<data.startIndex + range.upperBound]
        }
        objects.append(Object(number: number, value: value, body: body))
      case "trailer": trailers.append(reader.value())
      case "%%EOF":
        ends += 1
        if bytes[reader.place...].contains(where: { !Reader.isSpace($0) }) {
          hasLaterVersion = true
        }
      default: break
      }
    }
    plain += data[(data.startIndex + plainFrom)...]
    isPacked = objects.contains { ["ObjStm", "XRef"].contains($0.value["Type"]?.name) }
    let numbers = Set(objects.map(\.number))
    if ends != 1 || numbers.count != objects.count || trailers.count > 1
      || trailers.contains(where: { $0["Prev"] != nil })
    {
      hasLaterVersion = true
    }
  }

  // MARK: What is in it

  /// Every key and what it belongs to, in all objects, whether or not anything refers to them.
  func forEachDictionary(_ work: ([String: Value]) -> Void) {
    forEachValue { if case .dictionary(let entries) = $0 { work(entries) } }
  }

  private func forEachValue(_ work: (Value) -> Void) {
    // The entries of these are named by whoever made them, so their keys mean nothing.
    let free: Set = [
      "Font", "XObject", "ExtGState", "ColorSpace", "Pattern", "Shading", "Properties", "CharProcs",
    ]
    func visit(_ value: Value, areKeysFree: Bool) {
      switch value {
      case .array(let items):
        work(value)
        for item in items { visit(item, areKeysFree: false) }
      case .dictionary(let entries):
        if !areKeysFree { work(value) }
        for (key, entry) in entries {
          visit(entry, areKeysFree: !areKeysFree && free.contains(key))
        }
      default: break
      }
    }
    for object in objects { visit(object.value, areKeysFree: false) }
  }

  /// Objects that can't be reached from the pages or the document's own details.
  var leftovers: [Int] {
    guard !isPacked, let trailer = trailers.first else { return [] }
    let byNumber = byNumber
    var reached: Set<Int> = []
    var waiting = [trailer]
    while let value = waiting.popLast() {
      switch value {
      case .reference(let number):
        if reached.insert(number).inserted, let found = byNumber[number] { waiting.append(found) }
      case .array(let items): waiting += items
      case .dictionary(let entries): waiting += entries.values
      default: break
      }
    }
    return objects.map(\.number).filter { !reached.contains($0) }
  }

  /// Whether the words are anywhere in the bytes, see `says`.
  func contains(_ words: String) -> Bool { !says([SoughtWords(words)]).isEmpty }

  func says(_ sought: [SoughtWords]) -> Set<String> {
    // Nobody can call this one off. If it couldn't say, everything would be there.
    (try? says(sought, threads: 1)) ?? Set(sought.map(\.words))
  }

  /// Which of the words are anywhere in the bytes: as they are, in the usual encodings, as hex
  /// digits, or in any part that can be decompressed. Pictures are left out, since words in them
  /// are pixels, and so is what the file only says of itself, see `CopyPart`.
  ///
  /// - Parameter threads: They share the words, of which there can be thousands. What it says is the same with any number.
  /// - Throws: `CancellationError` once the task it is called in is cancelled.
  func says(_ sought: [SoughtWords], threads: Int) throws -> Set<String> {
    var said: Set<String> = []
    guard !sought.isEmpty else { return said }
    func look(in parts: [CopyPart], of object: Int?) {
      let open = sought.filter { !said.contains($0.words) }
      let isThere = open.isSaid(threads: threads) { one in
        let least = (object.flatMap { one.known[$0] } ?? 0) + 1
        return parts.reduce(0) { $0 + $1.count(of: one, most: least - $0) } >= least
      }
      for (one, isThere) in zip(open, isThere) where isThere { said.insert(one.words) }
    }
    look(in: [CopyPart(plain, isWritten: true)], of: nil)
    let (written, silent) = (instructions, streamsWithoutWords)
    for object in objects where !object.isPicture && !silent.contains(object.number) {
      try Task.checkCancellation()
      guard let body = object.body else { continue }
      // Only one at a time, because together they can be larger than the memory.
      autoreleasepool {
        let parts = [body, Self.inflated(body)].map {
          CopyPart($0.namesOfProfile ?? $0, isWritten: written.contains(object.number))
        }
        look(in: parts, of: object.number)
      }
    }
    return said
  }

  /// The streams that are written like the file itself: what draws on a page, and what says which letters a font has.
  private var instructions: Set<Int> {
    let byNumber = byNumber
    var numbers = Set(contentsOfPages.joined())
    for object in objects where object.value["Subtype"]?.name == "Form" || object.value["PatternType"] != nil {
      numbers.insert(object.number)
    }
    forEachDictionary { entries in
      var parts = ["ToUnicode", "Encoding"].compactMap { entries[$0] }
      if case .dictionary(let letters) = entries["CharProcs"]?.found(in: byNumber) { parts += letters.values }
      numbers.formUnion(parts.compactMap(\.number))
    }
    return numbers
  }

  /// The shapes of letters, lists of colours and the steps between two of them. They are numbers like the pixels of a
  /// picture, and some of them look like digits.
  private var streamsWithoutWords: Set<Int> {
    var numbers = Set(
      objects.filter { $0.value["FunctionType"] != nil || $0.value["ShadingType"] != nil }.map(\.number))
    forEachValue { value in
      if case .array(let items) = value, items.first?.name == "Indexed", let number = items.last?.number {
        numbers.insert(number)
      }
      numbers.formUnion(["FontFile", "FontFile2", "FontFile3"].compactMap { value[$0]?.number })
    }
    return numbers
  }

  private var byNumber: [Int: Value] { Dictionary(objects.map { ($0.number, $0.value) }, uniquingKeysWith: { $1 }) }

  /// The objects with the drawing instructions of each page, in the order of the pages, found the
  /// way a reader finds them.
  var contentsOfPages: [[Int]] {
    let byNumber = byNumber
    return pages.map { page in
      let contents = page["Contents"]
      let parts: [Value] =
        if case .array(let parts) = contents?.found(in: byNumber) { parts } else { [contents].compactMap { $0 } }
      return parts.compactMap(\.number)
    }
  }

  /// Pictures that no page has. Two pages that look the same share one, so counting them says nothing.
  var picturesOfNoPage: [Int] {
    let byNumber = byNumber
    let onPages = pages.flatMap { page -> [Int] in
      let list = page["Resources"]?.found(in: byNumber)?["XObject"]?.found(in: byNumber)
      guard case .dictionary(let drawn) = list else { return [] }
      return drawn.values.compactMap(\.number)
    }
    return Set(objects.filter(\.isPicture).map(\.number)).subtracting(onPages).sorted()
  }

  /// In their order.
  private var pages: [Value] {
    let byNumber = byNumber
    var (pages, seen): ([Value], Set<Int>) = ([], [])
    func visit(_ value: Value?) {
      if let number = value?.number, !seen.insert(number).inserted { return }
      guard let node = value?.found(in: byNumber) else { return }
      if case .array(let kids) = node["Kids"]?.found(in: byNumber) { return kids.forEach(visit) }
      pages.append(node)
    }
    visit(trailers.first?["Root"]?.found(in: byNumber)?["Pages"])
    return pages
  }

  /// What `body` holds if it is compressed the usual way, or nothing.
  private static func inflated(_ body: Data) -> Data {
    // The two bytes in front are zlib's header, which the decoder doesn't expect.
    var rest = body.dropFirst(2)
    guard
      let filter = try? InputFilter(
        .decompress, using: .zlib,
        readingFrom: { count -> Data? in
          defer { rest = rest.dropFirst(count) }
          return rest.isEmpty ? nil : Data(rest.prefix(count))
        })
    else { return Data() }
    var result = Data()
    // Enough for any font, and too little for a small stream that claims to be endless.
    while result.count < 200_000_000, let part = try? filter.readData(ofLength: 65_536),
      !part.isEmpty
    {
      result += part
    }
    return result
  }
}

extension Data {
  func count(of wanted: Data) -> Int {
    var (count, from) = (0, 0)
    while let place = offset(of: wanted, from: from) {
      count += 1
      from = place + 1
    }
    return count
  }

  /// The same bytes with every `name` exchanged for another of the same length, or nil if there are
  /// none.
  func renaming(_ name: String, to other: String) -> Data? {
    let (old, new) = (Data(name.utf8), Data(other.utf8))
    guard old.count == new.count, var place = offset(of: old, from: 0) else { return nil }
    var bytes = Data(self)
    while true {
      bytes.replaceSubrange(place..<place + new.count, with: new)
      guard let next = offset(of: old, from: place + old.count) else { return bytes }
      place = next
    }
  }
}

/// Reads PDF syntax one value at a time.
private struct Reader {
  private let bytes: [UInt8]
  private(set) var place = 0

  init(_ bytes: [UInt8]) { self.bytes = bytes }

  static func isSpace(_ byte: UInt8) -> Bool { [0, 9, 10, 12, 13, 32].contains(byte) }
  private static func isDelimiter(_ byte: UInt8) -> Bool {
    // ( ) < > [ ] { } / %
    [40, 41, 60, 62, 91, 93, 123, 125, 47, 37].contains(byte)
  }
  private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }

  private var now: UInt8? { place < bytes.count ? bytes[place] : nil }

  private mutating func skipSpace() {
    while let byte = now, Self.isSpace(byte) { place += 1 }
  }

  private mutating func word() -> String {
    let start = place
    while let byte = now, !Self.isSpace(byte), !Self.isDelimiter(byte) { place += 1 }
    // Something unexpected still has to be passed.
    if place == start { place += 1 }
    return String(decoding: bytes[start..<min(place, bytes.count)], as: UTF8.self)
  }

  /// The next `obj` with its number, `trailer` or `%%EOF`.
  mutating func nextKeyword() -> (word: String, number: Int?)? {
    var before: [String] = []
    while true {
      skipSpace()
      guard let byte = now else { return nil }
      if byte == 37 {
        let start = place
        while let byte = now, byte != 10, byte != 13 { place += 1 }
        if bytes[start..<place].starts(with: "%%EOF".utf8) {
          // Anything written directly behind it counts as following it.
          place = start + 5
          return ("%%EOF", nil)
        }
        continue
      }
      let word = word()
      if word == "obj" { return (word, before.suffix(2).first.flatMap(Int.init)) }
      if word == "trailer" { return (word, nil) }
      before = before.suffix(1) + [word]
    }
  }

  mutating func value(depth: Int = 0) -> CopyFile.Value {
    skipSpace()
    guard let byte = now, depth < 64 else { return .other }
    switch byte {
    case 47: return .name(name())
    case 40:
      skipString()
      return .other
    case 60:
      if place + 1 < bytes.count, bytes[place + 1] == 60 { return dictionary(depth: depth) }
      while let byte = now, byte != 62 { place += 1 }
      place += 1
      return .other
    case 91:
      place += 1
      var items: [CopyFile.Value] = []
      while true {
        skipSpace()
        guard let byte = now else { break }
        if byte == 93 {
          place += 1
          break
        }
        items.append(value(depth: depth + 1))
      }
      return .array(items)
    default:
      if Self.isDigit(byte), let number = reference() { return .reference(number) }
      _ = word()
      return .other
    }
  }

  private mutating func dictionary(depth: Int) -> CopyFile.Value {
    place += 2
    var entries: [String: CopyFile.Value] = [:]
    while true {
      skipSpace()
      guard let byte = now else { break }
      if byte == 62 {
        place += 2
        break
      }
      guard byte == 47 else {
        _ = word()
        continue
      }
      let key = name()
      entries[key] = value(depth: depth + 1)
    }
    return .dictionary(entries)
  }

  /// `#4A` in a name stands for the letter J. Hiding a name that way is an old trick.
  private mutating func name() -> String {
    place += 1
    var letters: [UInt8] = []
    while let byte = now, !Self.isSpace(byte), !Self.isDelimiter(byte) {
      if byte == 35, place + 2 < bytes.count,
        let code = UInt8(String(decoding: bytes[place + 1...place + 2], as: UTF8.self), radix: 16)
      {
        letters.append(code)
        place += 3
      } else {
        letters.append(byte)
        place += 1
      }
    }
    return String(decoding: letters, as: UTF8.self)
  }

  private mutating func skipString() {
    var open = 0
    while let byte = now {
      place += 1
      switch byte {
      case 92: place += 1
      case 40: open += 1
      case 41:
        open -= 1
        if open == 0 { return }
      default: break
      }
    }
  }

  /// `12 0 R`, or nil and nothing read if it is just a number.
  private mutating func reference() -> Int? {
    let start = place
    let number = Int(word())
    skipSpace()
    if let byte = now, Self.isDigit(byte) {
      _ = word()
      skipSpace()
      if now == 82, word() == "R" { return number }
    }
    place = start
    return nil
  }

  /// Where the bytes of a stream are, if one follows here. Goes past it.
  mutating func streamBody() -> Range<Int>? {
    let before = place
    skipSpace()
    guard bytes[min(place, bytes.count)...].starts(with: "stream".utf8) else {
      place = before
      return nil
    }
    place += 6
    if now == 13 { place += 1 }
    if now == 10 { place += 1 }
    let start = place
    let ending = Array("endstream".utf8)
    let end = bytes.withUnsafeBytes { all -> Int in
      guard let base = all.baseAddress, start < all.count,
        let found = memmem(base + start, all.count - start, ending, ending.count)
      else { return all.count }
      return UnsafeRawPointer(found) - base
    }
    place = min(end + ending.count, bytes.count)
    return start..<end
  }
}
