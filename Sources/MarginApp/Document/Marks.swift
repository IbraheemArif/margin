import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Marks that are on a page already: how they look, where they are, and whether they stay.

extension DocumentModel {
  /// The mark that is selected, if it is the only one.
  public var selectedMark: Mark.ID? { selectedMarks.count == 1 ? selectedMarks.first : nil }

  public var selected: (page: Page, mark: Mark)? {
    guard let id = selectedMark, let page = packet.page(with: id), let mark = page[id] else {
      return nil
    }
    return (page, mark)
  }

  // MARK: Style

  /// The marks that the options are about: the text being typed, or the ones that
  /// are selected, as far as they have a colour.
  var styledMarks: [Mark] {
    if typing?.target == .text { return [typedMark ?? draft].compactMap { $0 } }
    return pickedMarks.map(\.mark).filter(\.hasStyle)
  }

  /// What the options are for: what made the marks that are selected, or else what is in hand.
  public var styledTool: HandTool? {
    if typing?.target == .text { return .text }
    if let mark = styledMarks.first { return mark.isText ? .text : .draw }
    return tool
  }

  /// Whether the options are about letters, which can be bold or slanted.
  var writesLetters: Bool { styledTool == .text || styledTool == .fill }

  /// How the marks look that the options are about, and without any what the tools draw and write
  /// with. So they can never show something else than what is there.
  public var options: ToolOptions {
    var shown = inHand
    if styledTool == .fill {
      shown.text = answerOptions
      return shown
    }
    let marks = styledMarks
    guard let first = marks.first else {
      if styledTool == .text { shown.text = textToWrite }
      return shown
    }
    let colour = Self.common(marks.map { Swatch($0.ink) }) ?? nil
    if case .text(let note) = first.kind {
      shown.text = note.options(ink: colour, matches: matchesPrint(first))
    } else {
      shown.draw.colour = colour
      shown.draw.width = Self.common(marks.compactMap(\.lineWidth))
      shown.draw.isDashed = marks.allSatisfy { $0.dashes != nil }
      shown.draw.fill = TextOptions.Ground.allCases.first { $0.colour == first.fill } ?? .none
      shown.draw.shape = first.shape ?? (first.isHighlighter ? .highlighter : .pen)
    }
    return shown
  }

  private static func common<Value: Equatable>(_ values: [Value]) -> Value? {
    values.allSatisfy { $0 == values.first } ? values.first : nil
  }

  /// The options for drawing that do something. A mark doesn't become another one, and highlighted
  /// words are as high as their lines.
  public var shownOptions: Set<DrawOption> {
    let marks = styledMarks
    guard !marks.isEmpty else { return Set(DrawOption.allCases) }
    return marks.contains { $0.lineWidth != nil } ? [.width, .colour] : [.colour]
  }

  /// The colours that go with what is being drawn.
  public var swatches: [Swatch] {
    if styledTool == .fill { return Swatch.forAnswers }
    let marks = styledMarks
    let isLight = marks.map(\.isHighlighter)
    guard !marks.isEmpty else {
      let isInHand = tool == .draw && inHand.draw.shape == .highlighter
      return isInHand ? Swatch.forHighlighter : Swatch.standard
    }
    guard isLight.contains(true) else { return Swatch.standard }
    return Swatch.forHighlighter.filter { !isLight.contains(false) || Swatch.standard.contains($0) }
  }

  public func setOptions(_ new: ToolOptions) {
    let old = options
    guard new != old else { return }
    if styledTool == .fill { return setAnswerOptions(new.text, from: old.text) }
    let marks = styledMarks
    if marks.contains(where: { !hasRoom(for: $0, ofSize: new.text.size) }) {
      sayThereIsNoRoom(in: .text)
      return
    }
    // What was chosen is meant that way from then on, and the rest goes on matching the page.
    if marks.isEmpty || typing?.isNew == true {
      // Without the page to go by, the font is the one that the options say.
      if new.text.matches != old.text.matches { textIsOwn = new.text.matches ? [] : inHand.text.ownLook }
      textIsOwn.formUnion(new.text.choices(since: old.text))
    }
    // What is chosen for a new text is meant for the next one too.
    if marks.isEmpty || typing?.isNew == true { takeInHand(new, from: old) }
    if !marks.isEmpty { restyle(marks, from: old, to: new) }
    if typing?.target == .text { desk?.typedTextChanged() }
    desk?.handChanged()
  }

  /// What the tools draw and write with from now on.
  private func takeInHand(_ new: ToolOptions, from old: ToolOptions) {
    let (before, text) = (inHand.draw, inHand.text)
    inHand = new
    // While a text matches the page the options say how that is printed, which nobody has chosen.
    inHand.text = text.taking(new.text.choices(since: old.text), from: new.text)
    inHand.text.matches = new.text.matches
    let shape = new.draw.shape
    if shape.kind != before.shape.kind {
      // Each of the inks keeps its own colour and width.
      otherInks[before.shape.kind] = before
      inHand.draw = otherInks[shape.kind] ?? DrawOptions()
      inHand.draw.shape = shape
      if new.draw.width != old.draw.width { inHand.draw.width = new.draw.width }
      if new.draw.colour != old.draw.colour { inHand.draw.colour = new.draw.colour }
      if new.draw.isDashed != old.draw.isDashed { inHand.draw.isDashed = new.draw.isDashed }
      if new.draw.fill != old.draw.fill { inHand.draw.fill = new.draw.fill }
    }
    if tool == .draw, shape == .highlighter, before.shape != shape { useOnSelectedWords() }
  }

  /// The one that Shapes draws.
  var lastShape: DrawShape {
    inHand.draw.shape.kind == .shape ? inHand.draw.shape : otherInks[.shape]?.shape ?? .box
  }

  /// Picks up Draw with one of its shapes.
  public func choose(_ shape: DrawShape) {
    let old = inHand
    var new = old
    new.draw.shape = shape
    // First the shape. Words that are selected are marked only if it is the highlighter.
    takeInHand(new, from: old)
    choose(.draw)
  }

  private func restyle(_ marks: [Mark], from old: ToolOptions, to new: ToolOptions) {
    let colour = new.draw.colour != old.draw.colour ? new.draw.colour : nil
    let width = new.draw.width != old.draw.width ? new.draw.width : nil
    let isSize = new.text.size != old.text.size
    typingPace.rest()
    if typing?.target == .text, typedMark == nil, let mark = draft, let page = typing.flatMap({ page($0.page) }) {
      // It isn't on the page before it has a letter.
      draft = styled(mark, from: old.text, to: new.text, on: page)
      return
    }
    // Pressing a button again and again is one thing to undo, as typing a word is.
    let restyling = Restyling(
      marks: Set(marks.map(\.id)), isSize: isSize, isWidth: width != nil, text: new.text.choices(since: old.text),
      isFill: new.draw.fill != old.draw.fill,
      isDash: new.draw.isDashed != old.draw.isDashed)
    let goesOn = stylePace.gesture.map(packet.goesOn) ?? false
    if self.restyling != restyling || !goesOn { stylePace.rest() }
    self.restyling = restyling
    let gesture = stylePace.next()
    change { packet in
      for mark in marks {
        if mark.isText, let page = packet.page(with: mark.id) {
          let isColour = new.text.colour != old.text.colour && !isSize
          try packet.replace(
            styled(mark, from: old.text, to: new.text, on: page), named: isColour ? "Change Colour" : "Change Style",
            during: gesture)
        } else {
          try packet.restyle(
            mark: mark.id, ink: colour?.ink,
            width: mark.lineWidth == nil ? nil : width?.points(forHighlighter: mark.isHighlighter), during: gesture)
          try refill(mark.id, from: old.draw, to: new.draw, in: &packet, during: gesture)
        }
      }
    }
  }

  /// Dashes and fill, for marks that can have them.
  private func refill(
    _ id: Mark.ID, from old: DrawOptions, to new: DrawOptions, in packet: inout Packet, during gesture: Packet.Gesture
  ) throws {
    guard new.isDashed != old.isDashed || new.fill != old.fill, var mark = packet.page(with: id)?[id] else { return }
    if new.isDashed != old.isDashed { mark.isDashed = new.isDashed ? true : nil }
    if new.fill != old.fill, mark.closedPath != nil { mark.fill = new.fill.colour }
    if mark != packet.page(with: id)?[id] { try packet.replace(mark, named: "Change Style", during: gesture) }
  }

  /// Whether a text would still lie on its page. Smaller letters always may.
  private func hasRoom(for mark: Mark, ofSize size: Int) -> Bool {
    let size = CGFloat(size)
    guard let note = mark.note, size > note.size, let page = packet.page(with: mark.id) else {
      return true
    }
    return note.with(size: size, on: page.size).fits(on: page.size)
  }

  // MARK: Changing one

  public func add(_ mark: Mark, to page: Page.ID, during gesture: Packet.Gesture? = nil) {
    change { try $0.add(mark, to: page, during: gesture) }
  }

  /// A drawing becomes a clean shape.
  func tidy(_ mark: Mark) { change { try $0.tidy(mark) } }

  /// - Parameter page: Where they go, unless each stays on its own page.
  /// - Returns: How far they have gone, which is less if one of them reached the edge of the paper.
  @discardableResult
  public func move(
    _ marks: [Mark.ID], by distance: CGSize, to page: Page.ID? = nil,
    during gesture: Packet.Gesture
  ) -> CGSize {
    var gone = distance
    let before = said(under: marks)
    change { packet in
      gone = try packet.move(marks: marks, by: distance, to: page, during: gesture)
      try lookUnder(marks, in: &packet, during: gesture, before: before)
    }
    return gone
  }

  public func resize(
    _ mark: Mark.ID, _ handle: Mark.Handle, to point: CGPoint, keepingShape: Bool,
    during gesture: Packet.Gesture
  ) {
    let before = said(under: [mark])
    change { packet in
      try packet.resize(
        mark: mark, handle, to: point, keepingShape: keepingShape, during: gesture)
      try lookUnder([mark], in: &packet, during: gesture, before: before)
    }
  }

  /// Lays a highlight over other words.
  func relay(_ id: Mark.ID, over words: Highlight, during gesture: Packet.Gesture) {
    guard var mark = packet.page(with: id)?[id] else { return }
    mark.kind = .highlight(words)
    change { try $0.replace(mark, during: gesture) }
  }

  public func cancel(_ gesture: Packet.Gesture) { change(moves: true) { $0.cancel(gesture) } }

  /// Moves what is selected with the arrow keys, and says how far it has gone since `gesture` began.
  @discardableResult
  public func nudge(
    _ distance: CGSize, during gesture: Packet.Gesture = Packet.Gesture()
  ) -> CGSize {
    let marks = movableMarks
    guard !marks.isEmpty else { return .zero }
    let gone = move(marks, by: distance, during: gesture)
    if let (page, mark) = selected { desk?.reveal(page.id, mark.frame, isGentle: false) }
    return gone
  }

  /// The same for whoever may not see what is selected: the button in the row and the Delete key stay there while the
  /// paper is scrolled away. Nothing is taken away that nobody sees, so the first press only goes there. With several
  /// marks it is enough to see one of them, but every black area is shown before the words under it can be read again.
  func deleteSelectedInSight() { if !showWhatWouldGo() { deleteSelected() } }

  /// Goes to what is selected if that is out of sight. Returns false if there is nothing left to show.
  private func showWhatWouldGo() -> Bool {
    guard let desk else { return false }
    // Nobody sees the paper under all the pages.
    let wasCovered = gridIsOpen
    leaveGrid()
    let marks = pickedMarks
    let seen = wasCovered ? [] : marks.filter { desk.sees($0.page.id, $0.mark.frame) }.map(\.mark.id)
    seenBeforeDeleting.formUnion(seen)
    let next =
      marks.first { $0.mark.isBlackout && !seenBeforeDeleting.contains($0.mark.id) }
      ?? (seen.isEmpty ? marks.first : nil)
    guard let next else { return false }
    look(at: next.page.id, next.mark.frame)
    // In a window without any room for it nobody could ever delete it otherwise.
    return wasCovered || desk.isMoving || desk.sees(next.page.id, next.mark.frame)
  }

  public func deleteSelected() {
    let marks = selectedMarks
    guard !marks.isEmpty else { return }
    selectedMarks = []
    delete(Array(marks))
    desk?.handChanged()
  }

  func delete(_ marks: [Mark.ID]) { uncovering(marks) { change(moves: true) { $0.delete(marks: marks) } } }
}

/// What was changed about which marks.
struct Restyling: Equatable {
  let marks: Set<Mark.ID>
  let isSize, isWidth: Bool
  /// Bold and then a ground are two things to undo, and a size that is pressed several times is one.
  let text: Set<TextChoice>
  let isFill, isDash: Bool
}

extension DrawShape {
  /// What has a colour and a width of its own.
  enum Kind { case pen, highlighter, shape }

  var kind: Kind {
    switch self {
    case .pen: .pen
    case .highlighter: .highlighter
    case .arrow, .box, .circle, .line, .star, .hexagon, .bubble: .shape
    }
  }
}

extension DrawOptions {
  var ink: Mark.Ink { colour?.ink ?? .pencil }
  public var lineWidth: CGFloat {
    (width ?? .medium).points(forHighlighter: shape == .highlighter)
  }
}

extension LineWidth {
  /// A highlighter is as wide as a line of print, and everything else as a pen.
  func points(forHighlighter isHighlighter: Bool) -> CGFloat {
    guard isHighlighter else { return points }
    return switch self {
    case .thin: 9
    case .medium: 14
    case .thick: 20
    }
  }
}

extension Mark {
  var isText: Bool { if case .text = kind { true } else { false } }
  /// An answer belongs to its blank. Every other mark can be taken hold of.
  var isLoose: Bool { answer == nil }
  /// The words it is laid over, if it is a highlight and not a free stroke.
  var highlight: Highlight? { if case .highlight(let words) = kind { words } else { nil } }
  /// Highlighted words are marked where they stand. Every other mark can be put somewhere else.
  var canBeMoved: Bool { isLoose && highlight == nil }
  /// Takes up all of its area, so that nothing under it can be meant.
  var isSolid: Bool { isText || isSignature || isBlackout }
  var isHighlighter: Bool {
    switch kind {
    case .highlighter, .highlight: true
    default: false
    }
  }
  /// The tool that draws one like it, if it is a shape.
  var shape: DrawShape? {
    switch kind {
    case .line: .line
    case .arrow: .arrow
    case .box: .box
    case .circle: .circle
    case .figure(let figure): DrawShape(rawValue: figure.form.rawValue)
    default: nil
    }
  }

  /// Whether its colour can be changed. A white area has the colour of the paper that it lies on.
  var hasStyle: Bool { isText || !isSolid && isLoose && !isWhiteOut }

  /// The width in the options that comes nearest. Nil if it means nothing for this mark.
  var lineWidth: LineWidth? {
    guard hasStyle, !isText, highlight == nil else { return nil }
    if case .stamp = kind { return nil }
    func away(_ width: LineWidth) -> CGFloat {
      abs(width.points(forHighlighter: isHighlighter) - self.width)
    }
    return LineWidth.allCases.min { away($0) < away($1) }
  }
}
