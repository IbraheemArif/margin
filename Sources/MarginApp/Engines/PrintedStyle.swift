import AppKit
import MarginCore
import PDFKit

/// How a word is printed, so that what is typed beside it can look the same.
public struct PrintedStyle: Equatable, Sendable {
  /// The PostScript name of a font on this Mac: the one of the file, or the nearest to it.
  public var font: String
  /// The same without bold and italic.
  public var regular: String
  public var size: CGFloat
  public var colour: PaperColour

  /// Like the print itself.
  var look: PrintLook { PrintLook(font: font, colour: colour) }
  /// Like it, but not bold or slanted, for words of one's own.
  var regularLook: PrintLook { PrintLook(font: regular, colour: colour) }

  /// For words that were read from a picture: nobody knows their font, and a plain one fits best on most papers.
  static func guessed(height: CGFloat) -> PrintedStyle {
    PrintedStyle(
      font: "Helvetica", regular: "Helvetica", size: (min(max(height * 0.82, 8), 14) * 2).rounded() / 2,
      colour: PaperColour(red: 24, green: 24, blue: 26))
  }
}

/// Finds out how the letters of a page look.
struct PrintedStyles {
  private let text: NSAttributedString?
  /// It failed with this file so often that nobody asks any more.
  let areGivenUp: Bool
  private let others: String
  private var known: [NSFont: (font: String, regular: String)] = [:]

  /// A file that PDFKit fails on this often will make it fail for ever.
  private static let mostFailures = 8

  /// The last thing to ask a page for, because nothing may be asked of it once PDFKit has failed. Then every word has the
  /// font that the file names for most of its text, and a size that goes by how tall the word is.
  ///
  /// It fails every time for letters in a colour from a list (`/Indexed`), and now and then when the Mac's table of
  /// fonts is changed by another thread at that moment. A lock of our own wouldn't help with that, because AppKit and
  /// SwiftUI make fonts all the time and wouldn't wait for it.
  ///
  /// - Parameter read: Something else only in the tests.
  init(_ lent: LentPage, read: (PDFPage) -> NSAttributedString?) {
    others = Self.standIn(for: Self.names(in: lent.page))
    areGivenUp = lent.earlierFailures >= Self.mostFailures
    text = areGivenUp ? nil : lent.attempt(read) ?? nil
  }

  var areKnown: Bool { text != nil }

  /// - Parameters:
  ///   - place: In the text of the page, in UTF-16 units.
  ///   - height: Of the word there.
  mutating func style(at place: Int, height: CGFloat) -> PrintedStyle? {
    guard let text else {
      var guess = PrintedStyle.guessed(height: height)
      (guess.font, guess.regular) = (others, others)
      return guess
    }
    guard text.length > place else { return nil }
    let attributes = text.attributes(at: place, effectiveRange: nil)
    guard let font = attributes[.font] as? NSFont, (4...200).contains(font.pointSize) else { return nil }
    let names = known[font] ?? resolve(font)
    known[font] = names
    let colour = (attributes[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)
    func byte(_ part: CGFloat?) -> UInt8 { UInt8((min(max(part ?? 0, 0), 1) * 255).rounded()) }
    return PrintedStyle(
      font: names.font, regular: names.regular, size: font.pointSize,
      colour: PaperColour(
        red: byte(colour?.redComponent), green: byte(colour?.greenComponent), blue: byte(colour?.blueComponent)))
  }

  /// The fonts of all letters, from the first one on. Empty if PDFKit couldn't say how they look.
  var fonts: [OwnHeights.Run] {
    var fonts: [OwnHeights.Run] = []
    text?.enumerateAttribute(.font, in: NSRange(location: 0, length: text?.length ?? 0)) { font, letters, _ in
      guard let font = font as? NSFont, font.pointSize > 0 else { return }
      fonts.append((letters, font.fontName, font.pointSize))
    }
    return fonts
  }

  private func resolve(_ font: NSFont) -> (font: String, regular: String) {
    // PDFKit says Helvetica for every font it doesn't find.
    let name = font.fontName == "Helvetica" ? others : font.fontName
    guard Lettering.isInstalled(name) else { return (others, others) }
    let real = CTFontCreateWithName(name as CFString, 12, nil)
    let plain = CTFontCreateCopyWithSymbolicTraits(real, 0, nil, [], [.traitBold, .traitItalic]) ?? real
    return (name, CTFontCopyPostScriptName(plain) as String)
  }

  /// What the file calls its fonts, and whether they have serifs or all letters are as wide as each other.
  private static func names(in page: PDFPage) -> [(name: String, flags: Int)] {
    var resources: CGPDFDictionaryRef?
    var fonts: CGPDFDictionaryRef?
    guard let page = page.pageRef?.dictionary, CGPDFDictionaryGetDictionary(page, "Resources", &resources),
      let resources, CGPDFDictionaryGetDictionary(resources, "Font", &fonts), let fonts
    else { return [] }
    var found: [(String, Int)] = []
    withUnsafeMutablePointer(to: &found) { found in
      CGPDFDictionaryApplyBlock(
        fonts,
        { _, object, info in
          var font: CGPDFDictionaryRef?
          var name: UnsafePointer<CChar>?
          guard let found = info?.assumingMemoryBound(to: [(String, Int)].self), found.pointee.count < 64,
            CGPDFObjectGetValue(object, .dictionary, &font), let font, CGPDFDictionaryGetName(font, "BaseFont", &name),
            let name
          else { return true }
          var descriptor: CGPDFDictionaryRef?
          var flags: CGPDFInteger = 0
          if CGPDFDictionaryGetDictionary(font, "FontDescriptor", &descriptor), let descriptor {
            CGPDFDictionaryGetInteger(descriptor, "Flags", &flags)
          }
          found.pointee.append((String(String(cString: name).prefix(120)), flags))
          return true
        }, found)
    }
    return found.map { name, flags in
      // A part of a font has six letters and a plus before its name.
      let plus = name.firstIndex(of: "+").map(name.index(after:))
      return (plus.map { String(name[$0...]) } ?? name, flags)
    }
  }

  /// For a font that PDFKit doesn't know: the one the file names, if this Mac has it, or else the one nearest to it.
  private static func standIn(for fonts: [(name: String, flags: Int)]) -> String {
    let isPlain = { (name: String) in
      !["bold", "italic", "oblique", "black", "heavy"].contains { name.lowercased().contains($0) }
    }
    let all = fonts.filter { isPlain($0.name) } + fonts.filter { !isPlain($0.name) }
    if all.isEmpty || all.contains(where: { $0.name.hasPrefix("Helvetica") }) { return "Helvetica" }
    if all.contains(where: { $0.name.hasPrefix("Arial") }) { return "ArialMT" }
    if let there = all.first(where: { isPlain($0.name) && Lettering.isInstalled($0.name) }) { return there.name }
    guard let first = all.first else { return "Helvetica" }
    let name = first.name.lowercased()
    func has(_ parts: String...) -> Bool { parts.contains { name.contains($0) } }
    if first.flags & 1 != 0 || has("cour", "mono", "typewriter", "consol") { return "CourierNewPSMT" }
    if has("sans", "gothic", "grotesk", "frutiger", "univers", "myriad", "calibri", "verdana") { return "Helvetica" }
    if first.flags & 2 != 0
      || has("times", "serif", "roman", "garamond", "minion", "book", "palat", "cambria", "caslon")
    {
      return "TimesNewRomanPSMT"
    }
    return "Helvetica"
  }
}

extension [PageWord] {
  /// The look most words of a page have.
  var usualStyle: PrintedStyle? {
    var letters: [String: Int] = [:]
    for word in self { if let style = word.style { letters[style.regular, default: 0] += word.text.count } }
    guard let font = letters.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { return nil }
    let same = compactMap { word in word.style.flatMap { $0.regular == font ? ($0, word.text.count) : nil } }
      .sorted { $0.0.size < $1.0.size }
    var left = same.reduce(0) { $0 + $1.1 } / 2
    let middle = same.first { _, count in
      left -= count
      return left <= 0
    }
    return (middle ?? same.last)?.0
  }

  /// The word nearest to a place whose look is known: on the same line, or above and below it. Nil if none is near.
  func word(near point: CGPoint) -> PageWord? {
    let near = filter { $0.style != nil }.map { word -> (word: PageWord, distance: CGFloat) in
      let across = Swift.max(word.area.minX - point.x, point.x - word.area.maxX, 0)
      let along = Swift.max(word.area.minY - point.y, point.y - word.area.maxY, 0)
      // What stands on the same line counts more than what is only near.
      return (word, along * 2.5 + across * 0.6)
    }.min { $0.distance < $1.distance }
    return near.flatMap { $0.distance < 260 ? $0.word : nil }
  }

  /// How many lines of about the same size stand close under one another where some words are, these among them, up to three.
  /// More make no difference: that is a paragraph or a column of a table, and no title.
  func linesAlike(at area: CGRect, size: CGFloat) -> Int {
    let column = filter { $0.style != nil && $0.area.minX < area.maxX && $0.area.maxX > area.minX }
    func isAlike(_ word: PageWord) -> Bool { abs((word.style?.size ?? 0) - size) < size * 0.05 }
    var count = 1
    for way: CGFloat in [1, -1] {
      var here = area
      while count < 3 {
        // How far the next line is, from edge to edge. Lines can touch each other.
        let next = column.filter { ($0.area.midY - here.midY) * way > size * 0.5 }
          .min { abs($0.area.midY - here.midY) < abs($1.area.midY - here.midY) }
        guard let next, isAlike(next), abs(next.area.midY - here.midY) < size * 3.2 else { break }
        here = next.area
        count += 1
      }
    }
    return count
  }

  /// The look of the words in an area, such as one that was whited out.
  func style(in area: CGRect) -> PrintedStyle? {
    filter { $0.style != nil && area.contains(CGPoint(x: $0.area.midX, y: $0.area.midY)) }
      .max { $0.text.count < $1.text.count }?.style
  }

  /// The same if a word goes on far beyond the area. A file can have the last word of one cell and the first sign of the
  /// next one without a space between them, and then the middle of that word lies between the two.
  func style(touching area: CGRect) -> PrintedStyle? {
    let area = area.insetBy(dx: 0, dy: area.height * 0.3)
    return first { $0.style != nil && $0.area.intersects(area) }?.style
  }
}

extension FormBlank {
  /// Answers look like the form: its font, its ink, and about as large as what is printed. Small print is meant for
  /// reading, and nobody writes that small.
  mutating func take(_ style: PrintedStyle?) {
    guard let style else { return }
    let isDark = Int(style.colour.red) + Int(style.colour.green) + Int(style.colour.blue) < 330
    look = PrintLook(font: style.regular, colour: isDark ? style.colour : PaperColour(red: 20, green: 20, blue: 22))
    // In large print the answers are large as well, as far as there is room for them.
    size = min(max((style.size * 2).rounded() / 2, 9), 16)
  }
}
