import AppKit
import MarginCore
import MarginUI

// What the pointer and the keys do on the desk.

extension DeskController {
  // MARK: Where it is

  func point(_ event: NSEvent) -> DeskPoint? {
    let place = view.convert(event.locationInWindow, from: nil)
    guard let index = layout.nearestPage(to: place.y) else { return nil }
    let sheet = layout.sheets[index]
    return DeskPoint(
      page: model.packet.pages[index], point: sheet.onPage(place), desk: place,
      scale: sheet.scale.width, time: event.timestamp, flags: event.modifierFlags)
  }

  // MARK: Pressing, dragging, letting go

  private func isMeant(_ event: NSEvent) -> Bool {
    guard let frame = view.window?.contentView?.superview else { return true }
    return frame.hitTest(event.locationInWindow)?.isDescendant(of: view) == true
  }

  /// Whether a press here does no more than put the caret in a blank.
  func onlyPutsCaret(_ event: NSEvent) -> Bool {
    guard isMeant(event), model.sheet == nil, model.tool == .fill || model.tool == nil,
      let point = point(event), let blank = blank(at: point)
    else { return false }
    return blank.kind == .line || blank.kind == .block || blank.kind == .comb
  }

  func pointerDown(_ event: NSEvent) {
    // A press that a view over the desk had no use for is passed on, and may end up here. It was
    // never meant for the page.
    guard isMeant(event) else { return }
    breakOff()
    if view.window?.firstResponder !== view { view.window?.makeFirstResponder(view) }
    // Someone who typed here may have been in a field of the bar meanwhile.
    typing.lostFocus()
    guard let point = point(event), let sheet = sheet(of: point.page.id) else { return }
    if point.isOnPage { works(on: point.page.id) }
    if event.clickCount == 2, beginEditing(at: point) { return }
    gesture = begin(at: point, sheet, clicks: event.clickCount)
  }

  private func begin(at point: DeskPoint, _ sheet: DeskLayout.Sheet, clicks: Int)
    -> (any PointerGesture)?
  {
    if let several = beginWithSeveral(at: point, sheet) { return several }
    // A tool that is used lets go of the words. Without one, they may be extended.
    if model.tool != nil, model.wordSelection != nil { model.select(words: nil) }
    if let (page, mark) = model.selected, page.id == point.page.id {
      if let handle = mark.handle(at: point.point, within: point.near(9)) {
        return ResizeGesture(self, mark, handle, at: point, sheet)
      }
      if mark.frame.insetBy(dx: -point.near(4), dy: -point.near(4)).contains(point.point) {
        return MoveGesture(self, model.looseMarks, at: point, sheet)
      }
    }
    if let blank = blank(at: point), model.tool == .fill || model.tool == nil,
      blank.kind != .signature
    {
      return ClickGesture(at: point) { [weak self] in self?.click(blank, at: point) }
    }
    switch model.tool {
    case .draw:
      guard point.isOnPage else { break }
      switch model.options.draw.shape {
      case .highlighter:
        return HighlightGesture(self, at: point, sheet) ?? InkGesture(self, at: point, sheet)
      case .pen: return InkGesture(self, at: point, sheet)
      case .arrow, .box, .circle: return ShapeGesture(self, at: point, sheet)
      }
    case .blackOut:
      guard point.isOnPage else { break }
      return CoverGesture(self, at: point, sheet, words: model.texts.words(on: point.page))
    case .text, .fill, .sign:
      return ClickGesture(at: point) { [weak self] in self?.use(at: point) }
    case nil:
      if let mark = point.page.mark(at: point.point, within: point.near(6)) {
        model.select(mark.id)
        return MoveGesture(self, model.looseMarks, at: point, sheet)
      }
      if point.isOnPage, let words = SelectGesture(self, at: point, clicks: clicks) { return words }
    }
    return ClickGesture(at: point) { [weak self] in self?.click(at: point) }
  }

  /// With Command, a click picks one mark after another. Then any of them moves all.
  private func beginWithSeveral(at point: DeskPoint, _ sheet: DeskLayout.Sheet)
    -> (any PointerGesture)?
  {
    let isPicking = point.flags.contains(.command)
    guard isPicking || model.selectedMarks.count > 1,
      let mark = point.page.mark(at: point.point, within: point.near(6)), mark.answer == nil
    else {
      // A click that just missed one doesn't let go of the others.
      return isPicking && !model.selectedMarks.isEmpty ? ClickGesture(at: point) {} : nil
    }
    if isPicking { model.pick(mark.id) }
    guard model.selectedMarks.contains(mark.id) else {
      return isPicking ? ClickGesture(at: point) {} : nil
    }
    return MoveGesture(self, model.looseMarks, at: point, sheet) { [weak self] in
      if !isPicking { self?.model.select(mark.id) }
    }
  }

  func pointerDragged(_ event: NSEvent) {
    guard let gesture, let point = point(event) else { return }
    if gesture.scrollsAlong, view.autoscroll(with: event) { userScrolls() }
    gesture.move(to: point)
    overlay.update(self)
  }

  func pointerUp(_ event: NSEvent) {
    guard let gesture else { return }
    self.gesture = nil
    if let point = point(event) { gesture.end(at: point) } else { gesture.cancel() }
    overlay.update(self)
  }

  // MARK: Clicking

  /// A click that no tool has a use for: it takes hold of a mark, or lets go of everything.
  func click(at point: DeskPoint) {
    if let mark = point.page.mark(at: point.point, within: point.near(6)), mark.answer == nil {
      model.select(mark.id)
    } else {
      model.endTyping()
      model.select(nil)
    }
  }

  private func use(at point: DeskPoint) {
    let mark = point.page.mark(at: point.point, within: point.near(6))
    switch model.tool {
    case .text:
      if let mark, case .text = mark.kind {
        model.editText(mark.id)
        typing.placeCaret(at: point.point)
      } else if point.isOnPage {
        model.beginText(at: point.point, on: point.page)
      }
    case .fill:
      if let mark, mark.answer == nil { return model.select(mark.id) }
      guard point.isOnPage else { return click(at: point) }
      if model.activeBlank != nil { model.endTyping() }
      if let blank = blank(at: point), blank.kind == .signature {
        model.sign(.blank(BlankPlace(page: point.page.id, blank: blank.id)))
      } else {
        model.addBlank(at: point.point, on: point.page)
      }
    case .sign:
      if let mark { return model.select(mark.id) }
      guard point.isOnPage else { return click(at: point) }
      if let blank = signatureLine(at: point) {
        model.sign(.blank(BlankPlace(page: point.page.id, blank: blank.id)))
      } else {
        model.sign(.point(point.point, page: point.page.id))
      }
    case .draw, .blackOut, nil: click(at: point)
    }
  }

  private func click(_ blank: FormBlank, at point: DeskPoint) {
    let place = BlankPlace(page: point.page.id, blank: blank.id)
    model.goToBlank(place)
    if blank.kind == .tick { model.toggleTick(place) } else { typing.placeCaret(at: point.point) }
  }

  /// Edits text that was double-clicked, whatever tool is in hand.
  private func beginEditing(at point: DeskPoint) -> Bool {
    guard let mark = point.page.mark(at: point.point, within: point.near(4)),
      case .text = mark.kind
    else { return false }
    model.editText(mark.id)
    typing.placeCaret(at: point.point)
    return true
  }

  func blank(at point: DeskPoint) -> FormBlank? {
    model.blanks(on: point.page.id).first { blank in
      // Small boxes are easier to hit than they are large.
      let room = blank.kind == .tick ? max(point.near(5), 3) : point.near(2)
      return blank.area.insetBy(dx: -room, dy: -room).contains(point.point)
    }
  }

  /// People click near a line, and often above it.
  private func signatureLine(at point: DeskPoint) -> FormBlank? {
    model.blanks(on: point.page.id).first {
      $0.kind == .signature && $0.area.insetBy(dx: -8, dy: -14).contains(point.point)
    }
  }

  // MARK: The cursor

  /// The pointer has a tool's shape only over the paper. Over what lies on it, it becomes an arrow
  /// once, and after that it belongs to whatever is there.
  func pointerMoved(_ event: NSEvent) {
    guard model.sheet == nil, isMeant(event) else { return pointerLeft() }
    isPointedAt = true
    cursor(for: event).set()
  }

  func pointerLeft() {
    guard isPointedAt else { return }
    isPointedAt = false
    NSCursor.arrow.set()
  }

  func cursor(for event: NSEvent) -> NSCursor {
    guard let point = point(event) else { return .arrow }
    if let (page, mark) = model.selected, page.id == point.page.id {
      if mark.handle(at: point.point, within: point.near(9)) != nil { return .crosshair }
      if mark.frame.contains(point.point) { return .openHand }
    }
    guard point.isOnPage else { return .arrow }
    if let blank = blank(at: point), model.tool == .fill || model.tool == nil,
      blank.kind != .signature
    {
      return blank.kind == .tick ? .pointingHand : .iBeam
    }
    switch model.tool {
    case .draw:
      return model.options.draw.shape == .highlighter && !point.flags.contains(.option)
        && isOverWord(point) ? .iBeam : .crosshair
    case .text: return .iBeam
    case .blackOut:
      let words = model.texts.words(on: point.page)
      let snaps = model.options.blackOut == .words
      return snaps && WordRange.word(at: point.point, in: words, within: 4) != nil
        ? .iBeam : .crosshair
    case .sign: return signatureLine(at: point) == nil ? .crosshair : .pointingHand
    case .fill: return .crosshair
    case nil:
      if point.page.mark(at: point.point, within: point.near(6)) != nil { return .openHand }
      return isOverWord(point) ? .iBeam : .arrow
    }
  }

  private func isOverWord(_ point: DeskPoint) -> Bool {
    // As wide as the space between two words, so that the pointer doesn't change at each.
    model.texts.text(on: point.page)?
      .word(at: point.point, within: 3, except: point.page.blackAreas) != nil
  }

  // MARK: Words

  /// Reads the words on the pages that can be seen before they are needed.
  func prepareWords() {
    guard model.worksWithWords else { return }
    for id in pageLayers.keys { if let page = model.page(id) { model.texts.read(page) } }
  }

  // MARK: Keys

  /// Escape is for a drag before it is for anything else, wherever the keyboard is. Everything goes
  /// back to how it was, and the rest of the drag does nothing. Returns false if there is none.
  func callOffDrag() -> Bool {
    if callOffSizeDrag() { return true }
    guard let gesture else { return false }
    gesture.cancel()
    self.gesture = nil
    overlay.update(self)
    return true
  }

  func escape() {
    if callOffDrag() { return }
    if model.typing != nil || model.activeBlank != nil {
      model.endTyping()
    } else if !model.selectedMarks.isEmpty || model.wordSelection != nil
      || !model.selectedPages.isEmpty
    {
      model.select(nil)
      model.select(pages: [])
    } else if model.tool != nil {
      model.choose(nil)
    } else {
      onLastEscape()
    }
  }

  /// Returns false for keys that mean nothing here.
  func keyDown(_ event: NSEvent) -> Bool {
    guard model.sheet == nil else { return false }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard flags.isDisjoint(with: [.command, .control]), let key = event.specialKey else {
      return flags.isEmpty && event.charactersIgnoringModifiers == " " && press()
        || flags.isSubset(of: .shift) && event.charactersIgnoringModifiers == " "
          && page(down: flags.isEmpty)
        || event.keyCode == 53
          && {
            escape(); return true
          }()
    }
    switch key {
    case .tab: goOn()
    case .backTab: goOn(backwards: true)
    case .carriageReturn, .enter, .newline: return press()
    case .delete, .deleteForward, .backspace: return delete()
    case .leftArrow, .rightArrow, .upArrow, .downArrow: arrow(key, event)
    case .pageUp: _ = page(down: false)
    case .pageDown: _ = page(down: true)
    case .home: step(down: -layout.size.height)
    case .end: step(down: layout.size.height)
    default: return false
    }
    return true
  }

  /// Return or the space bar, on whatever was reached with the keyboard.
  private func press() -> Bool {
    if let place = model.activeBlank, let blank = model.blank(at: place) {
      switch blank.kind {
      case .tick: model.toggleTick(place)
      case .signature: model.sign(.blank(place))
      case .line, .block, .comb: return false
      }
      return true
    }
    if let mark = model.selected?.mark, case .text = mark.kind {
      model.editText(mark.id)
      return true
    }
    return false
  }

  /// Takes away what is selected, or the tick in a box. A blank stays.
  private func delete() -> Bool {
    if !model.selectedMarks.isEmpty {
      model.deleteSelected()
    } else if let place = model.activeBlank {
      if model.blank(at: place)?.kind == .tick, model.answer(in: place) != nil {
        model.toggleTick(place)
      }
    } else {
      return false
    }
    return true
  }

  private func arrow(_ key: NSEvent.SpecialKey, _ event: NSEvent) {
    let way: CGSize =
      switch key {
      case .leftArrow: CGSize(width: -1, height: 0)
      case .rightArrow: CGSize(width: 1, height: 0)
      case .upArrow: CGSize(width: 0, height: 1)
      default: CGSize(width: 0, height: -1)
      }
    guard !model.selectedMarks.isEmpty else {
      if event.modifierFlags.contains(.shift), extendSelection(key, event.modifierFlags) { return }
      return step(across: way.width * 56, down: -way.height * 56)
    }
    // Many small steps after one another are one thing to undo.
    let goesOn = nudging.map { event.timestamp - $0.at < 0.7 } ?? false
    let gesture = goesOn ? nudging?.gesture : nil
    let current = gesture ?? Packet.Gesture()
    nudging = (current, event.timestamp)
    let size: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
    if goesOn, let total = nudged {
      nudged = CGSize(
        width: total.width + way.width * size, height: total.height + way.height * size)
    } else {
      nudged = CGSize(width: way.width * size, height: way.height * size)
    }
    // A gesture counts from where the mark was when it began.
    model.nudge(nudged ?? .zero, during: current)
    overlay.update(self)
  }

  private func page(down: Bool) -> Bool {
    step(down: (down ? 1 : -1) * (viewport.height - 80))
    return true
  }

  // MARK: The menu under the pointer

  package func menu(for event: NSEvent) -> NSMenu? {
    guard let point = point(event) else { return nil }
    if point.isOnPage { works(on: point.page.id) }
    if let mark = point.page.mark(at: point.point, within: point.near(6)), mark.answer == nil {
      if !model.selectedMarks.contains(mark.id) { model.select(mark.id) }
    } else {
      selectWord(under: point)
    }
    let menu = DeskMenu.menu(for: model, at: point)
    if model.hasSelectedWords { addWordItems(to: menu) }
    if let blank = blank(at: point), model.selectedMarks.isEmpty {
      let place = BlankPlace(page: point.page.id, blank: blank.id)
      if model.isEmpty(blank, at: place) { DeskMenu.addBlankItem(for: place, to: menu, model) }
    }
    return menu
  }
}
