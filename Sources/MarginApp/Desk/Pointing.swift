import AppKit
import MarginCore
import MarginUI

// What the pointer and the keys do on the desk.

extension DeskController {
  // MARK: Where it is

  func point(_ event: NSEvent) -> DeskPoint? {
    // While a hand leads the size, something else lies there than when the desk was laid out.
    point(event, larger: lead?.larger ?? 1, shift: lead?.shift ?? .zero)
  }

  /// The same as somebody sees it who looks at the paper on its way, for what follows the pointer meanwhile. A press ends
  /// that way first.
  func seenPoint(_ event: NSEvent) -> DeskPoint? {
    guard flight != nil else { return point(event) }
    let behind = behind
    return point(event, larger: 1 + behind.scale, shift: behind.shift)
  }

  private func point(_ event: NSEvent, larger: CGFloat, shift: CGVector) -> DeskPoint? {
    let seen = view.convert(event.locationInWindow, from: nil)
    let place = CGPoint(x: (seen.x - shift.dx) / larger, y: (seen.y - shift.dy) / larger)
    guard let index = layout.nearestPage(to: place) else { return nil }
    let sheet = layout.sheets[index]
    // When pages come or go while a hand leads, the desk is laid out once more with those from before. What has gone by
    // now, or lies elsewhere, can't be pointed at.
    guard model.packet.pages.indices.contains(index), model.packet.pages[index].id == sheet.id else { return nil }
    return DeskPoint(
      page: model.packet.pages[index], point: sheet.onPage(place), desk: place, layout: layout,
      scale: sheet.scale.width * larger, time: event.timestamp, flags: event.modifierFlags)
  }

  // MARK: Pressing, dragging, letting go

  /// Whether nothing lies over the desk here, such as the margin, a message or a sheet.
  private func isMeant(_ event: NSEvent) -> Bool {
    guard let frame = view.window?.contentView?.superview else { return true }
    return frame.hitTest(event.locationInWindow)?.isDescendant(of: view) == true
  }

  /// Whether a press here does no more than put the caret in a blank.
  func onlyPutsCaret(_ event: NSEvent) -> Bool {
    guard isMeant(event), model.sheet == nil, let point = point(event),
      case .fill = press(at: point).click
    else { return false }
    return true
  }

  func pointerDown(_ event: NSEvent) {
    // A press that a view over the desk had no use for is passed on, and may end up here. It was
    // never meant for the page.
    guard isMeant(event) else { return }
    // macOS gives all presses of a double or triple click to the view that had the first one. If that one has opened a
    // text, the others are about its letters.
    if event.clickCount > 1, model.typing?.target == .text,
      typing.holds(view.convert(event.locationInWindow, from: nil))
    {
      return pressLetters(event)
    }
    let point = takeHold(event)
    // The first half of a double click on words has ticked their box. It was meant to select the word.
    if event.clickCount == 2 { model.takeBackTickByWords() }
    model.boxPressedByWords = nil
    let press = point.map { self.press(at: $0, clicks: event.clickCount) }
    // The second press of a double click that does nothing leaves the keys in the text that the first one
    // has begun.
    if event.clickCount == 1 || press?.click != .nothing {
      if view.window?.firstResponder !== view { view.window?.makeFirstResponder(view) }
      // Someone who typed here may have been in a field of the bar meanwhile.
      typing.lostKeyboard()
    }
    guard let point, let press else { return }
    gesture =
      press.click == .asDrag ? begin(press.drag, at: point) : PressGesture(self, press, at: point)
    pullAtEdge()
  }

  /// A press inside the text that is being typed.
  func pressLetters(_ event: NSEvent) {
    guard let point = takeHold(event) else { return }
    gesture = LetterGesture(self, at: point, clicks: event.clickCount)
    pullAtEdge()
  }

  /// Where a press is that has just begun. Nothing moves by itself any more.
  private func takeHold(_ event: NSEvent) -> DeskPoint? {
    // A menu or another app may have taken the end of the last one.
    callOffGesture()
    breakOff()
    // What Find still looks for doesn't lead away from here any more.
    model.findStart = nil
    guard let point = point(event) else { return nil }
    if point.isOnPage { works(on: point.page.id) }
    (pointed, held) = (event, Held(event, marks: model.selectedMarks, words: model.wordSelection))
    return point
  }

  func begin(_ drag: Press.Drag, at start: DeskPoint) -> (any PointerGesture)? {
    switch drag {
    case .nothing, .asClick: return nil
    case .crop: return CropGesture(self, at: start)
    case .resize(let mark, let handle): return ResizeGesture(self, mark, handle, at: start)
    case .move(let mark):
      if !model.selectedMarks.contains(mark) {
        if start.flags.contains(.command) { model.pick(mark) } else { model.select(mark) }
      }
      show(.closedHand)
      return MoveGesture(self, model.movableMarks, at: start)
    case .selectWords(let clicks): return SelectGesture(self, at: start, clicks: clicks)
    case .selectLetters(let place):
      click(.fill(place), at: start)
      return LetterGesture(self, at: start, opened: true)
    case .ink, .highlight, .shape, .cover: break
    }
    // Something new begins, so nothing that is far away may be changed by the next key.
    model.select(nil)
    let start = start.keptOnPage
    return switch drag {
    case .highlight where model.tool == .note:
      HighlightGesture(self, at: start, ink: .yellow) { [model] in model.remark(on: [$0]) }
    case .highlight:
      HighlightGesture(self, at: start, ink: model.inHand.draw.ink) { [model, ink = model.inHand.draw.ink] in
        model.highlight([$0], ink)
      }
    case .shape: ShapeGesture(self, at: start)
    case .cover: CoverGesture(self, at: start)
    default: InkGesture(self, at: start)
    }
  }

  func pointerDragged(_ event: NSEvent) {
    held?.event = event
    followPointer()
  }

  func pointerUp(_ event: NSEvent) {
    guard isHeld else { return }
    held?.event = event
    followPointer()
    finishGesture()
    pointerMoved(event)
  }

  /// Lets go as if the button were up, for a command that comes in the middle of it and is about what is there then.
  /// The rest of the drag does nothing.
  func finishGesture() {
    guard let gesture else { return }
    self.gesture = nil
    held = nil
    edge.stop()
    gesture.end()
    overlay.update(self)
  }

  /// Escape is for a drag before it is for anything else, wherever the keyboard is. Returns false if
  /// there is none.
  @discardableResult
  func callOffDrag() -> Bool { callOffSizeDrag() || callOffGesture() }

  /// Whether something is being dragged or drawn.
  var isHeld: Bool { gesture != nil }

  /// Everything goes back to how it was before the button was pressed, also what was let go of then.
  /// The rest of the drag does nothing.
  @discardableResult
  func callOffGesture() -> Bool {
    guard let gesture else { return false }
    self.gesture = nil
    edge.stop()
    gesture.cancel()
    if let held { model.select(again: held.marks, held.words) }
    held = nil
    overlay.update(self)
    showPointer()
    return true
  }

  /// What is held stays under the pointer, also when the paper moves and the pointer doesn't.
  func followPointer() {
    guard let gesture, let event = held?.event, let point = point(event) else { return }
    gesture.move(to: point)
    overlay.update(self)
  }

  // MARK: Clicking

  func click(_ click: Press.Click, at point: DeskPoint) {
    switch click {
    case .nothing, .asDrag: break
    case .spare(let index): model.toggleHiding(at: index)
    case .putDown: if let id = model.carried { model.putDown(id, at: point.point, on: point.page) }
    case .letGo:
      model.putAwayCarried()
      model.endTyping()
      model.select(nil)
    case .pick(let mark): model.select(mark)
    case .pickAnother(let mark): model.pick(mark)
    case .edit(let mark):
      model.editText(mark)
      typing.placeCaret(at: point.point)
    case .write: model.beginText(at: point.point, on: point.page)
    case .fill(let place):
      // On its printed words nobody has pointed at a letter in it, so the caret comes after the last one.
      let isOnIt = blank(at: point) != nil || model.blank(at: place)?.area.contains(point.point) == true
      model.goToBlank(place, isInView: isOnIt)
      if isOnIt { typing.placeCaret(at: point.point) }
    case .tick(let place):
      let before = model.page(place.page)?.marks
      model.pressBox(place)
      // Only what really changed can be taken back.
      if blank(at: point) == nil, model.page(place.page)?.marks != before { model.boxPressedByWords = place }
    case .makeBlank:
      if model.activeBlank != nil { model.endTyping() }
      model.addBlank(at: point.point, on: point.page)
    case .sign(let place): model.sign(place)
    case .note: model.beginRemark(beside: point.point.y, on: point.page.id)
    case .remark(let mark): model.write(beside: mark)
    case .rewrite: if model.rewrite(at: point.point, on: point.page.id) { typing.placeCaret(at: point.point) }
    case .follow(let link): model.follow(link, on: point.page)
    case .labels(let kind): model.beginLabels(kind == .numbers ? .numbers : .watermark)
    }
  }

  // MARK: The pointer

  /// Over a button, a sheet or a message it is an arrow, once. What lies there may have a pointer of
  /// its own, and has it until the pointer is back on the desk.
  func pointerMoved(_ event: NSEvent) {
    guard gesture == nil else { return }
    guard model.sheet == nil, isMeant(event) else { return pointerLeft() }
    pointed = event
    showPointer()
    showLens()
  }

  func pointerLeft() {
    guard pointed != nil, gesture == nil else { return }
    pointed = nil
    light(nil)
    show(.arrow)
    overlay.showLine(nil)
    overlay.showInHand(self, at: nil)
    lens?.hide()
  }

  /// Another tool or another selection changes what a press would do where the pointer rests.
  func showPointer() {
    guard gesture == nil, let pointed else { return }
    let point = point(pointed)
    light(point.flatMap(blankOfWords))
    show(point.map(pointer(at:)) ?? .arrow)
    overlay.showLine(point.flatMap(lineToEdit))
    overlay.showInHand(self, at: point)
  }

  /// The blank that a click here means although the pointer is only on its printed words.
  private func blankOfWords(at point: DeskPoint) -> BlankPlace? {
    guard model.tool == .fill, !typing.holds(point.desk), blank(at: point) == nil else { return nil }
    switch press(at: point).click {
    case .fill(let place), .tick(let place): return place
    default: return nil
    }
  }

  /// It is lit as if the pointer were on its note.
  private func light(_ place: BlankPlace?) {
    guard model.pointedByWords != place else { return }
    let before = model.pointedByWords
    model.pointedByWords = place
    for page in Set([before, place].compactMap(\.self?.page)) { showBlanks(on: page) }
  }

  func show(_ pointer: NSCursor) {
    self.pointer = pointer
    if NSApplication.shared.isActive { pointer.set() }
  }

  // MARK: Words

  /// Reads the words on the pages that can be seen before they are needed.
  func prepareWords() {
    for page in pageLayers.keys.compactMap(model.page) {
      model.texts.read(page)
      model.links.read(page)
    }
  }

  // MARK: Keys

  func escape() {
    if callOffDrag() { return }
    if model.carried != nil { return model.thinkBetterOfCarried() }
    if lensIsOpen { return toggleLens() }
    if model.cropping != nil { return model.endCropping() }
    if model.hiding != nil { return model.endHiding() }
    if model.labels != nil { return model.labels = nil }
    if model.gridIsOpen { return model.escapeGrid() }
    if !model.chosenNotes.isEmpty { return model.chooseNoNotes() }
    if model.indexTab != nil { return model.openIndex(nil) }
    if model.typing != nil || model.activeBlank != nil {
      // From a walk it leads back to where one was.
      endComingClose(.whereItWas)
      model.endTyping()
    } else if !model.selectedMarks.isEmpty || model.wordSelection != nil
      || !model.selectedPages.isEmpty
    {
      model.select(nil)
      model.select(pages: [])
    } else if model.tool != nil {
      model.choose(nil)
    } else if model.find.isOpen {
      model.closeFind()
    } else if !model.differences.isEmpty {
      model.endComparing()
    } else {
      onLastEscape()
    }
  }

  /// Returns false for keys that mean nothing here.
  func keyDown(_ event: NSEvent) -> Bool {
    guard model.sheet == nil else { return false }
    if model.gridIsOpen {
      // Nobody sees the paper under all the pages.
      guard event.keyCode == 53 else { return false }
      escape()
      return true
    }
    if event.charactersIgnoringModifiers == PaperKey.lens,
      event.modifierFlags.isDisjoint(with: [.command, .control, .option])
    {
      toggleLens()
      return true
    }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard flags.isDisjoint(with: [.command, .control]), let key = event.specialKey else {
      return flags.isEmpty && event.charactersIgnoringModifiers == " " && press(event)
        || flags.isSubset(of: .shift) && event.charactersIgnoringModifiers == " "
          && page(down: flags.isEmpty)
        || event.keyCode == 53
          && {
            escape(); return true
          }()
    }
    switch key {
    case .tab: tab(backwards: false)
    case .backTab: tab(backwards: true)
    case .carriageReturn, .enter, .newline: return goOn()
    case .delete, .deleteForward, .backspace: return delete(isHeld: event.isARepeat)
    case .leftArrow, .rightArrow, .upArrow, .downArrow: arrow(key, event)
    case .pageUp: _ = page(down: false)
    case .pageDown: _ = page(down: true)
    case .home: step(down: -layout.size.height)
    case .end: step(down: layout.size.height)
    default: return false
    }
    return true
  }

  /// The space bar, on a box, a line to sign or a private place that was reached with the keyboard.
  private func press(_ event: NSEvent) -> Bool {
    if let index = model.hiding?.inHand {
      if !event.isARepeat {
        model.toggleHiding(at: index)
        accessibility.sayPlaceInHand()
      }
      return true
    }
    guard let place = model.activeBlank, let blank = model.blank(at: place) else { return false }
    // Held down it would tick the box and take the tick away again.
    guard !event.isARepeat else { return true }
    switch blank.kind {
    case .tick: model.toggleTick(place)
    case .signature: model.sign(.blank(place))
    case .line, .block, .comb: return false
    }
    return true
  }

  /// Return goes on to the next blank, or into the text that is selected.
  private func goOn() -> Bool {
    if model.cropping != nil {
      model.crop(isEverywhere: false)
    } else if model.hiding != nil {
      model.hideWhatWasFound()
    } else if model.activeBlank != nil {
      if !model.putDownInHand() { model.goOn() }
    } else if let mark = model.selected?.mark, mark.isText {
      model.editText(mark.id)
    } else if model.head.next?.id == .fillIn {
      // What the wide button in the margin does, as Return does in a window.
      model.goThrough()
    } else {
      return false
    }
    return true
  }

  /// Takes away what is selected, or the tick in a box. A blank stays.
  private func delete(isHeld: Bool) -> Bool {
    if !model.chosenNotes.isEmpty {
      model.ignoreChosen()
    } else if !model.selectedMarks.isEmpty {
      // The first press may only have led there, and the key is still down from it.
      if !isHeld { model.deleteSelectedInSight() }
    } else if let place = model.activeBlank {
      if model.leaveQuestionEmpty() { return true }
      if model.blank(at: place)?.kind == .tick, model.answer(in: place) != nil {
        model.toggleTick(place)
        model.letterTakenAt = .now
      }
    } else {
      return false
    }
    return true
  }

  private func arrow(_ key: NSEvent.SpecialKey, _ event: NSEvent) {
    if model.goToOtherBox(isNext: key == .rightArrow || key == .downArrow) { return }
    let way: CGSize =
      switch key {
      case .leftArrow: CGSize(width: -1, height: 0)
      case .rightArrow: CGSize(width: 1, height: 0)
      case .upArrow: CGSize(width: 0, height: 1)
      default: CGSize(width: 0, height: -1)
      }
    guard !model.movableMarks.isEmpty else {
      if event.modifierFlags.contains(.shift), extendSelection(key, event.modifierFlags) { return }
      return step(across: way.width * 56, down: -way.height * 56)
    }
    // Many small steps after one another are one thing to undo, as long as nothing came between.
    var nudging =
      nudging.flatMap { before in
        event.timestamp - before.at < 0.7 && before.marks == model.selectedMarks
          && model.packet.goesOn(before.gesture) ? before : nil
      } ?? Nudging(marks: model.selectedMarks)
    let size: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
    // A gesture counts from where the mark was when it began.
    var total = nudging.total
    total.width += way.width * size
    total.height += way.height * size
    // Against the edge of the paper it goes no further, and has nothing to come back from.
    nudging.total = model.nudge(total, during: nudging.gesture)
    nudging.at = event.timestamp
    self.nudging = nudging
    overlay.update(self)
  }

  private func page(down: Bool) -> Bool {
    step(down: (down ? 1 : -1) * (viewport.height - 80))
    return true
  }

  // MARK: The menu under the pointer

  /// It is about what lies under the pointer, whatever was selected before.
  func menu(for event: NSEvent) -> NSMenu? {
    // The other button does nothing during a drag.
    guard gesture == nil, let point = point(event) else { return nil }
    if point.isOnPage { works(on: point.page.id) }
    // Under a highlight there are words, and both can be meant.
    var highlight: Mark.ID?
    if let mark = point.page.mark(at: point.point, within: point.near(6), where: \.isLoose) {
      if mark.highlight != nil, selectWord(under: point) {
        highlight = mark.id
      } else if !model.selectedMarks.contains(mark.id) {
        model.select(mark.id)
      }
    } else {
      let isInside = model.pickedMarks.contains { page, mark in
        page.id == point.page.id && mark.frame.contains(point.point)
      }
      if !model.selectedMarks.isEmpty, !isInside { model.select(nil) }
      if !isInside { selectWord(under: point) }
    }
    let menu = DeskMenu.menu(for: model, at: point, highlight: highlight)
    if model.hasSelectedWords { addWordItems(to: menu) }
    if let blank = blank(at: point), model.selectedMarks.isEmpty {
      let place = BlankPlace(page: point.page.id, blank: blank.id)
      if model.isEmpty(blank, at: place) { DeskMenu.addBlankItem(for: place, to: menu, model) }
    }
    return menu
  }
}

/// Steps with the arrow keys that are one thing to undo.
struct Nudging {
  let marks: Set<Mark.ID>
  let gesture = Packet.Gesture()
  /// How far they have gone together.
  var total = CGSize.zero
  var at: TimeInterval = 0
}

/// A press that isn't over yet.
struct Held {
  /// The last report of the pointer.
  var event: NSEvent
  /// What was selected when it began.
  let marks: Set<Mark.ID>
  let words: WordSelection?

  init(_ event: NSEvent, marks: Set<Mark.ID>, words: WordSelection?) {
    (self.event, self.marks, self.words) = (event, marks, words)
  }
}
