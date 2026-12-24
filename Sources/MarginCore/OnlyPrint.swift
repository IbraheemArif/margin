import CoreGraphics
import PDFKit

/// The object a scanner was started with. Core Graphics only hands back a pointer to it.
private func look(_ info: UnsafeMutableRawPointer?) -> OnlyPrint? {
  info.map { Unmanaged<OnlyPrint>.fromOpaque($0).takeUnretainedValue() }
}

/// Whether everything that can be seen on a page of a file is letters of a font, beside rules and frames.
///
/// In a copy such a page is as sharp as print can be, and whoever reads it there needs no help from a dictionary. But a
/// name can also stand on a page as a picture, in the hand of somebody who signed, or in outlines without a font. There
/// the dictionary helps, and a name that was read wrongly would be missed. So wherever this isn't sure, it says no.
final class OnlyPrint {
  /// What is shorter could be a part of a letter: one inch.
  private static let shortestRule: CGFloat = 72

  private struct State {
    var place = CGAffineTransform.identity
    /// Its letters are drawn by the file itself and not by a font, or can't be seen.
    var hasOddFont = false
    var hasOddMode = false
  }
  private var isSo = true
  private var state = State()
  private var saved: [State] = []
  private var depth = 0
  private var pageResources: CGPDFDictionaryRef?

  /// The path that is being made: whether it has only level and upright lines, and whether each part of it is long.
  private var (isUpright, isLong) = (true, true)
  private var part: [CGPoint] = []

  static func isAll(on page: PDFPage) -> Bool {
    // What was put on it by another program is drawn as well, and can be anything. These two can't be seen.
    guard page.annotations.allSatisfy({ ["Link", "Popup"].contains($0.type) }), let content = page.pageRef else {
      return false
    }
    let look = OnlyPrint()
    if let dictionary = content.dictionary {
      CGPDFDictionaryGetDictionary(dictionary, "Resources", &look.pageResources)
    }
    look.scan(CGPDFContentStreamCreateWithPage(content))
    return look.isSo
  }

  private init() {}

  private func scan(_ stream: CGPDFContentStreamRef) {
    defer { CGPDFContentStreamRelease(stream) }
    guard let table = CGPDFOperatorTableCreate() else { return isSo = false }
    defer { CGPDFOperatorTableRelease(table) }
    Self.fill(table)
    let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
    defer { CGPDFScannerRelease(scanner) }
    if !CGPDFScannerScan(scanner) { isSo = false }
  }

  private static func fill(_ table: CGPDFOperatorTableRef) {
    CGPDFOperatorTableSetCallback(table, "q") { _, info in
      guard let it = look(info) else { return }
      // Nobody saves as often as that.
      if it.saved.count < 1_000 { it.saved.append(it.state) } else { it.isSo = false }
    }
    CGPDFOperatorTableSetCallback(table, "Q") { _, info in
      guard let it = look(info), let state = it.saved.popLast() else { return }
      it.state = state
    }
    CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
      guard let it = look(info) else { return }
      guard let change = pdfTransform(scanner) else { return it.isSo = false }
      it.state.place = change.concatenating(it.state.place)
    }
    // Pictures, also those written into the instructions, and colours that run into each other.
    for other in ["BI", "EI", "sh"] {
      CGPDFOperatorTableSetCallback(table, other) { _, info in look(info)?.isSo = false }
    }
    CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in look(info)?.draw(scanner) }

    // A pattern has a name, and a colour only numbers. It can paint anything.
    for colour in ["scn", "SCN"] {
      CGPDFOperatorTableSetCallback(table, colour) { scanner, info in
        var name: UnsafePointer<CChar>?
        if CGPDFScannerPopName(scanner, &name) { look(info)?.isSo = false }
      }
    }
    // So can what lets a colour through only here and there.
    CGPDFOperatorTableSetCallback(table, "gs") { scanner, info in
      var (name, facts, mask): (UnsafePointer<CChar>?, CGPDFDictionaryRef?, CGPDFDictionaryRef?)
      guard let it = look(info) else { return }
      guard CGPDFScannerPopName(scanner, &name), let name,
        let object = CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), "ExtGState", name),
        CGPDFObjectGetValue(object, .dictionary, &facts), let facts,
        !CGPDFDictionaryGetDictionary(facts, "SMask", &mask)
      else { return it.isSo = false }
    }

    CGPDFOperatorTableSetCallback(table, "Tf") { scanner, info in look(info)?.takeFont(scanner) }
    CGPDFOperatorTableSetCallback(table, "Tr") { scanner, info in
      var mode: CGPDFInteger = 0
      // 0 to 2 fill and stroke. 3 draws nothing, and with the others something else can be seen through the letters.
      let isUsual = CGPDFScannerPopInteger(scanner, &mode) && (0...2).contains(mode)
      look(info)?.state.hasOddMode = !isUsual
    }
    for text in ["Tj", "TJ", "'", "\""] {
      CGPDFOperatorTableSetCallback(table, text) { _, info in
        guard let it = look(info), it.state.hasOddMode || it.state.hasOddFont else { return }
        it.isSo = false
      }
    }

    // Paths
    CGPDFOperatorTableSetCallback(table, "m") { scanner, info in
      guard let it = look(info), let y = pdfNumber(scanner), let x = pdfNumber(scanner) else { return }
      it.endPart()
      it.part = [CGPoint(x: x, y: y).applying(it.state.place)]
    }
    CGPDFOperatorTableSetCallback(table, "l") { scanner, info in
      guard let it = look(info), let y = pdfNumber(scanner), let x = pdfNumber(scanner) else { return }
      it.line(to: CGPoint(x: x, y: y).applying(it.state.place))
    }
    CGPDFOperatorTableSetCallback(table, "h") { _, info in
      guard let it = look(info), let start = it.part.first else { return }
      it.line(to: start)
    }
    for curve in ["c", "v", "y"] {
      CGPDFOperatorTableSetCallback(table, curve) { _, info in look(info)?.isUpright = false }
    }
    CGPDFOperatorTableSetCallback(table, "re") { scanner, info in
      guard let it = look(info), let height = pdfNumber(scanner), let width = pdfNumber(scanner),
        let y = pdfNumber(scanner), let x = pdfNumber(scanner)
      else { return }
      it.endPart()
      let corners = [(x, y), (x + width, y), (x + width, y + height), (x, y + height), (x, y)]
      for (index, corner) in corners.enumerated() {
        let point = CGPoint(x: corner.0, y: corner.1).applying(it.state.place)
        if index == 0 { it.part = [point] } else { it.line(to: point) }
      }
      it.endPart()
    }
    for paint in ["f", "F", "f*", "B", "B*", "b", "b*", "S", "s"] {
      CGPDFOperatorTableSetCallback(table, paint) { _, info in look(info)?.endPath(isPainted: true) }
    }
    CGPDFOperatorTableSetCallback(table, "n") { _, info in look(info)?.endPath(isPainted: false) }
    // Letters can be cut out of a colour as well.
    for clip in ["W", "W*"] {
      CGPDFOperatorTableSetCallback(table, clip) { _, info in
        guard let it = look(info), !it.isUpright else { return }
        it.isSo = false
      }
    }
  }

  // MARK: Paths

  private func line(to point: CGPoint) {
    if let last = part.last, abs(last.x - point.x) > 0.05, abs(last.y - point.y) > 0.05 { isUpright = false }
    part.append(point)
  }

  private func endPart() {
    defer { part = [] }
    guard let first = part.first else { return }
    let area = part.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    // A row of corners as long as a line could be a word.
    if max(area.width, area.height) < Self.shortestRule || part.count > 6 { isLong = false }
  }

  private func endPath(isPainted: Bool) {
    endPart()
    if isPainted, !isUpright || !isLong { isSo = false }
    (isUpright, isLong) = (true, true)
  }

  // MARK: Fonts, pictures and forms

  private func takeFont(_ scanner: CGPDFScannerRef) {
    var (name, kind): (UnsafePointer<CChar>?, UnsafePointer<CChar>?)
    var font: CGPDFDictionaryRef?
    guard pdfNumber(scanner) != nil, CGPDFScannerPopName(scanner, &name), let name,
      let object = CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), "Font", name),
      CGPDFObjectGetValue(object, .dictionary, &font), let font, CGPDFDictionaryGetName(font, "Subtype", &kind),
      let kind
    else { return state.hasOddFont = true }
    // Each of its letters is a small drawing or a picture.
    state.hasOddFont = String(cString: kind) == "Type3"
  }

  private func draw(_ scanner: CGPDFScannerRef) {
    let content = CGPDFScannerGetContentStream(scanner)
    var (name, kind): (UnsafePointer<CChar>?, UnsafePointer<CChar>?)
    var stream: CGPDFStreamRef?
    guard isSo, depth < 12, CGPDFScannerPopName(scanner, &name), let name,
      let object = CGPDFContentStreamGetResource(content, "XObject", name),
      CGPDFObjectGetValue(object, .stream, &stream), let stream, let facts = CGPDFStreamGetDictionary(stream),
      CGPDFDictionaryGetName(facts, "Subtype", &kind), let kind, String(cString: kind) == "Form"
    else { return isSo = false }
    // It is drawn like a page of its own, and can draw further ones.
    depth += 1
    let (before, stack) = (state, saved)
    if let change = Self.matrix(of: facts) { state.place = change.concatenating(state.place) }
    // Without resources of its own, it uses those of the page.
    var resources = pageResources
    CGPDFDictionaryGetDictionary(facts, "Resources", &resources)
    if let resources { scan(CGPDFContentStreamCreateWithStream(stream, resources, content)) } else { isSo = false }
    (state, saved) = (before, stack)
    depth -= 1
  }

  private static func matrix(of form: CGPDFDictionaryRef) -> CGAffineTransform? {
    var list: CGPDFArrayRef?
    guard CGPDFDictionaryGetArray(form, "Matrix", &list), let list, CGPDFArrayGetCount(list) == 6 else { return nil }
    let numbers = (0..<6).map { index in
      var value: CGPDFReal = 0
      CGPDFArrayGetNumber(list, index, &value)
      return value
    }
    return CGAffineTransform(
      a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
  }
}

extension Mark {
  /// What lies on a page and draws no letters, whoever did it: marked words, black and white areas, and the place of a
  /// remark.
  var leavesPrint: Bool {
    switch kind {
    case .highlight, .blackout, .place: true
    default: false
    }
  }
}
