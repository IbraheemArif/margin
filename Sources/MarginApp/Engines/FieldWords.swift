import CoreGraphics
import Foundation
import MarginCore
import PDFKit
import os

/// Words that were put on a page in another program: in its fields, or typed over the print. They can be seen and are
/// in a copy like everything else, but a PDF doesn't count them to the text of the page.
enum FieldWords {
  private static let kinds: Set = ["Widget", "FreeText", "Stamp"]
  private static let most = 2_000

  private struct Field {
    let area: CGRect
    let text: String
  }

  /// What was read last. Find asks for every page with every letter that is typed.
  private struct Known: Sendable {
    let look: Page.Look
    weak let file: SourceFile?
    let words: [PageWord]
  }
  private static let known = OSAllocatedUnfairLock(initialState: [Page.ID: Known]())
  private static let mostKnown = 800

  static func on(_ page: Page) -> [PageWord] {
    guard let file = page.source?.file else { return [] }
    if let known = known.withLock({ $0[page.id] }), known.look == page.look, known.file === file { return known.words }
    let words = read(page)
    known.withLock { known in
      if known.count >= mostKnown { known = [:] }
      known[page.id] = Known(look: page.look, file: file, words: words)
    }
    return words
  }

  private static func read(_ page: Page) -> [PageWord] {
    let fields = fields(on: page)
    guard !fields.isEmpty else { return [] }
    let (words, printed) = (drawnWords(on: page), printedWords(on: page))
    var found: [PageWord] = []
    var line = 100_000
    for field in fields {
      let inside = words.filter { word in
        field.area.contains(CGPoint(x: word.area.midX, y: word.area.midY))
          && !printed.contains { $0.text == word.text && $0.area.insetBy(dx: -2, dy: -2).intersects(word.area) }
          && !found.contains { $0.area == word.area }
      }
      // Letters of some fonts can't be read from a drawing. Then all of the field is meant.
      let whole =
        field.text.isEmpty ? inside : joined(inside, to: field.text) ?? [PageWord(field.text, in: field.area, line: 0)]
      for group in Dictionary(grouping: whole, by: \.line).sorted(by: { $0.key < $1.key }) {
        found += group.value.map { word in
          var word = word
          (word.line, word.isInField) = (line, true)
          return word
        }
        line += 1
      }
    }
    // A field can lie beside its page. Nobody can read it there or cover it, and no copy has it.
    let sheet = CGRect(origin: .zero, size: page.size)
    return found.filter { page.shows($0.area) && sheet.intersects($0.area) }.withSource(isInField: true)
  }

  /// The words as the field has them. In a narrow one a word can be broken, and is drawn in several pieces. Nil if
  /// something else is drawn than the field says.
  private static func joined(_ pieces: [PageWord], to text: String) -> [PageWord]? {
    var rest = pieces[...]
    var words: [PageWord] = []
    for word in text.split(separator: " ") {
      guard var whole = rest.popFirst() else { return nil }
      while whole.text != word {
        guard word.hasPrefix(whole.text), let next = rest.popFirst() else { return nil }
        whole.text += next.text
        whole.area = whole.area.union(next.area)
        whole.letters = whole.letters.map { $0.union(next.letters ?? .null) } ?? next.letters
      }
      words.append(whole)
    }
    return words
  }

  private static func fields(on page: Page) -> [Field] {
    guard let (file, index) = page.source else { return [] }
    return file.withPage(index) { content in
      content.annotations.prefix(most).compactMap { note -> Field? in
        let kind = (note.type ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let flags = (note.value(forAnnotationKey: .flags) as? NSNumber)?.intValue ?? 0
        // Invisible, hidden and not for viewing.
        guard kinds.contains(kind), note.shouldDisplay, flags & (1 | 2 | 32) == 0 else { return nil }
        let said = kind == "Widget" ? note.widgetFieldType == .button ? nil : note.widgetStringValue : note.contents
        let text = (said ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard kind == "Stamp" || !text.isEmpty else { return nil }
        let area = page.withEnds(note.bounds.standardized.applying(page.fromFile))
        guard !area.isEmpty, [area.minX, area.minY, area.maxX, area.maxY].allSatisfy(\.isFinite) else { return nil }
        // What a stamp has to say about itself isn't what is written on it.
        return Field(area: area, text: kind == "Stamp" ? "" : String(text.prefix(2_000)))
      }
    } ?? []
  }

  private static func printedWords(on page: Page) -> [PageWord] {
    guard let (file, index) = page.source else { return [] }
    return file.withPage(index) { words(of: $0, page.fromFile) } ?? []
  }

  /// All words of the page as it is drawn, with those in its fields among them.
  private static func drawnWords(on page: Page) -> [PageWord] {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: page.size)
    guard let consumer = CGDataConsumer(data: data), let drawing = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return [] }
    drawing.beginPDFPage(nil)
    let isDrawn = page.drawSheet(in: drawing)
    drawing.endPDFPage()
    drawing.closePDF()
    guard isDrawn, let drawn = PDFDocument(data: data as Data)?.page(at: 0) else { return [] }
    return words(of: drawn, .identity)
  }

  private static func words(of content: PDFPage, _ place: CGAffineTransform) -> [PageWord] {
    let text = (content.string ?? "") as NSString
    var (boxes, line, last): ([(letters: NSRange, box: CGRect, line: Int)], Int, CGRect?) = ([], 0, nil)
    for range in PDFKitReader.words(in: text) {
      guard let box = content.selection(for: range)?.bounds(for: content), !box.isEmpty else { continue }
      if let last, box.midY > last.maxY || box.midY < last.minY || box.minX < last.minX { line += 1 }
      last = box
      boxes.append((range, box, line))
    }
    var letters = LetterShapes(content, saying: text, boxes)
    return boxes.map { range, box, line in
      let measured = letters.measure(range, in: box)
      var word = PageWord(text.substring(with: range), in: measured.box.applying(place), line: line)
      word.letters = measured.letters?.applying(place)
      return word
    }
  }
}
