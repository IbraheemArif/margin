import AppKit
import CoreText
import MarginCore
import MarginUI

// Changing the words that are printed on a page: the old ones go, and the same words can be typed on in their place.

/// What was done to make printed words editable, to take it back if nobody changes them.
struct Rewriting {
  let text: Mark.ID
  let cover: Mark.ID
  let before: String
  /// What was in hand, to go on with it.
  let tool: TrayTool?
}

extension DocumentModel {
  /// Whether the words that are selected can be changed: some on one page, which lie upright, with nothing covered on
  /// their lines.
  var canRewrite: Bool {
    let parts = selectedLetters
    guard parts.count == 1, let (page, letters) = parts.first, let text = texts.text(on: page),
      Self.openLines(touching: letters, of: text, on: page) != nil
    else { return false }
    return text.areas(of: letters, except: page.blackAreas).allSatisfy { $0.width >= $0.height * 0.5 }
  }

  /// The whole lines that some letters stand on, or nil if a word on any of them is covered. What was to be gone would be
  /// typed on the page again.
  private static func openLines(
    touching letters: Range<Int>, of text: PrintedText, on page: Page
  ) -> [Range<Int>]? {
    let (lines, covered) = (text.lines(touching: letters), page.blackAreas)
    return lines.allSatisfy { text.visible($0, except: covered) == [$0] } ? lines : nil
  }

  /// Takes whole lines, because the rest of a line could never make room for longer words.
  func rewriteSelectedWords() {
    guard canRewrite else { return }
    withSelectedWords { [weak self] parts in
      if let (page, text, letters) = parts.first { self?.rewrite(letters, of: text, on: page) }
    }
  }

  func rewrite(_ letters: Range<Int>, of text: PrintedText, on page: Page) {
    // Something may have been covered while the words were read.
    guard let page = self.page(page.id), let lines = Self.openLines(touching: letters, of: text, on: page) else {
      return
    }
    let areas = lines.compactMap { text.areas(of: $0).first }
    guard let first = areas.first, areas.count == lines.count else { return }
    let whole = areas.reduce(CGRect.null) { $0.union($1) }
    let style = texts.words(on: page).style(in: whole.insetBy(dx: -1, dy: -1))
    // Lines of one paragraph flow on, and others stay under one another.
    let words = lines.enumerated().map { index, line -> String in
      let written = text.text(of: line)
      guard index + 1 < lines.count else { return written }
      return written + (text.isBroken(between: line, and: lines[index + 1]) ? "\n" : " ")
    }.joined()
    guard words.contains(where: { !$0.isWhitespace }) else { return }

    let size = style?.size ?? max(first.height * 0.82, 6)
    let look = style?.look
    var note = TextNote(
      words, topLeft: CGPoint(x: first.minX, y: first.maxY), width: whole.width + 3, size: size, look: look)
    if areas.count > 1 { note.pitch = (areas[0].midY - areas[areas.count - 1].midY) / CGFloat(areas.count - 1) }
    var mark = Mark(.text(note), ink: .black)
    // The first line stands exactly where the old one stood.
    let font = Lettering.font(ofSize: size, look)
    let (ascent, descent) = (CTFontGetAscent(font), CTFontGetDescent(font))
    let foot = first.minY + first.height * descent / max(ascent + descent, 1)
    if let set = note.letterPlaces.areas(of: 0..<1).first {
      mark = mark.moved(by: first.minX - set.minX, foot - (set.minY + descent))
    }
    if lines.count == 1, let one = mark.note { mark.kind = .text(one.growing(on: page.size)) }

    let cover = Mark.whiteOut(whole.insetBy(dx: -1, dy: -0.5), paper: page.paperColour(around: whole))
    let gesture = Packet.Gesture()
    let isDone = change { packet in
      try packet.add(cover, to: page.id, during: gesture)
      try packet.add(mark, to: page.id, during: gesture)
    }
    guard isDone else { return }
    let before = tool
    tool = .text
    editText(mark.id)
    rewriting = Rewriting(text: mark.id, cover: cover.id, before: words, tool: before)
  }

  /// Nobody changed anything, so the printed words are there again as if nothing had been done.
  func endRewriting() {
    guard let rewriting else { return }
    self.rewriting = nil
    tool = rewriting.tool
    let page = packet.page(with: rewriting.text)
    if page?[rewriting.text]?.note?.text == rewriting.before { undo() }
  }
}
