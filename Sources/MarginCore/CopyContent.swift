import CoreGraphics
import Foundation

/// The object a scanner was started with. Core Graphics only hands back a pointer to it.
private func content(_ info: UnsafeMutableRawPointer?) -> CopyContent? {
  info.map { Unmanaged<CopyContent>.fromOpaque($0).takeUnretainedValue() }
}

/// The number that is next, which is the last of those before the instruction.
func pdfNumber(_ scanner: CGPDFScannerRef) -> CGFloat? {
  var value: CGPDFReal = 0
  return CGPDFScannerPopNumber(scanner, &value) ? value : nil
}

func pdfTransform(_ scanner: CGPDFScannerRef) -> CGAffineTransform? {
  // The last one comes first.
  guard let ty = pdfNumber(scanner), let tx = pdfNumber(scanner), let d = pdfNumber(scanner),
    let c = pdfNumber(scanner), let b = pdfNumber(scanner), let a = pdfNumber(scanner)
  else { return nil }
  return CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty)
}

/// How wide the letters of a font are, for a size of 1.
private struct Font {
  private var widths: [Int: CGFloat] = [:]
  private var usual: CGFloat = 0
  private var isWide = false

  init(_ dictionary: CGPDFDictionaryRef) {
    var (list, parts): (CGPDFArrayRef?, CGPDFArrayRef?)
    var part: CGPDFDictionaryRef?
    if CGPDFDictionaryGetArray(dictionary, "DescendantFonts", &parts), let parts,
      CGPDFArrayGetDictionary(parts, 0, &part), let part
    {
      // Two bytes a letter, for writing with many of them.
      isWide = true
      var value: CGPDFReal = 1000
      CGPDFDictionaryGetNumber(part, "DW", &value)
      usual = value / 1000
      if CGPDFDictionaryGetArray(part, "W", &list), let list { readWide(list) }
      return
    }
    var first: CGPDFInteger = 0
    CGPDFDictionaryGetInteger(dictionary, "FirstChar", &first)
    if CGPDFDictionaryGetArray(dictionary, "Widths", &list), let list { read(list, from: first) }
    // Without a list it is one of the fonts every reader knows, and this is about their average.
    usual = widths.isEmpty ? 0.55 : 0
  }

  private mutating func read(_ list: CGPDFArrayRef, from first: Int) {
    for index in 0..<min(CGPDFArrayGetCount(list), 65_536) {
      var value: CGPDFReal = 0
      if CGPDFArrayGetNumber(list, index, &value) { widths[first &+ index] = value / 1000 }
    }
  }

  /// Either a first letter and a list, or a first and a last letter and one width for all.
  private mutating func readWide(_ list: CGPDFArrayRef) {
    var index = 0
    while index + 1 < CGPDFArrayGetCount(list) {
      var (first, last): (CGPDFInteger, CGPDFInteger) = (0, 0)
      var own: CGPDFArrayRef?
      var value: CGPDFReal = 0
      guard CGPDFArrayGetInteger(list, index, &first) else { return }
      if CGPDFArrayGetArray(list, index + 1, &own), let own {
        read(own, from: first)
        index += 2
      } else if CGPDFArrayGetInteger(list, index + 1, &last),
        CGPDFArrayGetNumber(list, index + 2, &value), first >= 0, first <= last, last < 65_536
      {
        for code in first...last { widths[code] = value / 1000 }
        index += 3
      } else {
        return
      }
    }
  }

  func codes(_ bytes: UnsafeBufferPointer<UInt8>) -> [Int] {
    guard isWide else { return bytes.map(Int.init) }
    return stride(from: 0, to: bytes.count - 1, by: 2).map {
      Int(bytes[$0]) << 8 | Int(bytes[$0 + 1])
    }
  }

  func width(of code: Int) -> CGFloat { widths[code] ?? usual }
}

/// What the drawing instructions of one page of a copy do, read from the instructions and not from
/// what comes out of them. What is drawn can look right while something else lies under it.
final class CopyContent {
  struct Picture {
    let place: CGAffineTransform
    /// Set if it is stored as a JPEG.
    let jpeg: Data?
  }

  private(set) var pictures: [Picture] = []
  /// Pictures the page could draw, whether or not it does.
  private(set) var availablePictures = 0
  private(set) var fills = 0
  private(set) var texts: [Text] = []
  /// Anything that has no place on a page that is one picture.
  private(set) var others = 0

  /// A piece of text as it is written in one go. PDFKit also says where letters are, but it counts
  /// the gap up to the next word as part of the last one.
  struct Text {
    /// From where its first letter begins to where the next would, and as high as letters are.
    let area: CGRect
    let isInvisible: Bool
    /// Whether it runs up or down the page, and not at a slant.
    let isOnItsSide: Bool
    /// Its letters as the file writes them.
    let bytes: Data
  }

  private struct State {
    var place = CGAffineTransform.identity
    var isTextInvisible = false
    var font: Font?
    var size: CGFloat = 0
    var (letterGap, wordGap, stretch, leading, rise): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 1, 0, 0)
  }
  /// Where the next letter goes, and where its line began.
  private var (letter, line) = (CGAffineTransform.identity, CGAffineTransform.identity)
  private var fonts: [CGPDFDictionaryRef: Font] = [:]
  private var state = State()
  private var saved: [State] = []
  private var depth = 0
  private var pageResources: CGPDFDictionaryRef?

  init(_ page: CGPDFPage) {
    var objects: CGPDFDictionaryRef?
    if let dictionary = page.dictionary,
      CGPDFDictionaryGetDictionary(dictionary, "Resources", &pageResources), let pageResources,
      CGPDFDictionaryGetDictionary(pageResources, "XObject", &objects), let objects
    {
      availablePictures = CGPDFDictionaryGetCount(objects)
    }
    scan(CGPDFContentStreamCreateWithPage(page))
  }

  private func scan(_ stream: CGPDFContentStreamRef) {
    defer { CGPDFContentStreamRelease(stream) }
    guard let table = CGPDFOperatorTableCreate() else { return }
    defer { CGPDFOperatorTableRelease(table) }
    Self.fill(table)
    let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
    defer { CGPDFScannerRelease(scanner) }
    if !CGPDFScannerScan(scanner) { others += 1 }
  }

  private static func fill(_ table: CGPDFOperatorTableRef) {
    CGPDFOperatorTableSetCallback(table, "q") { _, info in
      guard let it = content(info), it.saved.count < 1_000 else { return }
      it.saved.append(it.state)
    }
    CGPDFOperatorTableSetCallback(table, "Q") { _, info in
      guard let it = content(info), let state = it.saved.popLast() else { return }
      it.state = state
    }
    CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
      guard let it = content(info), let change = pdfTransform(scanner) else { return }
      it.state.place = change.concatenating(it.state.place)
    }
    CGPDFOperatorTableSetCallback(table, "Tr") { scanner, info in
      var mode: CGPDFInteger = 0
      guard let it = content(info), CGPDFScannerPopInteger(scanner, &mode) else { return }
      // 3 draws nothing and 7 only clips.
      it.state.isTextInvisible = mode == 3 || mode == 7
    }
    CGPDFOperatorTableSetCallback(table, "Tf") { scanner, info in
      guard let it = content(info), let size = pdfNumber(scanner) else { return }
      it.state.size = size
      it.state.font = it.font(scanner)
    }
    CGPDFOperatorTableSetCallback(table, "Tc") { content($1)?.state.letterGap = pdfNumber($0) ?? 0 }
    CGPDFOperatorTableSetCallback(table, "Tw") { content($1)?.state.wordGap = pdfNumber($0) ?? 0 }
    CGPDFOperatorTableSetCallback(table, "TL") { content($1)?.state.leading = pdfNumber($0) ?? 0 }
    CGPDFOperatorTableSetCallback(table, "Ts") { content($1)?.state.rise = pdfNumber($0) ?? 0 }
    CGPDFOperatorTableSetCallback(table, "Tz") {
      content($1)?.state.stretch = (pdfNumber($0) ?? 100) / 100
    }
    CGPDFOperatorTableSetCallback(table, "BT") { _, info in
      guard let it = content(info) else { return }
      (it.letter, it.line) = (.identity, .identity)
    }
    CGPDFOperatorTableSetCallback(table, "Tm") { scanner, info in
      guard let it = content(info), let place = pdfTransform(scanner) else { return }
      (it.letter, it.line) = (place, place)
    }
    CGPDFOperatorTableSetCallback(table, "Td") { scanner, info in
      guard let up = pdfNumber(scanner), let across = pdfNumber(scanner) else { return }
      content(info)?.nextLine(across, up)
    }
    CGPDFOperatorTableSetCallback(table, "TD") { scanner, info in
      guard let it = content(info), let up = pdfNumber(scanner), let across = pdfNumber(scanner) else {
        return
      }
      it.state.leading = -up
      it.nextLine(across, up)
    }
    CGPDFOperatorTableSetCallback(table, "T*") { _, info in
      guard let it = content(info) else { return }
      it.nextLine(0, -it.state.leading)
    }
    CGPDFOperatorTableSetCallback(table, "Tj") { scanner, info in content(info)?.show(scanner) }
    CGPDFOperatorTableSetCallback(table, "'") { scanner, info in
      guard let it = content(info) else { return }
      it.nextLine(0, -it.state.leading)
      it.show(scanner)
    }
    CGPDFOperatorTableSetCallback(table, "\"") { scanner, info in
      guard let it = content(info) else { return }
      it.nextLine(0, -it.state.leading)
      it.show(scanner)
    }
    CGPDFOperatorTableSetCallback(table, "TJ") { scanner, info in
      var pieces: CGPDFArrayRef?
      guard let it = content(info), CGPDFScannerPopArray(scanner, &pieces), let pieces else {
        return
      }
      it.show(pieces)
    }
    for paint in ["f", "F", "f*"] {
      CGPDFOperatorTableSetCallback(table, paint) { _, info in content(info)?.fills += 1 }
    }
    for other in ["B", "B*", "b", "b*", "S", "s", "sh", "BI", "EI"] {
      CGPDFOperatorTableSetCallback(table, other) { _, info in content(info)?.others += 1 }
    }
    CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
      var name: UnsafePointer<CChar>?
      guard let it = content(info), CGPDFScannerPopName(scanner, &name), let name else { return }
      it.draw(name, from: scanner)
    }
  }

  // MARK: Text

  private func nextLine(_ across: CGFloat, _ up: CGFloat) {
    line = CGAffineTransform(translationX: across, y: up).concatenating(line)
    letter = line
  }

  private func show(_ scanner: CGPDFScannerRef) {
    var string: CGPDFStringRef?
    guard CGPDFScannerPopString(scanner, &string), let string else { return }
    write(width(of: string), Self.bytes(of: string))
  }

  private func show(_ pieces: CGPDFArrayRef) {
    var width: CGFloat = 0
    var bytes = Data()
    for index in 0..<CGPDFArrayGetCount(pieces) {
      var string: CGPDFStringRef?
      var gap: CGPDFReal = 0
      if CGPDFArrayGetString(pieces, index, &string), let string {
        width += self.width(of: string)
        // In the file there is something between them.
        bytes += Self.bytes(of: string) + [0]
      } else if CGPDFArrayGetNumber(pieces, index, &gap) {
        width -= gap / 1000 * state.size * state.stretch
      }
    }
    write(width, bytes)
  }

  private static func bytes(of string: CGPDFStringRef) -> Data {
    CGPDFStringGetBytePtr(string).map { Data(bytes: $0, count: CGPDFStringGetLength(string)) }
      ?? Data()
  }

  private func width(of string: CGPDFStringRef) -> CGFloat {
    guard let font = state.font, let bytes = CGPDFStringGetBytePtr(string) else { return 0 }
    let codes = font.codes(UnsafeBufferPointer(start: bytes, count: CGPDFStringGetLength(string)))
    return codes.reduce(0) { width, code in
      let gap = state.letterGap + (code == 32 ? state.wordGap : 0)
      return width + (font.width(of: code) * state.size + gap) * state.stretch
    }
  }

  private func write(_ width: CGFloat, _ bytes: Data) {
    let height = state.size
    // Letters reach from a fifth below their line to four fifths above it, near enough.
    let way = letter.concatenating(state.place)
    let area = CGRect(x: 0, y: state.rise - height * 0.2, width: width, height: height)
      .applying(letter).applying(state.place)
    let isOnItsSide = abs(way.a) < abs(way.b) * 0.1
    texts.append(Text(area: area, isInvisible: state.isTextInvisible, isOnItsSide: isOnItsSide, bytes: bytes))
    letter = CGAffineTransform(translationX: width, y: 0).concatenating(letter)
  }

  private func font(_ scanner: CGPDFScannerRef) -> Font? {
    var name: UnsafePointer<CChar>?
    var dictionary: CGPDFDictionaryRef?
    guard CGPDFScannerPopName(scanner, &name), let name,
      let object = CGPDFContentStreamGetResource(
        CGPDFScannerGetContentStream(scanner), "Font", name),
      CGPDFObjectGetValue(object, .dictionary, &dictionary), let dictionary
    else { return nil }
    if let known = fonts[dictionary] { return known }
    let font = Font(dictionary)
    fonts[dictionary] = font
    return font
  }

  // MARK: Pictures and forms

  private func draw(_ name: UnsafePointer<CChar>, from scanner: CGPDFScannerRef) {
    let content = CGPDFScannerGetContentStream(scanner)
    var stream: CGPDFStreamRef?
    var kind: UnsafePointer<CChar>?
    guard let object = CGPDFContentStreamGetResource(content, "XObject", name),
      CGPDFObjectGetValue(object, .stream, &stream), let stream,
      let facts = CGPDFStreamGetDictionary(stream),
      CGPDFDictionaryGetName(facts, "Subtype", &kind), let kind
    else {
      others += 1
      return
    }
    if String(cString: kind) == "Image" {
      var filter: UnsafePointer<CChar>?
      let isJPEG =
        CGPDFDictionaryGetName(facts, "Filter", &filter)
        && filter.map { String(cString: $0) } == "DCTDecode"
      var format = CGPDFDataFormat.raw
      let data = isJPEG ? CGPDFStreamCopyData(stream, &format) as Data? : nil
      pictures.append(Picture(place: state.place, jpeg: format == .raw ? nil : data))
      return
    }
    others += 1
    // A form is drawn like a page of its own, and can draw further ones.
    guard depth < 12 else { return }
    depth += 1
    let (before, stack) = (state, saved)
    // Without resources of its own, it uses those of the page.
    var resources = pageResources
    CGPDFDictionaryGetDictionary(facts, "Resources", &resources)
    if let resources {
      scan(CGPDFContentStreamCreateWithStream(stream, resources, content))
    }
    (state, saved) = (before, stack)
    depth -= 1
  }
}
