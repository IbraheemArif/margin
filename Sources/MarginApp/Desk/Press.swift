import AppKit
import MarginCore
import MarginUI

/// What a press on the paper means, if it turns out to be a click and if it turns out to be a drag.
///
/// This is the table "The hand" in docs/BEHAVIOUR.md. Whatever is in hand, it is decided here and
/// nowhere else, and the pointer and the menu under it ask the same question. So they can't promise
/// something that then doesn't happen.
struct Press: Equatable {
  enum Click: Equatable {
    case nothing
    case letGo
    case pick(Mark.ID)
    /// With Command: one more, or one less.
    case pickAnother(Mark.ID)
    case edit(Mark.ID)
    /// Begins a text.
    case write
    case fill(BlankPlace)
    /// Ticks a box, or takes the tick away.
    case tick(BlankPlace)
    case makeBlank
    case sign(SignPlace)
    /// Begins a note beside this place, or goes on with the one beside a highlight.
    case note
    case remark(Mark.ID)
    /// Makes a printed line editable, or says why it can't be.
    case rewrite
    case follow(PageLink)
    /// One of the saved things goes here.
    case putDown
    /// Something private that was found is covered, or left as it is.
    case spare(Int)
    /// Opens the page numbers or the watermark to change them.
    case labels(PageLabels.Kind)
    /// It is the shortest drag: a dot, or the word under the pointer. So it can be seen as soon as
    /// the button is down.
    case asDrag

    /// Whether it leaves something where it was, or takes a tick away. The second press of a double
    /// click never does: the first one was about what was there.
    fileprivate var putsSomethingDown: Bool {
      switch self {
      case .write, .tick, .makeBlank, .sign, .note, .rewrite: true
      case .nothing, .remark, .letGo, .pick, .pickAnother, .edit, .fill, .follow, .putDown, .spare, .labels, .asDrag:
        false
      }
    }
  }

  enum Drag: Equatable {
    case nothing
    /// A click that slipped. It counts where it began.
    case asClick
    case resize(Mark.ID, Mark.Handle)
    case move(Mark.ID)
    case selectWords(clicks: Int)
    /// Goes into a blank and selects what is written there.
    case selectLetters(BlankPlace)
    case ink, highlight, shape, cover
    /// Of the frame round what is kept of a page.
    case crop
  }

  var click: Click
  var drag: Drag
}

extension DeskController {
  func press(at point: DeskPoint, clicks: Int = 1) -> Press {
    if model.carried != nil { return Press(click: point.isOnPage ? .putDown : .letGo, drag: .asClick) }
    if model.cropping != nil { return Press(click: .nothing, drag: .crop) }
    if let hiding = model.hiding {
      let index = hiding.index(at: point.point, on: point.page.id)
      return Press(click: index.map(Press.Click.spare) ?? .nothing, drag: .nothing)
    }
    if let (handle, mark) = grip(at: point) {
      return Press(click: .nothing, drag: .resize(mark.id, handle))
    }
    if point.flags.contains(.command), let press = pressWithCommand(at: point) { return press }
    let hand = Under(point, of: self, clicks: clicks)
    var click = click(on: hand)
    let drag = drag(from: hand)
    // A second press that is meant comes later, and counts as a first one.
    if clicks > 1, click.putsSomethingDown { click = .nothing }
    // Inside a mark that is taken along nothing new can begin. A click there only lets go.
    if click == .asDrag, case .move = drag { return Press(click: .letGo, drag: drag) }
    return Press(click: click, drag: drag)
  }

  /// With Command, a click picks one mark after another. Then any of them moves all.
  private func pressWithCommand(at point: DeskPoint) -> Press? {
    if let mark = point.page.mark(at: point.point, within: point.near(6), where: \.isLoose) {
      return Press(
        click: .pickAnother(mark.id), drag: mark.canBeMoved ? .move(mark.id) : .nothing)
    }
    // A click that just missed one doesn't let go of the others.
    return model.selectedMarks.isEmpty ? nil : Press(click: .nothing, drag: .nothing)
  }

  // MARK: Clicks

  private func click(on hand: Under) -> Press.Click {
    if let text = hand.mark, text.isText, model.tool == .text || model.tool == .editText || hand.clicks == 2 {
      return .edit(text.id)
    }
    if hand.isWords { return .asDrag }
    switch model.tool {
    case nil, .fill:
      if let mark = hand.mark { return .pick(mark.id) }
      if let blank = hand.blank { return click(on: blank, hand) }
      if let mark = hand.nearMark { return .pick(mark.id) }
      if model.tool == nil, let kind = hand.page.label(at: hand.point.point, within: hand.point.near(4)) {
        return .labels(kind)
      }
      if hand.clicks == 1, !model.hasSelection, let link = model.links.link(at: hand.point.point, on: hand.page),
        model.leadsSomewhere(link, on: hand.page)
      {
        return .follow(link)
      }
      if let blank = hand.labelled { return click(on: blank, hand) }
      let isBare = hand.isOnPage && !model.hasSelection && !hand.isOnWord
      return model.tool == .fill && isBare ? .makeBlank : .letGo

    case .sign:
      if let mark = hand.mark { return .pick(mark.id) }
      if let line = signatureLine(at: hand.point) { return click(on: line, hand) }
      if let mark = hand.nearMark, !mark.isHighlighter { return .pick(mark.id) }
      let isBare = hand.isOnPage && !model.hasSelection && hand.answer == nil
      return isBare ? .sign(.point(hand.point.point, page: hand.page.id)) : .letGo

    case .text:
      if let mark = hand.mark, mark.isSolid { return .pick(mark.id) }
      if let mark = hand.nearMark, mark.isText { return .edit(mark.id) }
      if let place = filledBlank(at: hand) { return .fill(place) }
      return hand.isOnPage && !model.hasSelection ? .write : .letGo

    case .draw:
      let isMarked = hand.nearMark?.isHighlighter == true
      switch model.inHand.draw.shape {
      case .pen where hand.mark == nil: return hand.isOnPage ? .asDrag : .letGo
      case .highlighter where hand.mark == nil && hand.takesWord && !isMarked: return .asDrag
      default: return pickOnce(hand)
      }

    case .blackOut: return hand.mark == nil && hand.takesWord ? .asDrag : pickOnce(hand)

    case .note:
      // The second press of a double click lets the note be that the first one has begun.
      guard hand.clicks == 1 else { return .nothing }
      if let mark = hand.nearMark, mark.highlight != nil || mark.remark != nil { return .remark(mark.id) }
      // While one is written, a click only ends it.
      return hand.isOnPage && model.remark == nil && !model.hasSelection ? .note : .letGo

    case .editText:
      if let mark = hand.mark, !mark.isBlackout { return .pick(mark.id) }
      if let place = filledBlank(at: hand) { return .fill(place) }
      return model.printToEdit(at: hand.point.point, on: hand.page) == nil ? .letGo : .rewrite
    }
  }

  /// The blank that the words under the pointer were filled in. A tick has none to go into.
  private func filledBlank(at hand: Under) -> BlankPlace? {
    guard let blank = hand.answer?.answer?.blank else { return nil }
    let place = BlankPlace(page: hand.page.id, blank: blank)
    return model.blank(at: place).flatMap { $0.kind == .tick ? nil : place }
  }

  /// The second press of a double click lets be what the first one made.
  private func pickOnce(_ hand: Under) -> Press.Click {
    guard hand.clicks == 1 else { return .nothing }
    return (hand.mark ?? hand.nearMark).map { .pick($0.id) } ?? .letGo
  }

  private func click(on blank: FormBlank, _ hand: Under) -> Press.Click {
    let place = BlankPlace(page: hand.page.id, blank: blank.id)
    switch blank.kind {
    case .line, .block, .comb: return .fill(place)
    case .tick: return .tick(place)
    // A line that is signed isn't signed again.
    case .signature:
      return model.signature(on: place).map { .pick($0.id) } ?? .sign(.blank(place))
    }
  }

  // MARK: Drags

  private func drag(from hand: Under) -> Press.Drag {
    if hand.isWords { return .selectWords(clicks: hand.clicks) }
    if let mark = hand.movable { return .move(mark.id) }
    switch model.tool {
    case nil, .fill:
      if let blank = hand.blank, case .fill(let place) = click(on: blank, hand),
        !hand.isOnWord || model.answer(in: place) != nil
      {
        return .selectLetters(place)
      }
      return hand.hasWords ? .selectWords(clicks: 1) : .nothing
    case .text, .editText: return .asClick
    case .note: return hand.startsHighlight ? .highlight : .asClick
    case .sign: return .nothing
    case .draw:
      guard hand.isBesidePage else { return .nothing }
      switch model.inHand.draw.shape {
      case .pen: return .ink
      case .highlighter: return hand.startsHighlight ? .highlight : .ink
      case .arrow, .box, .circle, .line, .star, .hexagon, .bubble: return .shape
      }
    case .blackOut: return hand.isBesidePage ? .cover : .nothing
    }
  }

  // MARK: What is there

  /// The dot of the selected mark under the pointer. Inside the mark there is none, so that one that
  /// is small can still be moved.
  private func grip(at point: DeskPoint) -> (Mark.Handle, Mark)? {
    guard let (page, mark) = model.selected, page.id == point.page.id,
      let sheet = sheet(of: page.id)
    else { return nil }
    if mark.hasFrame, sheet.onDesk(mark.frame).insetBy(dx: -1, dy: -1).contains(point.desk) {
      return nil
    }
    let dots = mark.dots(on: sheet).mapValues {
      hypot($0.x - point.desk.x, $0.y - point.desk.y)
    }
    // The ends of a short line leave its middle free.
    var reach: CGFloat = 9
    if !mark.hasFrame, !mark.isHighlighter, let a = mark.handles[.start], let b = mark.handles[.end] {
      reach = min(reach, hypot(a.x - b.x, a.y - b.y) * point.scale / 3)
    }
    return dots.filter { $0.value <= reach }.min { $0.value < $1.value }.map { ($0.key, mark) }
  }

  func blank(at point: DeskPoint) -> FormBlank? {
    let all = model.blanks(on: point.page.id).filter { blank in
      // Small boxes are easier to hit than they are large.
      let room = blank.kind == .tick ? max(point.near(5), 3) : point.near(2)
      return blank.area.insetBy(dx: -room, dy: -room).contains(point.point)
    }
    guard all.count > 1 else { return all.first }
    // Somebody can have made one over another. What is seen on top is meant.
    let answers = point.page.marks.compactMap(\.answer?.blank)
    let top = answers.last { id in all.contains { $0.id == id } }
    return all.first { $0.id == top } ?? all.first
  }

  /// With Sign in hand people click near a line, and often above it.
  private func signatureLine(at point: DeskPoint) -> FormBlank? {
    model.blanks(on: point.page.id).filter {
      $0.kind == .signature && $0.area.insetBy(dx: -8, dy: -14).contains(point.point)
    }.min { $0.area.distance(to: point.point) < $1.area.distance(to: point.point) }
  }
}

/// What lies under the pointer, from the top down: marks, then blanks, then words.
@MainActor
private struct Under {
  let point: DeskPoint
  let clicks: Int
  /// The mark right under the pointer. A highlight isn't one: what it lies on can be read through
  /// it, and used as well.
  let mark: Mark?
  let blank: FormBlank?
  /// With Fill in in hand: the blank whose printed words these are.
  let labelled: FormBlank?
  /// A mark that is near enough to be meant if nothing else is.
  let nearMark: Mark?
  /// The mark that a drag takes along.
  let movable: Mark?
  /// Right on a word that can be read, and not only in the white beside it.
  let isOnWord: Bool
  let hasWords: Bool
  /// A double click, or Shift and a click, on words.
  let isWords: Bool
  /// Black out or the highlighter would take the word here.
  let takesWord: Bool
  let startsHighlight: Bool
  let answer: Mark?

  var page: Page { point.page }
  var isOnPage: Bool { point.isOnPage }
  /// A drag may begin a little outside, for something that reaches to the edge of the paper.
  var isBesidePage: Bool {
    CGRect(origin: .zero, size: page.size).insetBy(dx: -point.near(24), dy: -point.near(24))
      .contains(point.point)
  }

  init(_ point: DeskPoint, of desk: DeskController, clicks: Int) {
    let (model, page, place) = (desk.model, point.page, point.point)
    self.point = point
    self.clicks = clicks
    let tool = model.tool
    // With a tool in hand, what is whited out is paper again, to write and draw on.
    func isMeant(_ mark: Mark) -> Bool { mark.isLoose && (tool == nil || !mark.isWhiteOut) }
    mark = page.mark(at: place, within: point.near(2)) { isMeant($0) && !$0.isHighlighter }
    blank = desk.blank(at: point)
    // While something is selected, a click only lets go of it, and Shift goes on selecting words.
    labelled =
      tool == .fill && clicks == 1 && mark == nil && blank == nil && !model.hasSelection
        && point.flags.isDisjoint(with: [.shift, .command])
      ? model.blank(labelledAt: place, on: page) : nil
    nearMark = page.mark(at: place, within: point.near(6), where: isMeant)
    answer = page.mark(at: place, within: 0) { !$0.isLoose }

    let text = model.texts.text(on: page)
    // As wide as the space between two words, so that the pointer doesn't change at each.
    let word = text?.word(at: place, within: 3, except: page.blackAreas)
    isOnWord = word.flatMap { word in text?.says(word) } ?? false
    hasWords = text?.isEmpty != true
    let isFree = point.flags.contains(.option)
    switch tool {
    case .draw:
      takesWord = word != nil && !isFree
      startsHighlight =
        !isFree && text?.wordToMark(at: place, except: page.blackAreas) != nil
    case .note:
      (takesWord, startsHighlight) = (false, text?.wordToMark(at: place, except: page.blackAreas) != nil)
    case .blackOut:
      takesWord =
        desk.coversWords(point)
        && (WordRange.word(at: place, in: model.texts.words(on: page), within: WordRange.near) != nil
          || page.isTyped(at: place, within: WordRange.near))
      startsHighlight = false
    case nil, .text, .fill, .sign, .editText: (takesWord, startsHighlight) = (false, false)
    }
    let readsWords = tool == nil || tool == .fill
    let extends = point.flags.contains(.shift) && model.wordSelection != nil
    isWords =
      readsWords && hasWords && point.isOnPage
      && (extends || clicks > 1 && isOnWord && mark == nil && blank == nil)

    let picked = page.layers.filter { model.selectedMarks.contains($0.id) && $0.canBeMoved }
    let room = point.near(4)
    let held = picked.last { $0.frame.insetBy(dx: -room, dy: -room).contains(place) }
    let onInk = picked.last { $0.distance(to: place) <= point.near(2) }
    let other: Mark? =
      switch tool {
      // These draw over what is there.
      case .draw, .blackOut, .note: nil
      case .text, .editText: mark.flatMap { $0.isSolid ? $0 : nil }
      case .sign: mark ?? nearMark.flatMap { $0.isHighlighter ? nil : $0 }
      case nil, .fill: mark ?? (blank == nil ? nearMark.flatMap { $0.canBeMoved ? $0 : nil } : nil)
      }
    movable = onInk ?? (mark == nil ? held ?? other : other ?? held)
  }
}

extension PrintedText {
  /// Whether some letters are a word, and not only a line of dots to write on. What they say stays here.
  fileprivate func says(_ letters: Range<Int>) -> Bool {
    text(of: letters, except: []).contains { $0.isLetter || $0.isNumber }
  }
}

// MARK: - The pointer

extension DeskController {
  /// What the pointer looks like, from what a press would do.
  func pointer(at point: DeskPoint) -> NSCursor {
    if typing.holds(point.desk) { return .iBeam }
    let press = press(at: point)
    switch press.drag {
    case .crop:
      guard let frame = model.cropping, let page = model.page(frame.page) else { return .arrow }
      let place = point.on(page)
      if let handle = frame.box.handle(at: place, within: point.near(12)) { return .resizing(handle, of: frame.box) }
      return frame.area.contains(place) ? .openHand : .crosshair
    case .resize(let id, let handle):
      return point.page[id].map { .resizing(handle, of: $0) } ?? .arrow
    // The cross of a tool is for the paper only.
    case .ink, .shape, .highlight, .cover:
      guard point.isOnPage else { return .arrow }
      return press.drag == .highlight || press.drag == .cover && press.click == .asDrag
        ? .iBeam : .crosshair
    case .nothing, .asClick, .move, .selectWords, .selectLetters: break
    }
    switch press.click {
    case .fill, .write: return .iBeam
    case .edit where model.tool == .text || model.tool == .editText: return .iBeam
    // Where a click only says why nothing can be changed, nothing is promised.
    case .rewrite: return lineToEdit(at: point) == nil ? .arrow : .iBeam
    case .tick, .sign(.blank), .follow, .spare, .remark, .labels: return .pointingHand
    case .sign(.point), .makeBlank, .putDown, .note: return .crosshair
    default: break
    }
    if case .move = press.drag { return .openHand }
    guard case .selectWords = press.drag else { return .arrow }
    return model.texts.text(on: point.page)?
      .word(at: point.point, within: 3, except: point.page.blackAreas) == nil ? .arrow : .iBeam
  }
}

extension DeskController {
  /// The printed line that a click here would make editable, on the desk.
  func lineToEdit(at point: DeskPoint) -> CGRect? {
    guard model.tool == .editText, !typing.holds(point.desk), press(at: point).click == .rewrite,
      case .line(_, let area) = model.printToEdit(at: point.point, on: point.page)
    else { return nil }
    return sheet(of: point.page.id)?.onDesk(area)
  }
}

extension NSCursor {
  /// For a dot of a selected mark, by the way it can be pulled.
  fileprivate static func resizing(_ handle: Mark.Handle, of mark: Mark) -> NSCursor {
    var side = (x: handle.side.x, y: handle.side.y)
    if let start = mark.handles[.start], let end = mark.handles[.end] {
      // Along the line, as far as there is a pointer for it.
      let (across, up) = (end.x - start.x, end.y - start.y)
      side = (
        x: abs(across) * 2 < abs(up) ? 0 : 1,
        y: abs(up) * 2 < abs(across) ? 0 : across * up < 0 ? -1 : 1
      )
    }
    if side.x == 0 { return .resizeUpDown }
    if side.y == 0 { return .resizeLeftRight }
    guard #available(macOS 15, *) else { return .resizeLeftRight }
    return .frameResize(
      position: side.x == side.y ? .topRight : .topLeft, directions: .all)
  }
}
