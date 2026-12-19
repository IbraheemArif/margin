import CoreGraphics
import Foundation

// What patterns, shadings, pictures and letters cost the system to draw. Small files can ask for a lot this way.
extension DrawingReader {
  /// What an area is coloured with.
  struct Colour {
    var pattern: Pattern?
    /// Nanoseconds to work out one colour. Only colours that are calculated cost anything.
    var each: Double = 0
  }

  struct Pattern {
    /// A shading has no tiles.
    var shading: CGPDFDictionaryRef?
    var box = CGRect.null
    /// The area one tile moves on by, and whether tiles lie on top of each other.
    var step: CGFloat = 0
    var overlaps = false
    var each: Double = 0
  }

  struct Font {
    var entries: CGPDFDictionaryRef
    var bytesPerLetter = 1
    /// The most characters that one of its letters stands for.
    var longest = 1
    /// Fonts whose letters are drawings have a size of their own.
    var scale: CGFloat = 1
    var hasDrawnLetters = false
    var letters: [UInt8: CGPDFStreamRef] = [:]
  }

  struct Function {
    var each: Double
    /// How many functions it is put together from, counting one that is used twice as two.
    var count: Int
  }

  struct Known {
    var pictures = Set<CGPDFDictionaryRef>()
    var patterns: [CGPDFDictionaryRef: Pattern] = [:]
    var fonts: [CGPDFDictionaryRef: Font] = [:]
    var letters: [Letter: Double] = [:]
    var functions: [CGPDFDictionaryRef: Function] = [:]

    struct Letter: Hashable {
      var stream: CGPDFStreamRef
      var size: Int
    }
  }

  // MARK: - Before anything is read

  /// Some things take their time as soon as the page is touched, so they are checked from the outside.
  func isReasonable(page: CGPDFDictionaryRef) -> Bool {
    // PDFKit sorts all notes and fields of a page before it hands out the first one.
    if let notes = PDFValue.array("Annots", in: page), CGPDFArrayGetCount(notes) > Limits.fields { return false }
    guard let contents = PDFValue.object("Contents", in: page) else { return true }
    let streams =
      PDFValue.array(contents).map { PDFValue.objects(of: $0, atMost: Limits.contentStreams + 1) } ?? [contents]
    guard streams.count <= Limits.contentStreams else { return false }
    var length = 0
    for entries in streams.compactMap({ PDFValue.entries($0) }) {
      length += max(0, PDFValue.whole("Length", in: entries) ?? 0)
      if isPacked(entries) || length > Limits.contentBytes { return false }
    }
    return true
  }

  /// Packed more than once, a few bytes can unfold into more than any disk holds. Nobody does that for a reason.
  func isPacked(_ entries: CGPDFDictionaryRef) -> Bool {
    guard let filters = PDFValue.array("Filter", in: entries) ?? PDFValue.array("F", in: entries) else { return false }
    guard CGPDFArrayGetCount(filters) <= 8 else { return true }
    let packers: Set = ["FlateDecode", "Fl", "LZWDecode", "LZW", "RunLengthDecode", "RL"]
    return PDFValue.objects(of: filters, atMost: 8).count { PDFValue.name($0).map(packers.contains) == true } > 1
  }

  /// What a small stream holds, or nothing if it isn't small.
  func unpacked(_ stream: CGPDFStreamRef) -> Data? {
    guard let entries = CGPDFStreamGetDictionary(stream), !isPacked(entries),
      (PDFValue.whole("Length", in: entries) ?? 0) <= Limits.smallStream
    else { return nil }
    var format = CGPDFDataFormat.raw
    return CGPDFStreamCopyData(stream, &format).map { $0 as Data }
  }

  // MARK: - Functions and colours

  func function(_ object: CGPDFObjectRef, depth: Int = 0) -> Function {
    func refused() -> Function {
      refuse()
      return Function(each: 0, count: 1)
    }
    if let several = PDFValue.array(object) {
      return PDFValue.objects(of: several, atMost: 64).reduce(Function(each: 0, count: 1)) { sum, object in
        let part = function(object, depth: depth + 1)
        return Function(each: sum.each + part.each, count: sum.count + part.count)
      }
    }
    guard depth < 16 else { return refused() }
    guard let entries = PDFValue.entries(object), !stopped else { return Function(each: 0, count: 1) }
    if let found = known.functions[entries] { return found }
    var found = Function(each: 50, count: 1)
    switch PDFValue.whole("FunctionType", in: entries) {
    case 3:
      for part in PDFValue.array("Functions", in: entries).map({ PDFValue.objects(of: $0, atMost: 1_024) }) ?? [] {
        let part = function(part, depth: depth + 1)
        found.each = max(found.each, part.each)
        found.count += part.count
      }
    case 4:
      guard let program = PDFValue.stream(object).flatMap({ unpacked($0) }) else { return refused() }
      found.each = Double(program.count) * 1.5
    default: break
    }
    if found.count > Limits.functions { refuse() }
    known.functions[entries] = found
    return found
  }

  /// Nanoseconds to work out one colour of a colour space.
  func tint(_ space: CGPDFObjectRef, depth: Int = 0) -> Double {
    guard let parts = PDFValue.array(space).map({ PDFValue.objects(of: $0, atMost: 5) }), parts.count >= 4, depth < 4,
      let kind = PDFValue.name(parts[0]), kind == "Separation" || kind == "DeviceN"
    else { return 0 }
    return function(parts[3]).each + tint(parts[2], depth: depth + 1)
  }

  func colour(inSpaceFrom scanner: CGPDFScannerRef) -> Colour {
    Colour(each: PDFValue.resource("ColorSpace", from: scanner).map { tint($0) } ?? 0)
  }

  // MARK: - Patterns and shadings

  func pattern(from scanner: CGPDFScannerRef, for colour: Colour) -> Pattern? {
    effort.add(colour.each)
    guard let object = PDFValue.resource("Pattern", from: scanner), let entries = PDFValue.entries(object) else {
      return nil
    }
    if let found = known.patterns[entries] { return found }
    var found = Pattern()
    if let shading = PDFValue.object("Shading", in: entries).flatMap({ PDFValue.entries($0) }) {
      found.shading = shading
    } else if let stream = PDFValue.stream(object), let n = PDFValue.numbers("BBox", 4, in: entries) {
      let own = PDFValue.numbers("Matrix", 6, in: entries)
        .map { CGAffineTransform(a: $0[0], b: $0[1], c: $0[2], d: $0[3], tx: $0[4], ty: $0[5]) }
      let matrix = (own ?? .identity).concatenating(space.fromPage)
      let box = CGRect(x: min(n[0], n[2]), y: min(n[1], n[3]), width: abs(n[2] - n[0]), height: abs(n[3] - n[1]))
      let across = abs(PDFValue.number("XStep", in: entries) ?? box.width)
      let down = abs(PDFValue.number("YStep", in: entries) ?? box.height)
      found.box = box.applying(matrix)
      found.step = across * down * abs(matrix.a * matrix.d - matrix.b * matrix.c)
      found.overlaps = box.width > across * 1.2 || box.height > down * 1.2
      found.each = cost(
        of: stream, in: CGPDFScannerGetContentStream(scanner), matrix: matrix,
        clip: found.box.intersection(space.bounds))
    }
    known.patterns[entries] = found
    return found
  }

  /// What a pattern adds to the colouring of an area.
  func addPattern(_ colour: Colour, over area: CGRect) {
    guard let pattern = colour.pattern, !area.isNull, area.width > 0, area.height > 0 else { return }
    if let shading = pattern.shading { return addShading(shading, over: area) }
    guard pattern.step > 0 else { return }
    let tiles = Double(area.width * area.height / pattern.step)
    if pattern.overlaps {
      // Each tile is drawn anew.
      effort.add((pattern.each + 10) * max(1, tiles))
    } else {
      effort.addLayer(area)
      effort.add(pattern.each + tiles * 10)
    }
  }

  func drawShading(_ scanner: CGPDFScannerRef) {
    guard let shading = PDFValue.dictionary(resource: "Shading", from: scanner) else { return }
    addShading(shading, over: state.clip)
  }

  private func addShading(_ shading: CGPDFDictionaryRef, over area: CGRect) {
    let each = PDFValue.object("Function", in: shading).map { function($0).each } ?? 0
    let kind = PDFValue.whole("ShadingType", in: shading) ?? 0
    guard kind >= 4 else {
      // Only the first kind asks its function again for every pixel.
      effort.addShading(area, each: kind == 1 ? each : 0)
      effort.add(each * 1_024)
      return
    }
    let point = 2 * (PDFValue.number("BitsPerCoordinate", in: shading) ?? 8)
    let colour = PDFValue.number("BitsPerComponent", in: shading) ?? 1
    let points: CGFloat = [4: 1, 5: 0.5, 6: 8, 7: 12][kind] ?? 1
    let length = PDFValue.whole("Length", in: shading) ?? 0
    guard length <= Limits.smallStream, !isPacked(shading) else { return refuse() }
    // Unpacking it only to count would be the same work again, so the most it can hold has to do.
    let isPackedOnce = PDFValue.object("Filter", in: shading) != nil
    let bytes = CGFloat(length) * (isPackedOnce ? 4 : 1)
    let pieces = Double(bytes * 8 / max(1, points * point + colour))
    effort.add(pieces * (2_000 + effort.pixels(area) * 1.5 / max(1, pieces.squareRoot())))
  }

  // MARK: - Pictures

  /// Unpacking the pixels of a picture, which happens once however often it is shown.
  func addUnpacking(of stream: CGPDFStreamRef, _ entries: CGPDFDictionaryRef) {
    guard known.pictures.insert(entries).inserted else { return }
    if isPacked(entries) { return refuse() }
    let width = max(0, PDFValue.number("Width", in: entries) ?? PDFValue.number("W", in: entries) ?? 0)
    let height = max(0, PDFValue.number("Height", in: entries) ?? PDFValue.number("H", in: entries) ?? 0)
    let filter = PDFValue.name("Filter", in: entries)
    let space = PDFValue.object("ColorSpace", in: entries) ?? PDFValue.object("CS", in: entries)
    let each = (filter == "JPXDecode" ? 15 : 3) + (space.map { tint($0) } ?? 0)
    effort.add(Double(width * height) * each)
    for key in ["SMask", "Mask"] {
      guard let mask = PDFValue.stream(key, in: entries), let entries = CGPDFStreamGetDictionary(mask) else { continue }
      addUnpacking(of: mask, entries)
    }
  }

  // MARK: - Letters

  func font(_ entries: CGPDFDictionaryRef) -> Font {
    if let found = known.fonts[entries] { return found }
    var found = Font(entries: entries)
    if PDFValue.name("Subtype", in: entries) == "Type0" { found.bytesPerLetter = 2 }
    let parts = (PDFValue.array("DescendantFonts", in: entries).map { PDFValue.objects(of: $0, atMost: 1) } ?? [])
      .compactMap { PDFValue.entries($0) }
    found.longest = addTables(of: entries, parts: parts)
    for font in [entries] + parts {
      guard let about = PDFValue.dictionary("FontDescriptor", in: font) else { continue }
      for key in ["FontFile", "FontFile2", "FontFile3"] {
        if let file = PDFValue.stream(key, in: about).flatMap({ CGPDFStreamGetDictionary($0) }), isPacked(file) {
          refuse()
        }
      }
    }
    if let matrix = PDFValue.numbers("FontMatrix", 4, in: entries) {
      // Only fonts whose letters are drawings have one. Its usual value is a thousandth.
      found.scale = (matrix.map(abs).max() ?? 0) * 1000
    }
    if let drawings = PDFValue.dictionary("CharProcs", in: entries) {
      found.hasDrawnLetters = true
      found.letters = letters(of: drawings, entries)
    }
    known.fonts[entries] = found
    return found
  }

  /// Which drawing belongs to which byte.
  private func letters(of drawings: CGPDFDictionaryRef, _ font: CGPDFDictionaryRef) -> [UInt8: CGPDFStreamRef] {
    var found: [UInt8: CGPDFStreamRef] = [:]
    guard let encoding = PDFValue.dictionary("Encoding", in: font),
      let names = PDFValue.array("Differences", in: encoding)
    else { return found }
    var code = 0
    for object in PDFValue.objects(of: names, atMost: 1_024) {
      var number: CGPDFInteger = 0
      if CGPDFObjectGetValue(object, .integer, &number) {
        code = max(0, min(256, number))
      } else if let name = PDFValue.name(object) {
        if code < 256, let drawing = PDFValue.stream(name, in: drawings) { found[UInt8(code)] = drawing }
        code = min(256, code + 1)
      }
    }
    return found
  }

  func addDrawings(of strings: [CGPDFStringRef], in font: Font, at place: CGAffineTransform) {
    var counts: [UInt8: Int] = [:]
    for string in strings {
      guard let bytes = CGPDFStringGetBytePtr(string) else { continue }
      for index in 0..<min(CGPDFStringGetLength(string), Limits.shownCharacters) {
        counts[bytes[index], default: 0] += 1
      }
    }
    let matrix =
      PDFValue.numbers("FontMatrix", 6, in: font.entries)
      .map { CGAffineTransform(a: $0[0], b: $0[1], c: $0[2], d: $0[3], tx: $0[4], ty: $0[5]) } ?? .identity
    let whole = matrix.concatenating(CGAffineTransform(scaleX: state.fontSize, y: state.fontSize)).concatenating(place)
    let size = Int(max(-40, min(40, log2(max(abs(whole.a), abs(whole.b), 1e-9) * 1_000) * 2)))
    for (byte, times) in counts.sorted(by: { $0.key < $1.key }) where !stopped {
      guard let stream = font.letters[byte] else { continue }
      let letter = Known.Letter(stream: stream, size: size)
      if let each = known.letters[letter] {
        effort.add(each * Double(times))
      } else if let parent = contentStream {
        let each = cost(
          of: stream, in: parent, matrix: whole, clip: space.bounds,
          resources: PDFValue.dictionary("Resources", in: font.entries))
        known.letters[letter] = each
        effort.add(each * Double(times - 1))
      }
    }
  }
}
