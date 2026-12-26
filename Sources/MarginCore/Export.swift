import CoreGraphics
import CoreText
import Foundation

/// Makes the PDF that leaves the app.
///
/// A copy is always a new file, drawn page by page. Nothing is ever taken out of the original,
/// because what a PDF editor takes out of a file tends to survive somewhere in it: bookmarks,
/// document details, attachments, earlier versions. Drawing starts with nothing instead.
///
/// There are two kinds of copy, and the pages decide which. If any of them has something blacked
/// out, every page becomes a picture. No caller can ask for the other kind. A page that was cropped or
/// whited out becomes a picture in any case: otherwise what was there would still be, only out of sight.
public enum Export {
  public static func isPicturesOnly(_ pages: [Page]) -> Bool {
    pages.contains(where: \.hasBlackout)
  }

  /// Finishes the whole copy in memory or throws, so there is never half a file to leave behind.
  ///
  /// Call it away from the main thread: it takes as long as drawing every page does. `progress` is
  /// called on the same thread after each page with the part that is done, from 0 to 1. Cancelling
  /// the task it runs in makes it throw `CancellationError` before the next page.
  ///
  /// Pages that become pictures are made several at once, and put into the copy in their order.
  ///
  /// `reader` makes a copy of pictures searchable. An ordinary copy has its text anyway, so there
  /// it isn't used.
  public static func data(
    for pages: [Page], searchableWith reader: (any WordReader)? = nil,
    progress: ((Double) -> Void)? = nil
  ) throws -> Data {
    try data(for: pages, searchableWith: reader, threads: nil, progress: progress)
  }

  /// - Parameter threads: Nil for as many as there is room for. The copy is the same with any number of them.
  static func data(
    for pages: [Page], searchableWith reader: (any WordReader)? = nil, threads: Int?,
    progress: ((Double) -> Void)? = nil
  ) throws -> Data {
    guard !pages.isEmpty else { throw Problem.nothingToExport }
    let asPictures = isPicturesOnly(pages)
    if let problem = problem(with: pages) { throw problem }

    let data = NSMutableData()
    guard let consumer = CGDataConsumer(data: data),
      let pdf = CGContext(consumer: consumer, mediaBox: nil, nil)
    else { throw Problem.copyFailed }

    // Fonts go into the copy once for each document they are drawn from. These are drawn from by nobody else, neither the
    // window nor the pages that become pictures, so that the copy is the same whatever else goes on.
    var own: [ObjectIdentifier: SourceFile] = [:]
    func finish(_ index: Int, _ picture: FinishedPage?) throws {
      try autoreleasepool {
        if let picture {
          add(picture, to: pdf)
        } else {
          var page = pages[index]
          if let file = page.source?.file {
            let twin = own[ObjectIdentifier(file)] ?? file.twin()
            own[ObjectIdentifier(file)] = twin
            page.sheet = page.sheet.drawn(from: twin)
          }
          pdf.beginPDFPage(boxes(of: page))
          guard page.draw(in: pdf) else { throw Problem.pageFailed(index + 1) }
          pdf.endPDFPage()
        }
      }
      progress?(Double(index + 1) / Double(pages.count))
    }
    if hasPictures(pages) {
      let threads = threads ?? SeveralPages.threads
      let turns = ReadingTurns()
      try SeveralPages.each(of: pages.count, threads: threads) { _, index, isWanted -> FinishedPage? in
        let page = pages[index]
        guard asPictures || page.isPictureInCopy else { return nil }
        return try FinishedPage(page, number: index + 1, searchableWith: reader, turns, isWanted: isWanted)
      } take: {
        try finish($0, $1)
      }
    } else {
      // Print goes into the copy as print, and only one thread can write that.
      for index in pages.indices {
        try Stopping.check()
        try finish(index, nil)
      }
    }
    pdf.closePDF()

    let copy = data as Data
    guard let provider = CGDataProvider(data: copy as CFData),
      CGPDFDocument(provider)?.numberOfPages == pages.count
    else { throw Problem.copyFailed }
    return copy
  }

  private static func boxes(of page: Page) -> CFDictionary {
    boxes(size: page.size, crop: page.crop)
  }

  private static func boxes(size: CGSize, crop: CGRect? = nil) -> CFDictionary {
    func box(_ rect: CGRect) -> Data { withUnsafeBytes(of: rect) { Data($0) } }
    var boxes = [kCGPDFContextMediaBox: box(CGRect(origin: .zero, size: size))]
    if let crop { boxes[kCGPDFContextCropBox] = box(crop) }
    return boxes as CFDictionary
  }

  /// Whether words have to be read from pictures, so that they can be found in the copy.
  public static func hasPictures(_ pages: [Page]) -> Bool {
    isPicturesOnly(pages) || pages.contains(where: \.isPictureInCopy)
  }

  // MARK: Blacking out

  /// Why no copy can have these pages while something on them is blacked out. Nil if one can, or if
  /// nothing is. The app asks as soon as something is, so that nobody learns it at the end.
  public static func problem(with pages: [Page]) -> Problem? {
    guard isPicturesOnly(pages) else { return nil }
    guard pages.count <= Limits.blackoutPages else { return .tooManyPagesToBlackOut }
    let tooLarge = pages.firstIndex { page in
      PrintedPage.pixelsPerPoint(for: PrintedPage.shown(of: page).size) == nil
    }
    return tooLarge.map { .tooLargeToBlackOut($0 + 1) }
  }

  /// A page that is a picture, with the words that were read in it.
  private struct FinishedPage {
    let printed: PrintedPage
    var words: [FoundWord] = []

    init(
      _ page: Page, number: Int, searchableWith reader: (any WordReader)?, _ turns: ReadingTurns,
      isWanted: @escaping @Sendable () -> Bool
    ) throws {
      printed = try PrintedPage(page, number: number)
      guard let reader else { return }
      let picture = FinishedPicture(
        image: printed.image, size: printed.size, isPrint: !printed.isLossy && page.isPrint, isWanted: isWanted)
      let read = try turns.wait(while: isWanted) { try reader.words(in: picture) }
      words = visible(printed.searchable(read), in: printed)
    }
  }

  /// The Mac recognizes words in one picture after another, whoever asks. More than two at once would only take memory,
  /// and all of them would have to be finished when somebody cancels.
  private final class ReadingTurns: Sendable {
    private let free = DispatchSemaphore(value: 2)

    func wait<Result>(while isWanted: () -> Bool, _ work: () throws -> Result) throws -> Result {
      while free.wait(timeout: .now() + .milliseconds(30)) == .timedOut {
        guard isWanted() else { throw CancellationError() }
      }
      defer { free.signal() }
      guard isWanted() else { throw CancellationError() }
      return try work()
    }
  }

  private static func add(_ page: FinishedPage, to pdf: CGContext) {
    let printed = page.printed
    let whole = CGRect(origin: .zero, size: printed.size)
    pdf.beginPDFPage(boxes(size: printed.size))
    pdf.draw(printed.image, in: whole)
    if printed.isLossy {
      // What was there is gone already. This only gives the black a sharp edge again, which a
      // photo format blurs.
      pdf.setFillColor(CGColor(gray: 0, alpha: 1))
      for area in printed.black { pdf.fill(area.intersection(whole)) }
    }
    if !page.words.isEmpty { write(page.words, on: printed, to: pdf) }
    pdf.endPDFPage()
  }

  /// Leaves out words where the picture shows nothing. A reader can be wrong, and the last look
  /// takes such a word for one that came from elsewhere.
  private static func visible(_ words: [FoundWord], in printed: PrintedPage) -> [FoundWord] {
    let scale = CGFloat(printed.image.width) / printed.size.width
    let picture = Rendering(size: printed.size, scale: scale) { context in
      context.interpolationQuality = .none
      context.draw(printed.image, in: CGRect(origin: .zero, size: printed.size))
    }
    return words.filter { word in areasWritten(for: word).allSatisfy { picture?.isBlank(in: $0) == false } }
  }

  /// The parts of a word that may each become a text of its own in the copy, because their letters come from different parts
  /// of a font. On a line that isn't upright the last look wants to see something under every one of them, so a word that
  /// was measured too roughly for that is left out as a whole.
  private static func areasWritten(for word: FoundWord) -> [CGRect] {
    guard word.turn != .none, !word.text.allSatisfy(isWrittenWithSpaces) else { return [word.area] }
    let area = word.turn.upright(word.area)
    let line = line(word.text, size: max(area.height, 1))
    let width = CTLineGetTypographicBounds(line, nil, nil, nil)
    guard width > 0 else { return [word.area] }
    let text = word.text
    let ends = text.indices.dropFirst().filter { index in
      !isWrittenWithSpaces(text[index]) || !isWrittenWithSpaces(text[text.index(before: index)])
    }
    let places = ([text.startIndex] + ends + [text.endIndex]).map { index in
      CTLineGetOffsetForStringIndex(line, index.utf16Offset(in: text), nil) * area.width / width
    }
    return zip(places, places.dropFirst()).map { start, end in
      // Letters that are written from right to left begin at their right.
      CGRect(x: area.minX + min(start, end), y: area.minY, width: abs(end - start), height: area.height)
        .applying(word.turn.aboutOrigin)
    }
  }

  /// Whether Core Graphics writes this letter in one text with the space behind it. It does with those that every PDF knows
  /// by a single byte, and never with *€* or *ś*.
  private static func isWrittenWithSpaces(_ letter: Character) -> Bool {
    letter.isASCII || "’”»".contains(letter)
      || ("\u{C0}"..."\u{FF}").contains(letter) && letter.isLetter && String(letter).canBeConverted(to: .macOSRoman)
  }

  private static func line(_ text: String, size: CGFloat) -> CTLine {
    let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
    // Letter by letter: where *fi* is one shape, that is a text of its own, and so is the space behind it.
    let look = [kCTFontAttributeName: font, kCTLigatureAttributeName: 0] as [CFString: Any]
    return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, look as CFDictionary))
  }

  /// Writes words that can be found and selected but aren't drawn, over where they are in the
  /// picture and along their print. Across it, the letters of a word on its side would all lie squeezed into its height,
  /// where whoever looks for one of them finds nothing but paper.
  private static func write(_ words: [FoundWord], on page: PrintedPage, to pdf: CGContext) {
    pdf.saveGState()
    pdf.setTextDrawingMode(.invisible)
    for (index, word) in words.enumerated() {
      // As it would lie if its print were upright.
      let area = word.turn.upright(word.area)
      // Letters reach from a fifth below their line to four fifths above it, near enough.
      let size = max(area.height, 1)
      var written = line(word.text, size: size)
      let width = CTLineGetTypographicBounds(written, nil, nil, nil)
      guard width > 0, !hasPictures(written) else { continue }
      if index + 1 < words.count {
        let apart = line(word.text + " ", size: size)
        let room = CTLineGetTypographicBounds(apart, nil, nil, nil) * area.width / width
        // Behind a word that is set very wide the space is so wide as well that the last look would take it for a word that
        // came from elsewhere. There it is left to the gap. That only goes for letters of another font than the space:
        // plain ones are written together with it, and nobody takes the two for a word each.
        // The last look only knows a space by itself on lines that are upright, so on others there is none.
        let isPart =
          word.turn == .none
          ? room - area.width < size / 2 || word.text.allSatisfy(\.isASCII)
          : word.text.last.map(isWrittenWithSpaces) == true
        if isPart, isFollowed(word, by: words[index + 1], on: page, reachingTo: area.minX + room) {
          written = apart
        }
      }
      pdf.saveGState()
      if word.turn != .none { pdf.concatenate(word.turn.aboutOrigin) }
      pdf.translateBy(x: area.minX, y: area.minY + size * 0.2)
      pdf.scaleBy(x: area.width / width, y: 1)
      pdf.textMatrix = .identity
      pdf.textPosition = .zero
      CTLineDraw(written, pdf)
      pdf.restoreGState()
    }
    pdf.restoreGState()
  }

  /// Whether a space is written after a word, because another one stands behind it on the same line. Who opens the copy
  /// only guesses by the gap otherwise, and reads *the day before* as one word where it is narrow.
  ///
  /// Never beside black: nothing there may be any different for what is under it. The space is always one, however wide
  /// the gap is, and it belongs to its word, because a text over nothing but paper stops the copy.
  ///
  /// - Parameter end: Where the space ends, if the print were upright.
  private static func isFollowed(
    _ word: FoundWord, by next: FoundWord, on page: PrintedPage, reachingTo end: CGFloat
  ) -> Bool {
    guard next.turn == word.turn else { return false }
    let (area, other) = (word.turn.upright(word.area), next.turn.upright(next.area))
    let height = min(area.height, other.height)
    guard abs(area.midY - other.midY) < height * 0.5, other.midX > area.maxX else { return false }
    var between = area.union(other)
    between.size.width = max(between.maxX, end) - between.minX
    return page.isClear(of: between.applying(word.turn.aboutOrigin))
  }

  /// Emoji are little pictures, and Core Graphics draws those however invisible the text is.
  private static func hasPictures(_ line: CTLine) -> Bool {
    (CTLineGetGlyphRuns(line) as? [CTRun] ?? []).contains { run in
      let attributes = CTRunGetAttributes(run) as? [CFString: AnyObject] ?? [:]
      guard let font = attributes[kCTFontAttributeName], CFGetTypeID(font) == CTFontGetTypeID()
      else { return true }
      let traits = CTFontGetSymbolicTraits(unsafeDowncast(font, to: CTFont.self))
      return traits.contains(.traitColorGlyphs)
    }
  }
}

extension Packet {
  /// Writes a finished copy, whole or not at all, and never over a file the pages came from.
  public func save(_ copy: Data, to destination: URL) throws {
    guard !isOriginal(destination) else { throw Problem.wouldReplaceSource }
    try copy.write(to: destination, options: .atomic)
  }
}
