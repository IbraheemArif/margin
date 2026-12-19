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
      page: model.packet.pages[index], point: sheet.onPage(place), desk: place, layout: layout,
      scale: sheet.scale.width, time: event.timestamp, flags: event.modifierFlags)
  }

  // MARK: Pressing, dragging, letting go

  /// Whether nothing lies over the desk here, such as the tray, a message or a sheet.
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
    // A menu or another app may have taken the end of the last one.
    breakOffGesture()
    breakOff()
    // What Find still looks for doesn't lead away from here any more.
    model.findStart = nil
    if view.window?.firstResponder !== view { view.window?.makeFirstResponder(view) }
    // A text may have waited for Find to be closed. It ends like any other, unless this is a press
    // on it.
    typing.lostKeyboard()
    guard let point = point(event) else { return }
    hold(event)
    let press = press(at: point, clicks: event.clickCount)
    gesture =
      press.click == .asDrag ? begin(press.drag, at: point) : PressGesture(self, press, at: point)
    pullAtEdge()
  }

  /// A press inside the text that is being typed.
  func pressLetters(_ event: NSEvent) {
    breakOffGesture()
    breakOff()
    guard let point = point(event) else { return }
    hold(event)
    gesture = LetterGesture(self, at: point, clicks: event.clickCount)
    pullAtEdge()
  }

  private func hold(_ event: NSEvent) {
    (pointed, held) = (event, Held(event, marks: model.selectedMarks, words: model.wordSelection))
  }

  func begin(_ drag: Press.Drag, at start: DeskPoint) -> (any PointerGesture)? {
    switch drag {
    case .nothing, .asClick: return nil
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
    case .highlight: HighlightGesture(self, at: start)
    case .shape: ShapeGesture(self, at: start)
    case .cover: CoverGesture(self, at: start)
    default: InkGesture(self, at: start)
    }
  }

  func pointerDragged(_ event: NSEvent) {
    held?.event = event
    follow()
  }

  func pointerUp(_ event: NSEvent) {
    guard let gesture else { return }
    held?.event = event
    follow()
    self.gesture = nil
    held = nil
    edge.stop()
    gesture.end()
    overlay.update(self)
    pointerMoved(event)
  }

  /// Takes back a drag that was broken off, and what it let go of when it began.
  func breakOffGesture() {
    guard let gesture else { return }
    self.gesture = nil
    edge.stop()
    gesture.cancel()
    if let held { model.select(again: held.marks, held.words) }
    held = nil
    overlay.update(self)
    showPointer()
  }

  /// What is held stays under the pointer, also when the paper moves and the pointer doesn't.
  func follow() {
    guard let gesture, let event = held?.event, let point = point(event) else { return }
    gesture.move(to: point)
    overlay.update(self)
  }

  // MARK: Clicking

  func click(_ click: Press.Click, at point: DeskPoint) {
    switch click {
    case .nothing, .asDrag: break
    case .letGo:
      model.endTyping()
      model.select(nil)
    case .pick(let mark): model.select(mark)
    case .pickAnother(let mark): model.pick(mark)
    case .edit(let mark):
      model.editText(mark)
      typing.placeCaret(at: point.point)
    case .write: model.beginText(at: point.point, on: point.page)
    case .fill(let place):
      model.goToBlank(place, isInView: true)
      typing.placeCaret(at: point.point)
    case .tick(let place):
      // It isn't lit afterwards, so that the next key doesn't take the tick away again.
      model.endTyping()
      model.select(nil)
      model.toggleTick(place)
    case .makeBlank:
      if model.activeBlank != nil { model.endTyping() }
      model.addBlank(at: point.point, on: point.page)
    case .sign(let place): model.sign(place)
    }
  }

  // MARK: The pointer

  /// Over a button, a sheet or a message it is an arrow, once. What lies there may have a pointer of
  /// its own, and has it until the pointer is back on the desk.
  func pointerMoved(_ event: NSEvent) {
    guard gesture == nil else { return }
    guard isMeant(event) else { return pointerLeft() }
    pointed = event
    showPointer()
  }

  func pointerLeft() {
    guard pointed != nil, gesture == nil else { return }
    pointed = nil
    show(.arrow)
  }

  /// Another tool or another selection changes what a press would do where the pointer rests.
  func showPointer() {
    guard gesture == nil, let pointed else { return }
    show(point(pointed).map(pointer(at:)) ?? .arrow)
  }

  func show(_ pointer: NSCursor) {
    self.pointer = pointer
    if NSApplication.shared.isActive { pointer.set() }
  }

  // MARK: Words

  /// Reads the words on the pages that can be seen before they are needed.
  func prepareWords() {
    for id in pageLayers.keys { if let page = model.page(id) { model.texts.read(page) } }
  }

  // MARK: Keys

  func escape() {
    if gesture != nil {
      breakOffGesture()
    } else if model.typing != nil || model.activeBlank != nil {
      model.endTyping()
    } else if !model.selectedMarks.isEmpty || model.wordSelection != nil {
      model.select(nil)
    } else if model.tool != nil {
      model.choose(nil)
    } else if model.find.isOpen {
      model.closeFind()
    }
  }

  /// Goes to what waits next, or back one blank. When nothing waits, the keyboard goes on to the
  /// next part of the window, as it does everywhere on a Mac.
  func tab(backwards: Bool) {
    if backwards ? model.goBack() : model.goToNextWaiting() { return }
    model.endTyping()
    guard let window = view.window else { return }
    // Nobody has said yet what comes after the paper.
    if view.nextKeyView == nil { window.recalculateKeyViewLoop() }
    if backwards {
      window.selectKeyView(preceding: view)
    } else {
      window.selectKeyView(following: view)
    }
  }

  /// Returns false for keys that mean nothing here.
  func keyDown(_ event: NSEvent) -> Bool {
    guard model.sheet == nil else { return false }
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
    case .delete, .deleteForward, .backspace: return delete()
    case .leftArrow, .rightArrow, .upArrow, .downArrow: arrow(key, event)
    case .pageUp: _ = page(down: false)
    case .pageDown: _ = page(down: true)
    case .home: glide(by: CGSize(width: 0, height: -layout.size.height))
    case .end: glide(by: CGSize(width: 0, height: layout.size.height))
    default: return false
    }
    return true
  }

  /// The space bar, on a box or a line to sign that was reached with the keyboard.
  private func press(_ event: NSEvent) -> Bool {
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
    if model.activeBlank != nil {
      model.goOn()
    } else if let mark = model.selected?.mark, mark.isText {
      model.editText(mark.id)
    } else {
      return false
    }
    return true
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
    guard !model.movableMarks.isEmpty else {
      if event.modifierFlags.contains(.shift), extendSelection(key, event.modifierFlags) { return }
      let step: CGFloat = 56
      return glide(by: CGSize(width: way.width * step, height: -way.height * step))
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
    glide(by: CGSize(width: 0, height: (down ? 1 : -1) * (viewport.height - 80)))
    return true
  }

  // MARK: The menu under the pointer

  /// It is about what lies under the pointer, whatever was selected before.
  func menu(for event: NSEvent) -> NSMenu? {
    // The other button does nothing during a drag.
    guard gesture == nil, let point = point(event) else { return nil }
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
