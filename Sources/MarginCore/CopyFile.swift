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
    // The entries of these are named by whoever made them, so their keys mean nothing.
    let free: Set = [
      "Font", "XObject", "ExtGState", "ColorSpace", "Pattern", "Shading", "Properties", "CharProcs",
    ]
    func visit(_ value: Value, areKeysFree: Bool) {
      switch value {
      case .array(let items): for item in items { visit(item, areKeysFree: false) }
      case .dictionary(let entries):
        if !areKeysFree { work(entries) }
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
    let byNumber = Dictionary(objects.map { ($0.number, $0.value) }, uniquingKeysWith: { $1 })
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

  /// Which of these words are anywhere in the bytes: as they are, in the usual encodings, as hex
  /// digits, or in any part that can be decompressed. Pictures are left out, since words in them
  /// are pixels. Each part is decompressed once for all of them.
  ///
  /// - Parameter sought: With each text, how often each of these objects may say it, because it is among the words of a
  ///   page that someone left where they are.
  /// - Returns: The places of what was found in `sought`.
  func contained(_ sought: [(words: String, known: [Int: Int])], threads: Int) throws -> Set<Int> {
    guard !sought.isEmpty else { return [] }
    let forms = sought.map { Self.forms(of: $0.words) }
    let known = sought.map(\.known)
    var found = Set(forms.indices.filter { forms[$0].contains(where: plain.holds) })
    let bodies = objects.compactMap { object in
      object.isPicture ? nil : object.body.map { (number: object.number, body: $0) }
    }
    guard !bodies.isEmpty else { return found }
    try SeveralPages.each(of: bodies.count, threads: threads) { _, index, isWanted -> [Int] in
      let (number, body) = bodies[index]
      let parts = [body, Self.inflated(body)]
      return try forms.indices.filter { text in
        guard isWanted() else { throw CancellationError() }
        guard let most = known[text][number] else {
          return forms[text].contains { form in parts.contains { $0.holds(form) } }
        }
        return parts.reduce(0) { count, part in forms[text].reduce(count) { $0 + part.count(of: $1) } } > most
      }
    } take: {
      found.formUnion($1)
    }
    return found
  }

  private static func forms(of words: String) -> [Data] {
    let hex = words.utf8.map { String($0, radix: 16) }.joined()
    return [
      Data(words.utf8), words.data(using: .utf16BigEndian), words.data(using: .utf16LittleEndian),
      Data(hex.utf8), Data(hex.uppercased().utf8),
    ].compactMap { $0 }.filter { !$0.isEmpty }
  }

  /// The objects with the drawing instructions of each page, in the order of the pages, found the
  /// way a reader finds them.
  var contentsOfPages: [[Int]] {
    let byNumber = Dictionary(objects.map { ($0.number, $0.value) }, uniquingKeysWith: { $1 })
    func at(_ value: Value?) -> Value? {
      if case .reference(let number) = value { byNumber[number] } else { value }
    }
    var (pages, seen): ([[Int]], Set<Int>) = ([], [])
    func visit(_ value: Value?) {
      if case .reference(let number) = value, !seen.insert(number).inserted { return }
      guard let node = at(value) else { return }
      if case .array(let kids) = at(node["Kids"]) { return kids.forEach(visit) }
      let contents = node["Contents"]
      let parts: [Value] =
        if case .array(let parts) = at(contents) { parts } else { [contents].compactMap { $0 } }
      pages.append(parts.compactMap { if case .reference(let number) = $0 { number } else { nil } })
    }
    visit(at(trailers.first?["Root"])?["Pages"])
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
  fileprivate func holds(_ wanted: Data) -> Bool { offset(of: wanted, from: 0) != nil }

  func count(of wanted: Data) -> Int {
    var (count, from) = (0, 0)
    while let place = offset(of: wanted, from: from) {
      count += 1
      from = place + 1
    }
    return count
  }

  /// Foundation's own search takes seconds for a page of pixels, and this a few milliseconds.
  private func offset(of wanted: Data, from first: Int) -> Int? {
    withUnsafeBytes { all in
      wanted.withUnsafeBytes { wanted in
        guard let start = all.baseAddress, let sought = wanted.baseAddress, first < all.count
        else { return nil }
        return memmem(start + first, all.count - first, sought, wanted.count)
          .map { UnsafeRawPointer($0) - start }
      }
    }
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
