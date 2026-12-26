import AppKit
import MarginCore
import MarginUI

/// Keeps the text view, the model and what is drawn in step while someone types on a page.
@MainActor
final class TypingController {
  private unowned let desk: DeskController
  private var view: TypingView?

  /// Letters that are being typed look like the paper they lie on.
  func show(_ filters: [CIFilter]) {
    view?.wantsLayer = true
    view?.layerUsesCoreImageFilters = true
    view?.layer?.filters = filters
  }

  /// As if it had been typed where the caret is.
  func insert(_ text: String) {
    guard let view else { return }
    view.insertText(fitting(text), replacementRange: view.selectedRange())
  }
  /// What is being typed now, to see when it becomes something else.
  private var current: Typing?
  /// The end of the selection that stays when Shift and a key change it.
  private var anchor = 0
  /// Where the keys up and down go on, also across a line that is shorter.
  private var column: (index: Int, place: CGPoint?)?
  /// While an input method or a dead key puts a letter together: what the text said before, and
  /// whether the letter turned out not to fit.
  private var composing: (before: String, isRefused: Bool)?
  /// What has no more room was told once. After that it only beeps.
  private var toldIsFull: Typing?
  private var isTaking = false
  private var isEnding = false

  init(_ desk: DeskController) { self.desk = desk }

  private var model: DocumentModel { desk.model }
  private var sheet: DeskLayout.Sheet? { (current?.page).flatMap { desk.sheet(of: $0) } }
  private var length: Int { view?.string.utf16.count ?? 0 }
  /// What takes the letters.
  var field: NSView? { view }

  // MARK: Beginning and ending

  /// Follows the model: begins, goes on to another text, or ends.
  func update() {
    guard model.typing != current else {
      // It may have moved.
      if current != nil { place() }
      return
    }
    guard let typing = model.typing else { return end() }
    current = typing
    let view = self.view ?? TypingView(self)
    if view.superview == nil { desk.view.addSubview(view) }
    self.view = view
    isTaking = true
    view.string = model.typedText
    view.setSelectedRange(NSRange(location: length, length: 0))
    isTaking = false
    view.setAccessibilityLabel(name)
    desk.view.window?.makeFirstResponder(view)
    place()
  }

  private var name: String {
    guard case .blank(let place) = current?.target, let blank = model.blank(at: place) else {
      return "Text"
    }
    return blank.name
  }

  func end() {
    current = nil
    desk.overlay.showTyping(caret: nil, selected: [], marked: [])
    guard let view else { return }
    self.view = nil
    isEnding = true
    if view.window?.firstResponder === view { view.window?.makeFirstResponder(desk.view) }
    view.removeFromSuperview()
    isEnding = false
  }

  // MARK: Who has the keyboard

  /// Going somewhere else in the window ends typing. A field in the bar only borrows the keyboard, and
  /// so do a sheet and another window.
  func lostKeyboard() {
    showCaret()
    guard !isEnding, let window = view?.window else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let view = self.view, window.firstResponder !== view, window.isKeyWindow,
        !(window.firstResponder is NSWindow), !(window.firstResponder is NSText),
        (window as? DocumentWindow)?.controller?.hasSheet != true
      else { return }
      self.model.endTyping()
    }
  }

  // MARK: In step

  func textChanged() {
    guard !isTaking, let view else { return }
    let fits = model.type(view.string)
    // Whoever is told that there is no more room, and then makes some, is told again the next time.
    if fits { toldIsFull = nil }
    if fits || view.hasMarkedText() {
      place()
      return followCaret()
    }
    refuse()
    if composing == nil { takeFromModel() }
  }

  func beginsComposing() { composing = (view?.string ?? "", false) }

  func endsComposing() {
    guard let composing, let view, !view.hasMarkedText() else { return }
    self.composing = nil
    if !composing.isRefused {
      if model.type(view.string) { return place() }
      refuse()
    }
    // Nothing is left of it, also not the accent that was there first.
    model.type(composing.before)
    takeFromModel()
  }

  func selectionChanged() {
    guard !isTaking else { return }
    showCaret()
    followCaret()
  }

  /// Undo, a suggestion or the size of the letters changed the text from outside, or something
  /// elsewhere on the pages and not the text.
  func takeFromModel() {
    guard let view, current != nil else { return }
    let text = model.typedText
    guard view.string != text else { return place() }
    isTaking = true
    let before = view.string as NSString
    // The caret goes to the end of what changed.
    let same = before.commonPrefix(with: text).utf16.count
    let after = String((text as NSString).substring(from: same).reversed())
    let rest = String(before.substring(from: same).reversed())
    let tail = after.commonPrefix(with: rest).utf16.count
    view.string = text
    view.setSelectedRange(NSRange(location: text.utf16.count - tail, length: 0))
    isTaking = false
    place()
    followCaret()
  }

  func hasRoom(for text: String) -> Bool { model.hasRoom(for: text) }

  /// There is no room for what was typed.
  func refuse() {
    NSSound.beep()
    composing?.isRefused = true
    guard let current, toldIsFull != current else { return }
    toldIsFull = current
    model.sayThereIsNoRoom(in: current.target)
  }

  /// What was copied elsewhere, as it can stand here.
  func fitting(_ text: String) -> String {
    blank?.inItsLines(text) ?? text
  }

  // MARK: Places

  private var blank: FormBlank? {
    guard case .blank(let place) = current?.target else { return nil }
    return model.blank(at: place)
  }

  /// The blank that could be said not to be one.
  var emptyBlank: BlankPlace? {
    guard case .blank(let place) = current?.target, length == 0 else { return nil }
    return place
  }

  /// The note as it is, or as it will be once something is typed.
  private var note: TextNote? { model.typedNote ?? model.typedNote(saying: "") }

  private var geometry: TypingGeometry? {
    guard let current, let page = model.page(current.page) else { return nil }
    if current.target == .text { return note.map { .note($0.letterPlaces) } }
    guard let blank else { return nil }
    let text = view?.string ?? model.typedText
    let placed = model.engines.forms.placement(of: text, in: blank, on: page)
    return .answer(placed.carets, area: blank.area)
  }

  /// Puts the text view over the words, also while the page is scrolled and zoomed.
  func place() {
    guard let view, let current, let sheet else { return }
    let area: CGRect
    var size = TextNote.usualSize
    var look: PrintLook?
    if current.target == .text {
      guard let note else { return }
      area = note.lineAreas.reduce(note.frame) { $0.union($1) }
      (size, look) = (note.size, note.look)
    } else {
      guard let blank else { return }
      area = blank.area
      look = blank.look
    }
    let frame = sheet.onDesk(area)
    if view.frame != frame { view.frame = frame }
    if view.bounds.size != area.size { view.setBoundsSize(area.size) }
    let font = Lettering.font(ofSize: size, look) as NSFont
    if view.font != font { view.font = font }
    showCaret()
  }

  /// Whether a place on the desk belongs to the words being typed. Beside them is the paper, and
  /// everywhere as long as a text has no letters.
  func holds(_ point: CGPoint) -> Bool {
    guard let current, let sheet else { return false }
    let place = sheet.onPage(point)
    if current.target != .text { return blank?.area.contains(place) == true }
    return model.typedNote?.lineAreas.contains { $0.contains(place) } == true
  }

  func showCaret() {
    guard let view, let sheet, let geometry else { return }
    let range = view.selectedRange()
    let marked = view.hasMarkedText() ? view.markedRange() : NSRange(location: 0, length: 0)
    func letters(_ range: NSRange) -> [CGRect] {
      range.length == 0
        ? []
        : geometry.areas(of: range.location..<range.upperBound).map(sheet.onDesk)
    }
    // It blinks only where the next letter goes.
    let isHere = view.hasKeyboard && view.window?.isKeyWindow == true && range.length == 0
    desk.overlay.showTyping(
      in: frame, caret: isHere ? caret(before: range.location) : nil, selected: letters(range),
      marked: letters(marked))
  }

  /// What the text takes up, on the desk. One that says nothing yet has the room of a short line.
  private var frame: CGRect? {
    guard let sheet, let current, current.target == .text, let note else { return nil }
    let (places, count) = (note.letterPlaces, note.text.utf16.count)
    var area = places.areas(of: 0..<count).reduce(places.caret(before: count)) { $0.union($1) }
    if count == 0 || current.isNew {
      let start = places.caret(before: 0)
      // The words run to the right, or down or up a page that was turned.
      let end =
        switch note.turn.count {
        case 1: start.offsetBy(dx: 0, dy: -Self.leastFrame)
        case 2: start.offsetBy(dx: -Self.leastFrame, dy: 0)
        case 3: start.offsetBy(dx: 0, dy: Self.leastFrame)
        default: start.offsetBy(dx: Self.leastFrame, dy: 0)
        }
      area = area.union(start).union(end)
    }
    return area.isNull ? nil : sheet.onDesk(area)
  }
  private static let leastFrame: CGFloat = 120

  /// Where the caret is on the desk.
  private func caret(before index: Int) -> CGRect? {
    guard let sheet, let line = geometry?.caret(before: index) else { return nil }
    let place = sheet.onDesk(line)
    let width = max(1.5, min(1.4 * sheet.scale.width, 3))
    // Turned words have a caret that lies down.
    return place.height >= place.width
      ? CGRect(x: place.midX - width / 2, y: place.minY, width: width, height: place.height)
      : CGRect(x: place.minX, y: place.midY - width / 2, width: place.width, height: width)
  }

  /// Keeps the caret in view, and only when someone types or moves it. Whoever scrolls away to look
  /// something up stays there, whatever else changes meanwhile.
  private func followCaret() {
    guard let view, view.hasKeyboard, length > 0,
      let caret = caret(before: head)
    else { return }
    desk.keepInView(caret)
  }

  /// The end of the selection that moves.
  private var head: Int {
    let range = view?.selectedRange() ?? NSRange()
    return range.location == anchor ? range.upperBound : range.location
  }

  func letter(inView point: NSPoint) -> Int {
    guard let view, let sheet else { return 0 }
    return letter(at: sheet.onPage(desk.view.convert(point, from: view)))
  }

  /// `point` is on the page.
  func letter(at point: CGPoint) -> Int { min(geometry?.index(at: point) ?? 0, length) }

  func screenRect(of range: NSRange) -> NSRect? {
    guard let geometry, let sheet, let window = desk.view.window else { return nil }
    let area =
      geometry.areas(of: range.location..<range.location + range.length).first
      ?? geometry.caret(before: range.location)
    return area.map {
      window.convertToScreen(desk.view.convert(sheet.onDesk($0), to: nil))
    }
  }

  // MARK: The pointer

  /// Whether a button is down that isn't let go yet.
  var isPressed: Bool { desk.gesture != nil }
  var selected: NSRange { view?.selectedRange() ?? NSRange() }

  func select(_ range: NSRange) { view?.setSelectedRange(range) }

  func placeCaret(at point: CGPoint) {
    let index = letter(at: point)
    select(from: index, to: index, .selectByCharacter)
  }

  /// What the pointer does to the letters.
  func select(from start: Int, to end: Int, _ unit: NSSelectionGranularity) {
    guard let view else { return }
    let range = view.selectionRange(
      forProposedRange: NSRange(location: min(start, end), length: abs(end - start)),
      granularity: unit)
    anchor = end < start ? range.upperBound : range.location
    // A click never moves the paper, and with what is held it goes along by itself.
    isTaking = true
    select(range)
    isTaking = false
    showCaret()
  }

  /// Where a click with Shift goes on from.
  var fixedEnd: Int {
    let range = selected
    return [range.location, range.upperBound].contains(anchor) ? anchor : range.location
  }

  func press(_ event: NSEvent) { desk.pressLetters(event) }
  func drag(_ event: NSEvent) { desk.pointerDragged(event) }
  func letGo(_ event: NSEvent) { desk.pointerUp(event) }

  /// The Mac's own menu for text, and what can be said about the blank.
  func addItems(to menu: NSMenu) {
    if let emptyBlank { DeskMenu.addBlankItem(for: emptyBlank, to: menu, model) }
  }

  // MARK: Keys

  /// Returns true if the key did something here and the text view shouldn't see it.
  @discardableResult
  func perform(_ selector: Selector) -> Bool {
    guard view != nil, current != nil else { return false }
    switch selector {
    case #selector(NSResponder.cancelOperation), #selector(NSStandardKeyBindingResponding.complete):
      desk.escape()
    case #selector(NSResponder.insertTab): desk.tab(backwards: false)
    case #selector(NSResponder.insertBacktab): desk.tab(backwards: true)
    case #selector(NSResponder.insertNewline), #selector(NSResponder.insertLineBreak),
      #selector(NSResponder.insertNewlineIgnoringFieldEditor):
      if model.putDownInHand() { return true }
      // Only a text and a large blank have a next line. While going through, a large one that nobody has typed in yet is
      // left like any other.
      let isUntouched = model.goingThrough != nil && length == 0 && view?.hasMarkedText() != true
      guard let blank, blank.kind != .block || isUntouched else { return false }
      model.goOn()
    // While going through, nothing belongs in a blank that is still empty.
    case #selector(NSResponder.deleteBackward), #selector(NSResponder.deleteForward):
      guard model.goingThrough != nil, length == 0, !(view?.hasMarkedText() ?? false) else { return false }
      if model.deleteLeaves() { model.leaveEmpty() }
    // The text view doesn't know where its lines are broken on the page.
    case #selector(NSResponder.moveUp): step(up: true)
    case #selector(NSResponder.moveDown): step(up: false)
    case #selector(NSResponder.moveToBeginningOfLine), #selector(NSResponder.moveToLeftEndOfLine):
      select(NSRange(location: line(around: selected.location).lowerBound, length: 0))
    case #selector(NSResponder.moveToEndOfLine), #selector(NSResponder.moveToRightEndOfLine):
      select(NSRange(location: line(around: selected.upperBound).upperBound, length: 0))
    case #selector(NSResponder.deleteToBeginningOfLine): deleteToBeginningOfLine()
    default: return extend(selector)
    }
    return true
  }

  private func line(around index: Int) -> ClosedRange<Int> {
    geometry?.line(around: index, of: length) ?? 0...length
  }

  private func deleteToBeginningOfLine() {
    let range = selected
    let start = line(around: range.location).lowerBound
    if range.length == 0, start < range.location {
      isTaking = true
      select(NSRange(location: start, length: range.location - start))
      isTaking = false
    }
    view?.deleteBackward(nil)
  }

  private func step(up: Bool) {
    let from = up ? selected.location : selected.upperBound
    let place = column?.index == from ? column?.place : geometry?.middle(from)
    let next = geometry?.index(from: from, up: up, column: place, of: length) ?? from
    select(NSRange(location: next, length: 0))
    column = (next, place)
  }

  /// With Shift, the end that isn't fixed goes where the same key goes without it. So what was
  /// selected too much can be taken back with the other key.
  private func extend(_ selector: Selector) -> Bool {
    let name = NSStringFromSelector(selector)
    guard let view, let end = name.range(of: "AndModifySelection") else { return false }
    let move = NSSelectorFromString(name.replacingCharacters(in: end, with: ""))
    guard view.responds(to: move) else { return false }
    let range = selected
    if ![range.location, range.upperBound].contains(anchor) {
      let goesBack = ["Up", "Left", "Back", "Beginning"].contains(where: name.contains)
      anchor = goesBack ? range.upperBound : range.location
    }
    if range.length == 0 { anchor = range.location }
    let (fixed, head) = (anchor, head)
    isTaking = true
    select(NSRange(location: head, length: 0))
    view.doCommand(by: move)
    let next = selected.location
    isTaking = false
    anchor = fixed
    select(NSRange(location: min(fixed, next), length: abs(next - fixed)))
    return true
  }
}
