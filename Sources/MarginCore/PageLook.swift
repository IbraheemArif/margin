import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// One page of a copy, held against the page it should be. Its words are read once, for everything that is looked for
/// among them. Only one thread can use it.
final class PageLook {
  private let copied: PDFPage
  private let content: CopyContent
  private let page: Page
  private let number: Int
  private let isPictures: Bool
  private let isSearchable: Bool
  private let seen: Rendering
  /// The picture itself if it is a JPEG, which can be drawn over.
  private let photo: Rendering?
  /// The part of the page that is in the copy. Ordinary copies hold all of it and say which part
  /// to show. Copies made of pictures hold only that part.
  private let shown: CGRect
  private let uncropped: PDFPage
  private let text: String
  private lazy var said = HeldText.Said(text)
  /// The words of the page with their places, each looked up for itself, which is slow.
  private lazy var words = placedWords
  /// What its stamps, its watermark and its page number say.
  private lazy var stamps = stampedWords
  /// Where each of the words that are blacked out may still stand on this page, by what is blacked out.
  private let left: [String: LeftPlaces.OnPage]

  private var size: CGSize {
    isPictures ? shown.size : page.size
  }
  /// From the page to its copy.
  private var offset: CGPoint { isPictures ? shown.origin : .zero }
  /// The black areas on the copy, cut to what is left of them on it.
  private let black: [CGRect]

  /// `uncropped` is the same page without its crop, for reading its words.
  init?(
    _ copied: PDFPage, uncropped: PDFPage, _ drawing: CGPDFPage, of page: Page, number: Int,
    isPictures: Bool, isSearchable: Bool, left: [(held: HeldText, places: LeftPlaces)] = []
  ) {
    self.copied = copied
    self.left = left.reduce(into: [:]) { all, item in
      let places = item.places.on(page.id)
      if !places.isEmpty { all[item.held.original] = places }
    }
    self.page = page
    self.number = number
    self.isPictures = isPictures
    self.isSearchable = isSearchable
    content = CopyContent(drawing)
    shown = page.crop ?? CGRect(origin: .zero, size: page.size)

    let box = copied.bounds(for: .mediaBox)
    let offset = isPictures ? shown.origin : .zero
    black = page.marks.compactMap(\.blackout).compactMap { blackout in
      let left = blackout.area.offsetBy(dx: -offset.x, dy: -offset.y)
        .intersection(CGRect(origin: .zero, size: box.size))
      return left.isNull || left.isEmpty ? nil : left
    }

    // Pictures are drawn with exactly as many pixels as they have, so that nothing is averaged
    // away. Anything the copy doesn't paint shows as a colour no page is.
    var scale = min(2, (20_000_000 / max(box.width * box.height, 1)).squareRoot())
    var paper = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    if isPictures, let picture = Self.pictureWidth(drawing), box.width > 0 {
      let own = CGFloat(picture) / box.width
      if own * own * box.width * box.height <= 29_000_000 { scale = own }
      paper = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
    }
    guard
      let seen = Rendering(
        size: box.size, scale: scale, on: paper,
        drawing: { context in
          context.interpolationQuality = .none
          copied.draw(with: .mediaBox, to: context)
        })
    else { return nil }
    self.seen = seen
    photo = content.pictures.first?.jpeg.flatMap { data in
      guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { return nil }
      return Rendering(size: box.size, scale: CGFloat(image.width) / box.width) { context in
        context.draw(image, in: CGRect(origin: .zero, size: box.size))
      }
    }
    self.uncropped = uncropped
    text = uncropped.string ?? ""
  }

  /// Of the widest picture that a page can draw, in its own dots.
  static func pictureWidth(_ page: CGPDFPage) -> Int? {
    var (resources, objects): (CGPDFDictionaryRef?, CGPDFDictionaryRef?)
    var width = 0
    guard let dictionary = page.dictionary,
      CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources,
      CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects
    else { return nil }
    CGPDFDictionaryApplyBlock(
      objects,
      { _, object, _ in
        var stream: CGPDFStreamRef?
        var here: CGPDFInteger = 0
        if CGPDFObjectGetValue(object, .stream, &stream), let stream,
          let facts = CGPDFStreamGetDictionary(stream),
          CGPDFDictionaryGetInteger(facts, "Width", &here)
        {
          width = max(width, here)
        }
        return true
      }, nil)
    return width > 0 ? width : nil
  }

  // MARK: What must be true

  /// - Parameter missed: The words that a black area was meant for and doesn't lie on.
  func findings(held: [HeldText], missed: Set<String> = []) -> [CopyMismatch.Finding] {
    var findings: [CopyMismatch.Finding] = []
    let box = copied.bounds(for: .mediaBox)
    guard copied.rotation == 0, box.origin == .zero, abs(box.width - size.width) < 0.5,
      abs(box.height - size.height) < 0.5
    else { return [.wrongSize(page: number)] }
    if !copied.bounds(for: .cropBox).isNear(isPictures ? box : page.crop ?? box) {
      findings.append(.wrongSize(page: number))
    }
    if !copied.annotations.isEmpty { findings.append(.annotations) }
    if isPictures { findings += pictureFindings }

    for held in held where held.isFound(among: said) && !isOnlyLeft(held) {
      if !missed.contains(held.original), isPlainToSee(held) { continue }
      findings.append(.heldText(held.original, page: number))
    }
    for mark in page.marks where !isSeen(mark) {
      findings.append(
        mark.isSignature ? .signatureMissing(page: number) : .answerMissing(page: number))
    }
    if !looksLikeThePage { findings.append(.wrongPage(number)) }
    return findings
  }

  private var pictureFindings: [CopyMismatch.Finding] {
    var findings: [CopyMismatch.Finding] = []
    let isWhole = content.pictures.first.map { picture in
      CGRect(x: 0, y: 0, width: 1, height: 1).applying(picture.place)
        .isNear(CGRect(origin: .zero, size: size))
    }
    let isPhoto = content.pictures.first?.jpeg != nil
    // Only a photo may have something drawn on it: the black once more, to give it sharp edges.
    if content.pictures.count != 1 || content.availablePictures != 1 || isWhole != true
      || content.others > 0 || content.texts.contains(where: { !$0.isInvisible })
      || content.fills > (isPhoto ? black.count : 0)
    {
      findings.append(.notPictures(page: number))
    }
    for area in black {
      // A thin area may hold no whole pixel. It was covered with a margin, so looking at it with
      // one finds some.
      let drawn = seen.brightest(in: area) ?? 0
      if drawn > 3 { findings.append(.notBlack(page: number)) }
      guard isPhoto else { continue }
      // JPEG lets what is beside an edge ripple into it, up to about 45 of 255 and for at most a
      // block of 16 pixels. White paper under the black would be far brighter than that, and
      // further in there is no ripple at all.
      let inner = area.insetBy(dx: 17 / photoScale, dy: 17 / photoScale)
      let (edge, middle) = (
        photo?.brightest(in: area) ?? (photo == nil ? 255 : 0),
        inner.isNull ? 0 : photo?.brightest(in: inner) ?? 0
      )
      if edge > 100 || middle > 8 { findings.append(.onlyCovered(page: number)) }
    }

    let written = content.texts.map(\.area)
    if written.contains(where: { text in black.contains { $0.intersects(text) } }) {
      findings.append(.textAtBlack(page: number))
    }
    // Every word has to stand for something in the picture. Otherwise it came from elsewhere.
    let hasText = !written.isEmpty || text.contains { !$0.isWhitespace }
    if isSearchable ? hasUnseen(among: written) : hasText {
      findings.append(.unexpectedText(page: number))
    }
    return findings
  }

  /// Whether one of these texts lies where nothing can be seen.
  ///
  /// A word is written as several texts if its letters come from different parts of a font, and then the space behind
  /// *850 €* is one by itself. What begins where the text before it ends, on the same line, belongs to that one, as long as
  /// it reaches no further over the paper than half its height. That is too little for a word that came from elsewhere.
  private func hasUnseen(among texts: [CGRect]) -> Bool {
    var last = CGRect.null
    // Where the last text ends of which something can be seen.
    var end = -CGFloat.infinity
    return texts.contains { text in
      let isGoingOn =
        abs(text.minX - last.maxX) < 0.5 && abs(text.minY - last.minY) < 0.5 && abs(text.maxY - last.maxY) < 0.5
      last = text
      if !seen.isBlank(in: text) {
        end = text.maxX
        return false
      }
      return !isGoingOn || text.maxX - end > text.height / 2
    }
  }

  private var photoScale: CGFloat { photo?.scale ?? 1 }

  // MARK: Words that were left where they are

  /// Whether everything on the page that says it stands where the person was told about it, and can
  /// be seen there, all of it.
  private func isOnlyLeft(_ held: HeldText) -> Bool {
    let (places, signatures) = (placesLeft(for: held), signatures(for: held))
    guard !places.isEmpty || !signatures.isEmpty else { return false }
    let said = held.places(among: words.said)
    return !said.isEmpty
      && said.allSatisfy { found in
        places.contains { place in words.areas[found.words].allSatisfy { isAt(place.areas, $0) } }
          || signatures.contains { name in words.areas[found.words].allSatisfy { isPart(of: name, $0) } }
      }
  }

  /// Whether it can be read everywhere the page says it. Someone can leave a word where it is, and is told that it is
  /// there. What nobody can see is another matter: nobody could know that it is still in the copy.
  private func isPlainToSee(_ held: HeldText) -> Bool {
    let said = held.places(among: words.said)
    return !said.isEmpty
      && said.allSatisfy { found in
        words.areas[found.words].allSatisfy { area in
          // PDFKit doesn't say which way a word runs, but the instructions that write it do.
          isPlainToSee(area, writtenBy: content.texts.filter { $0.area.intersects(area) })
        }
      }
  }

  private func isPlainToSee(_ word: CGRect, writtenBy texts: [CopyContent.Text]) -> Bool {
    let middle = middle(of: word, writtenBy: texts)
    let whole = isPictures ? CGRect(origin: .zero, size: size) : shown
    return !word.isNull && whole.contains(middle) && !black.contains { $0.intersects(middle) }
      && !seen.isBlank(in: middle)
  }

  /// A word counts as high as its whole line, so black on the next line can reach into it. A quarter of that is left out
  /// above and below the letters, whichever way they run, and never anything at the ends of the word. Where print that
  /// lies in several ways meets, nobody can say what is above, and nothing is left out.
  private func middle(of word: CGRect, writtenBy texts: [CopyContent.Text]) -> CGRect {
    if !texts.contains(where: \.isOnItsSide) { return word.insetBy(dx: 0, dy: word.height * 0.25) }
    return texts.allSatisfy(\.isOnItsSide) ? word.insetBy(dx: word.width * 0.25, dy: 0) : word
  }

  /// How often the words are written out in the instructions that write what was left.
  func spelled(_ held: HeldText) -> Int {
    let wanted = Data(held.original.utf8)
    // Whether something can be seen takes far longer to say than whether it has the words.
    let saying = content.texts.filter { $0.bytes.offset(of: wanted, from: 0) != nil }
    guard !saying.isEmpty else { return 0 }
    let (places, signatures) = (placesLeft(for: held), signatures(for: held))
    return saying.filter { text in
      isPlainToSee(text.area, writtenBy: [text]) || places.contains { isAt($0.areas, text.area) }
        || signatures.contains { isPart(of: $0, text.area) }
    }.reduce(0) { $0 + $1.bytes.count(of: wanted) }
  }

  /// On the copy, and only where something can be seen.
  private func placesLeft(for held: HeldText) -> [LastLook.Place] {
    (left[held.original]?.found ?? []).map { place in
      var place = place
      place.areas = place.areas.map { $0.offsetBy(dx: -offset.x, dy: -offset.y) }
      return place
    }.filter { place in
      place.areas.allSatisfy { !seen.isBlank(in: $0.insetBy(dx: 0, dy: $0.height * 0.25)) }
    }
  }

  /// That they can be seen is looked at for themselves.
  private func signatures(for held: HeldText) -> [CGRect] {
    (left[held.original]?.signatures ?? [])
      .map { $0.offsetBy(dx: -offset.x, dy: -offset.y) }
  }

  /// For the most part. Where handwriting begins and ends is seen differently each time.
  private func isPart(of name: CGRect, _ word: CGRect) -> Bool {
    let part = name.intersection(word)
    return !part.isNull && part.width * part.height > word.width * word.height * 0.6
      && !black.contains { $0.intersects(word) } && !seen.isBlank(in: word)
  }

  /// Whoever reads a picture doesn't put a word exactly where the file has it, but near enough to
  /// tell it from the ones beside it.
  private func isAt(_ place: [CGRect], _ word: CGRect) -> Bool {
    guard !black.contains(where: { $0.intersects(word) }),
      !seen.isBlank(in: word.insetBy(dx: 0, dy: word.height * 0.25))
    else { return false }
    return place.contains { area in
      // Less than half way to the next line.
      abs(word.midY - area.midY) < area.height * 0.35
        && (area.height * 0.3...area.height * 2).contains(word.height)
        && word.minX > area.minX - area.height && word.maxX < area.maxX + area.height
    }
  }

  private var placedWords: (said: HeldText.Said, areas: [CGRect]) {
    var (said, areas) = (HeldText.Said(), [CGRect]())
    for part in HeldText.Said.parts(of: text) {
      said.add(part)
      guard said.words.count > areas.count else { continue }
      let range = NSRange(part.source.startIndex..<part.source.endIndex, in: text)
      areas.append(uncropped.selection(for: range)?.bounds(for: uncropped) ?? .null)
    }
    return (said, areas)
  }

  /// Compares how dark the page is here and there. It is meant for a page that was swapped, left
  /// empty or lost a part, and not for small differences: colours can shift a little in a copy.
  private var looksLikeThePage: Bool {
    let scale = min(1.5, (4_000_000 / max(size.width * size.height, 1)).squareRoot())
    guard
      let copy = seen.smaller(scale),
      let wanted = Rendering(
        size: size, scale: scale,
        drawing: { context in
          context.translateBy(x: -offset.x, y: -offset.y)
          page.draw(in: context)
        })
    else { return false }
    let side = max(9, max(size.width, size.height) / 120)
    let (here, there) = (copy.darkness(side: side), wanted.darkness(side: side))
    guard here.count == there.count else { return false }
    let inked = zip(here, there).filter { max($0, $1) > 12 }
    let different = inked.filter { abs($0 - $1) > max(32, max($0, $1) * 0.35) }
    // A right copy differs in next to none of them. Two pages of the same kind of print differ in
    // about a tenth, and in fewer the thinner their letters are drawn, as they are in the app.
    return Double(different.count) <= max(Double(inked.count) * 0.06, 2)
  }

  /// Whether a signature or an answer is on the copy, in its colour and its place. True for all
  /// other marks, and for what was covered afterwards, black or white.
  private func isSeen(_ mark: Mark) -> Bool {
    guard mark.isSignature || mark.answer != nil else { return true }
    let visible = isPictures ? CGRect(origin: .zero, size: size) : shown
    let area = mark.frame.insetBy(dx: -2, dy: -2).offsetBy(dx: -offset.x, dy: -offset.y)
      .intersection(visible)
    // Off the part of the page that others see.
    guard !area.isNull, !area.isEmpty else { return false }
    guard let alone = part(area, drawing: { mark.draw(in: $0) }) else { return false }
    // White lies on what was there before it, and black on everything.
    let white = page.marks.drop { $0.id != mark.id }.filter(\.isWhiteOut).map {
      $0.frame.offsetBy(dx: -offset.x, dy: -offset.y)
    }
    // Something drawn over it later may hide a part of it.
    return seen.share(ofInkIn: alone, at: area.origin, except: black + white).map { $0 >= 0.5 } ?? true
  }

  /// `area` of the copy, drawn from something else and with pixels in the same places.
  private func part(_ area: CGRect, drawing: (CGContext) -> Void) -> Rendering? {
    // Begins on a whole pixel, or every edge would be off by a part of one.
    let corner = CGPoint(
      x: (area.minX * seen.scale).rounded() / seen.scale,
      y: (area.minY * seen.scale).rounded() / seen.scale)
    return Rendering(size: area.size, scale: seen.scale) { context in
      context.translateBy(x: -corner.x - offset.x, y: -corner.y - offset.y)
      drawing(context)
    }
  }

  // MARK: What to say about it

  func describe(_ report: inout CopyReport, blanks: [LastLook.Blank], held: [HeldText]) {
    if text.contains(where: { $0.isLetter || $0.isNumber }) {
      report.searchablePages.append(number)
    }
    if page.marks.contains(where: { $0.isSignature && isInked($0) }) {
      report.signedPages.append(number)
    }
    report.blackAreas += black.count
    // Where they can be seen, whether or not whoever read the picture could read them. And wherever
    // they were read: anywhere else they would have stopped the copy.
    let left = held.map { (held: $0, places: placesLeft(for: $0)) }
    let told = left.flatMap(\.places).withoutPartsOfOthers
    for (held, places) in left
    where !places.isEmpty || held.isFound(among: said) || stamps.contains(where: held.isFound) {
      let here = told.filter { $0.text == held.original }
      // It is only a part of something that is said there as a whole.
      if !places.isEmpty, here.isEmpty { continue }
      let part = here.allSatisfy { !$0.isWhole } ? here.first?.said : nil
      let words = CopyReport.Words(page: number, text: held.original, part: part)
      if !report.alsoWritten.contains(words) { report.alsoWritten.append(words) }
    }
    if !isPictures {
      if content.texts.contains(where: \.isInvisible) {
        report.pagesWithInvisibleText.append(number)
      }
      let unseen = unseenWords
      if !unseen.isEmpty {
        report.unseenText.append(
          CopyReport.Words(page: number, text: unseen.joined(separator: " ")))
      }
    }
    report.blanksLeft += blanks.filter(isLeft)
  }

  /// Slanted and pale words are often not read in a picture, and the app knows what it has put there.
  private var stampedWords: [HeldText.Said] {
    page.stamped.compactMap { mark in
      let area = mark.frame.offsetBy(dx: -offset.x, dy: -offset.y)
      guard !black.contains(where: { $0.contains(area) }) else { return nil }
      return mark.stampedText.map { HeldText.Said($0) }
    }
  }

  /// Words that are in the text of the page where nothing can be seen: covered by a flat shape, as
  /// white as the paper, invisible, or cropped off. A row of underscores is no word: it is a line to write on, whose ink
  /// lies under the middle where this looks.
  private var unseenWords: [String] {
    let all = text as NSString
    var found: [String] = []
    // Where letters are is slow to ask for each word of a long document, so first it looks for
    // lines with a gap that is wider than a space.
    let lines =
      uncropped.selection(for: NSRange(location: 0, length: all.length))?
      .selectionsByLine() ?? []
    for line in lines where line.numberOfTextRanges(on: uncropped) > 0 {
      let area = line.bounds(for: uncropped)
      let middle = area.insetBy(dx: 0, dy: area.height * 0.3)
      if shown.contains(middle), seen.widestGap(in: middle) < area.height * 0.8 { continue }
      for index in 0..<line.numberOfTextRanges(on: uncropped) {
        all.enumerateSubstrings(
          in: line.range(at: index, on: uncropped), options: [.byWords, .substringNotRequired]
        ) { [uncropped, seen, shown] _, range, _, _ in
          let letters = all.substring(with: range)
          guard letters.contains(where: { $0.isLetter || $0.isNumber }),
            let word = uncropped.selection(for: range)?.bounds(for: uncropped)
          else { return }
          let middle = word.insetBy(dx: 0, dy: word.height * 0.25)
          if !shown.intersects(middle) || seen.isBlank(in: middle) {
            found.append(letters)
          }
        }
      }
    }
    return found
  }

  private func isInked(_ mark: Mark) -> Bool {
    let area = mark.frame.offsetBy(dx: -offset.x, dy: -offset.y)
    guard let alone = part(area, drawing: { mark.draw(in: $0) }) else { return false }
    return (seen.share(ofInkIn: alone, at: area.origin, except: black) ?? 0) >= 0.5
  }

  /// A blank is left if the copy shows there what the page shows without any marks.
  private func isLeft(_ blank: LastLook.Blank) -> Bool {
    let area = blank.area.offsetBy(dx: -offset.x, dy: -offset.y)
      .intersection(CGRect(origin: .zero, size: size))
    guard !area.isNull, !area.isEmpty,
      let empty = part(area, drawing: { page.drawSheet(in: $0) })
    else { return false }
    // A single full stop is about one square point.
    return seen.difference(from: empty, at: area.origin) < 1
  }
}

extension CGRect {
  fileprivate func isNear(_ other: CGRect) -> Bool {
    abs(minX - other.minX) < 0.5 && abs(minY - other.minY) < 0.5 && abs(maxX - other.maxX) < 0.5
      && abs(maxY - other.maxY) < 0.5
  }
}
