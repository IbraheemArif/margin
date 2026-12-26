import AppKit
import CoreText
import MarginCore
import MarginUI

// Changing the words that are printed on a page: the old ones go, and the same words can be typed on in their place.

/// What was done to make printed words editable, to take it back if nobody changes them.
struct Rewriting {
  /// The words as they were printed, typed in their place.
  let printed: Mark
  let cover: Mark.ID
  /// What was in hand, to go on with it.
  let tool: HandTool?

  /// Whether a text still is what was printed: the same words, and they look the same. Where it lies says nothing, because
  /// the page can have been turned or cropped meanwhile.
  func isAsPrinted(_ mark: Mark) -> Bool {
    guard let note = mark.note, let before = printed.note else { return false }
    func font(_ note: TextNote) -> CTFont { Lettering.font(ofSize: note.size, note.look) }
    return note.text == before.text && CFEqual(font(note), font(before)) && note.look?.colour == before.look?.colour
      && mark.ink == printed.ink && note.alignment == before.alignment && note.ground == before.ground
  }
}

/// What a press with Edit text finds on a page.
enum PrintToEdit: Equatable {
  /// The letters of a line, up to where something else begins on it, and where they are.
  case line(Range<Int>, CGRect)
  /// There is something, and it can't be changed.
  case blocked(Reason)

  enum Reason { case covered, upright }
}

extension DocumentModel {
  // MARK: The line under the pointer

  /// What is printed at a point: a line, or in a table only the cell. Nil where nothing is printed, or while the page is still
  /// being read.
  func printToEdit(at point: CGPoint, on page: Page) -> PrintToEdit? {
    // Between two words or a little beside the line is near enough.
    guard let text = texts.text(on: page), let word = text.word(at: point, within: 12, except: []),
      let line = text.pieces(touching: word).first, let area = text.area(ofPiece: line),
      area.insetBy(dx: -4, dy: -2).contains(point),
      text.text(of: line, except: []).contains(where: { !$0.isWhitespace })
    else { return nil }
    guard Self.openPieces(touching: word, of: text, on: page) != nil else { return .blocked(.covered) }
    guard text.areas(of: word, except: []).allSatisfy({ $0.width >= $0.height * 0.5 }) else {
      return .blocked(.upright)
    }
    return .line(line, area)
  }

  /// Makes the line at a point editable, or says why it can't be changed. Returns whether it can be typed in now.
  @discardableResult
  func rewrite(at point: CGPoint, on id: Page.ID) -> Bool {
    // What was typed until now may have brought back the print that it lay on.
    endTyping()
    guard let page = page(id), let found = printToEdit(at: point, on: page) else {
      select(nil)
      return false
    }
    switch found {
    case .line(let letters, _):
      guard let text = texts.text(on: page) else { return false }
      select(nil)
      unsay(Self.cannotEdit)
      rewrite(letters, of: text, on: page)
      return rewriting != nil
    case .blocked(let reason):
      sayWhyNot(reason)
      return false
    }
  }

  private func sayWhyNot(_ reason: PrintToEdit.Reason) {
    let words = Words.current.remarks
    let saying =
      switch reason {
      case .covered: words.isCovered
      case .upright: words.isUpright
      }
    say(saying.title, saying.detail, id: Self.cannotEdit)
  }
  private static let cannotEdit = "cannotEdit"

  /// Edit text was picked up while words were selected.
  func editSelectedWords() {
    if canRewrite { return rewriteSelectedWords() }
    if let (page, letters) = selectedLetters.first,
      let area = texts.text(on: page)?.areas(of: letters, except: []).first,
      case .blocked(let reason) = printToEdit(at: CGPoint(x: area.midX, y: area.midY), on: page)
    {
      sayWhyNot(reason)
    }
    wordSelection = nil
  }

  // MARK: The words that are selected

  /// Whether the words that are selected can be changed: some on one page, which lie level, with nothing covered beside
  /// them. Those of two cells beside each other can't, because one text would close the gap between them.
  var canRewrite: Bool {
    let parts = selectedLetters
    guard parts.count == 1, let (page, letters) = parts.first, let text = texts.text(on: page),
      Self.openPieces(touching: letters, of: text, on: page) != nil, text.canBeOne(around: letters)
    else { return false }
    return text.areas(of: letters, except: page.blackAreas).allSatisfy { $0.width >= $0.height * 0.5 }
  }

  /// The whole lines that some letters stand on, in a table only the cells, or nil if a word of any of them is covered. What
  /// was to be gone would be typed on the page again.
  private static func openPieces(
    touching letters: Range<Int>, of text: PrintedText, on page: Page
  ) -> [Range<Int>]? {
    let (pieces, covered) = (text.pieces(touching: letters), page.blackAreas)
    return pieces.allSatisfy { text.visible($0, except: covered) == [$0] } ? pieces : nil
  }

  /// Takes all that belongs together, because the rest of a sentence could never make room for longer words.
  func rewriteSelectedWords() {
    guard canRewrite else { return }
    withSelectedWords { [weak self] parts in
      if let (page, text, letters) = parts.first { self?.rewrite(letters, of: text, on: page) }
    }
  }

  func rewrite(_ letters: Range<Int>, of text: PrintedText, on page: Page) {
    // Something may have been covered while the words were read.
    guard let page = self.page(page.id), let lines = Self.openPieces(touching: letters, of: text, on: page),
      text.canBeOne(around: letters)
    else { return }
    let areas = lines.compactMap(text.area(ofPiece:))
    guard let first = areas.first, areas.count == lines.count else { return }
    let whole = areas.reduce(CGRect.null) { $0.union($1) }
    let printed = texts.words(on: page)
    let style = printed.style(in: whole.insetBy(dx: -1, dy: -1)) ?? printed.style(touching: whole)
    // Lines of one paragraph flow on, and others stay under one another.
    let words = lines.enumerated().map { index, line -> String in
      let written = text.written(line)
      guard index + 1 < lines.count else { return written }
      // Where other cells stand between them, each is a line of its own.
      let isNext = lines[index + 1].lowerBound == line.upperBound + 1
      return written + (!isNext || text.isBroken(between: line, and: lines[index + 1]) ? "\n" : " ")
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
    // Edit text stays in hand, for the next line.
    if tool != .editText { tool = .text }
    editText(mark.id)
    rewriting = Rewriting(printed: mark, cover: cover.id, tool: before)
  }

  /// Whether the text says and looks what was printed there, however it came to that.
  private func isAsPrinted(_ rewriting: Rewriting) -> Bool {
    packet.page(with: rewriting.printed.id)?[rewriting.printed.id].map(rewriting.isAsPrinted) == true
  }

  /// If nobody changed anything, the printed words are there again as if nothing had been done. That goes for all steps in
  /// which they were typed, because Undo would bring back a part of them otherwise. Redo still brings back what was undone.
  func endRewriting() {
    guard let rewriting else { return }
    self.rewriting = nil
    tool = rewriting.tool
    if isAsPrinted(rewriting) { change { $0.forget(marks: [rewriting.cover, rewriting.printed.id]) } }
  }

  /// Undo went back to before the words could be changed, and nothing is left to type in. What was typed before can be done
  /// again, and the words as they were printed are no step by themselves. As long as the white is there the typing goes on,
  /// also if every word was deleted.
  func endUndoneRewriting() {
    guard let rewriting, typing?.mark == rewriting.printed.id, packet.canRedo,
      packet.page(with: rewriting.cover) == nil
    else { return }
    change { packet in
      packet.redo()
      packet.forget(marks: [rewriting.cover, rewriting.printed.id])
    }
    endTyping()
  }

  /// Pages are about to leave while somebody types. Print that nobody has changed goes as it is, and not covered and typed
  /// anew.
  func endUnchangedRewriting() {
    if let rewriting, typing?.mark == rewriting.printed.id, isAsPrinted(rewriting) { endTyping() }
  }
}
