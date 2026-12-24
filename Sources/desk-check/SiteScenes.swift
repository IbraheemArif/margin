import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit

// What the scenes of the website show besides the window: pages, a form with something covered in two ways, the signs of
// the toolbar, and that form as an example file.

extension SitePictures {
  func drawScenes() throws {
    if isWanted("icons") { try drawIcons() }
    if isWanted("guide") { try drawPages(of: .guide, Array(0..<12), width: 640, quality: 72, in: "guide") }
    if isWanted("code") {
      try drawPages(of: .code, variedPages(of: .code, 48), width: 240, quality: 50, in: "code")
    }
    if isWanted("lease") { try drawLease() }
    if isWanted("w9") { try drawForms() }
  }

  private var scenes: URL { folder.appending(path: "app/scenes") }

  // MARK: Pages

  private func drawPages(of paper: Paper, _ pages: [Int], width: Int, quality: Int, in place: String) throws {
    guard let document = PDFDocument(url: file(paper)) else { throw Problem.missing(paper.rawValue) }
    for (index, page) in pages.enumerated() {
      let picture = try Self.picture(of: page, in: document, width: width)
      try web.write(picture, to: scenes.appending(path: "\(place)/\(index + 1).webp"), quality: quality)
    }
    print(place)
  }

  /// Pages from the beginning to the end. Every third is the one with the fewest words around there, because pages full of
  /// words all look alike when they are small.
  private func variedPages(of paper: Paper, _ count: Int) -> [Int] {
    guard let document = PDFDocument(url: file(paper)), document.pageCount > count else { return [] }
    let step = document.pageCount / count
    return (0..<count).map { part in
      guard part % 3 == 1 else { return part * step }
      let near = stride(from: part * step, to: (part + 1) * step, by: 3)
      let lengths = near.map { page in (page: page, count: document.page(at: page)?.numberOfCharacters ?? 0) }
      return lengths.filter { $0.count > 400 }.min { $0.count < $1.count }?.page ?? part * step
    }
  }

  /// - Parameter height: How much of the page, from its top, in its points. All of it if nil.
  private static func picture(of index: Int, in document: PDFDocument, width: Int, height: CGFloat? = nil) throws
    -> CGImage
  {
    guard let page = document.page(at: index) else { throw Problem.missing("Page \(index + 1)") }
    let whole = page.bounds(for: .cropBox)
    let scale = CGFloat(width) / whole.width
    let part = min(height ?? whole.height, whole.height)
    guard
      let context = CGContext(
        data: nil, width: width, height: Int((part * scale).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw SnapshotError.noGraphics }
    context.setFillColor(.white)
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    context.interpolationQuality = .high
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: part - whole.height)
    page.draw(with: .cropBox, to: context)
    guard let picture = context.makeImage() else { throw SnapshotError.noGraphics }
    return picture
  }

  /// The first page of the lease as it comes out of a copy.
  private func drawLease() throws {
    let sitting = sit()
    try openLease(in: sitting.hand)
    let copy = files.folder.appending(path: "Lease.pdf")
    try save(sitting.hand, to: copy)
    sitting.quit()
    guard let document = PDFDocument(url: copy) else { throw Problem.notMade("lease") }
    try web.write(
      Self.picture(of: 0, in: document, width: 1600), to: scenes.appending(path: "lease.webp"), quality: 80)
    print("lease")
  }

  // MARK: Covered, and gone

  /// Where one of the example files is written. The one from before is gone.
  func example(_ name: String) throws -> URL {
    let place = folder.appending(path: "files")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    let file = place.appending(path: name + ".pdf")
    if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
    return file
  }

  /// `w9.json`: where the number is in both pictures, in percent, and what another program finds there.
  private struct Covered: Codable {
    var width, height: Int
    var x, y, w, h: Double
    var reader = "PDFKit"
    /// What can be selected and copied there in each of the two files.
    var box, gone: String
  }

  /// Nora's W-9 as she keeps it and as she sends it, and beside them one on which somebody drew a black box.
  private func drawForms() throws {
    let (kept, sent) = (try example("w9-kept"), try example("w9-sent"))
    let sitting = sit()
    let hand = sitting.hand
    try openFormToSign(in: hand)
    hand.show(0, at: 596, 600)
    try signForm(in: hand)
    try save(hand, to: kept)
    hand.show(0, at: 383, 500)
    hand.type("b")
    hand.wait { !hand.desk.wordsAreMissing }
    // With Option it covers an area and not words: here all nine squares and what is printed between them.
    hand.drag(from: hand.onPage(0, 416.5, 371), to: hand.onPage(0, 577, 396.5), flags: .option)
    let black = hand.model.packet.pages[0].marks.filter(\.isBlackout).map(\.frame)
    guard let first = black.first else { throw Problem.notMade("black") }
    let area = black.dropFirst().reduce(first) { $0.union($1) }
    hand.settle(1)
    try save(hand, to: sent)
    sitting.quit()

    // A black box as many programs draw it: over the page, and nothing under it is touched.
    let boxed = files.folder.appending(path: "Boxed.pdf")
    guard let document = PDFDocument(url: kept), let page = document.page(at: 0) else {
      throw Problem.notMade(kept.lastPathComponent)
    }
    let box = PDFAnnotation(bounds: area, forType: .square, withProperties: nil)
    (box.color, box.interiorColor) = (.black, .black)
    page.addAnnotation(box)
    guard document.write(to: boxed) else { throw Problem.notMade(boxed.lastPathComponent) }

    guard let drawn = PDFDocument(url: boxed), let finished = PDFDocument(url: sent) else {
      throw Problem.notMade(sent.lastPathComponent)
    }
    // Down to the line that is signed.
    let part: CGFloat = 600
    var pictures: [CGImage] = []
    for (name, document) in [("w9-box", drawn), ("w9-gone", finished)] {
      let picture = try Self.picture(of: 0, in: document, width: 1600, height: part)
      try web.write(picture, to: scenes.appending(path: name + ".webp"), quality: 80)
      pictures.append(picture)
    }
    func share(_ length: CGFloat, of whole: CGFloat) -> Double { (length / whole * 10_000).rounded() / 100 }
    let covered = Covered(
      width: pictures[0].width, height: pictures[0].height, x: share(area.minX, of: 612),
      y: share(792 - area.maxY, of: part), w: share(area.width, of: 612), h: share(area.height, of: part),
      box: Self.text(in: area, of: drawn), gone: Self.text(in: area, of: finished))
    let writer = JSONEncoder()
    writer.outputFormatting = [.prettyPrinted, .sortedKeys]
    try writer.encode(covered).write(to: scenes.appending(path: "w9.json"))

    guard Self.digits(covered.box) == Self.number, covered.gone.isEmpty else { throw Problem.notMade("w9.json") }
    let bytes = try Data(contentsOf: sent)
    let isLeft = [Self.number, "987-65-4321"].contains { bytes.range(of: Data($0.utf8)) != nil }
    if isLeft || Self.digits(finished.string ?? "").contains(Self.number) {
      throw Problem.stillSays(sent.lastPathComponent)
    }
    print("w9")
  }

  /// What can be selected there, as somebody would who drags over it.
  private static func text(in area: CGRect, of document: PDFDocument) -> String {
    let words = document.page(at: 0)?.selection(for: area)?.string ?? ""
    return words.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func digits(_ text: String) -> String { text.filter(\.isNumber) }

  // MARK: Signs

  private func drawIcons() throws {
    let place = scenes.appending(path: "icons")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    var signs = Dictionary(uniqueKeysWithValues: ToolbarPlace.all.map { ($0.siteName, $0.icon) })
    // Those for pages, and for the document as a whole.
    let others: [IconArt] = [
      .undo, .redo, .print, .find, .magnifier, .pages, .glance, .pagesSide, .marginSide, .turn, .crop, .delete,
      .leaveOut, .putBack, .plus, .done,
    ]
    for sign in others { signs[sign.fileName] = sign }
    for (name, sign) in signs {
      try Data(sign.svg.utf8).write(to: place.appending(path: name + ".svg"))
    }
    print("icons")
  }
}
