import AppKit
import MarginCore
import MarginUI

/// Keeps the text view, the model and what is drawn in step while someone types on a page.
@MainActor
final class TypingController {
  private unowned let desk: DeskController
  private var view: TypingView?
  /// What is being typed now, to see when it becomes something else.
  private var current: Typing?
  private var isTaking = false
  private var isEnding = false

  init(_ desk: DeskController) { self.desk = desk }

  private var model: DocumentModel { desk.model }
  private var sheet: DeskLayout.Sheet? { (current?.page).flatMap { desk.sheet(of: $0) } }
  var isTyping: Bool { view != nil }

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
    view.setSelectedRange(NSRange(location: view.string.utf16.count, length: 0))
    isTaking = false
    view.setAccessibilityLabel(name)
    place()
    desk.view.window?.makeFirstResponder(view)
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

  /// Clicking somewhere else in the window ends typing. A sheet or another window doesn't.
  func lostFocus() {
    guard !isEnding, let window = view?.window else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, let view = self.view, window.firstResponder !== view, window.isKeyWindow,
        !(window.firstResponder is NSWindow)
      else { return }
      let taker = sequence(first: window.firstResponder as? NSView) { $0?.superview }
        .prefix { $0 != nil }.lazy.compactMap { $0 as? any LeavesTyping }.first
      if taker?.isBesideTyping == true {
        window.makeFirstResponder(view)
      } else {
        self.model.endTyping()
      }
    }
  }

  // MARK: In step

  func textChanged() {
    guard !isTaking, let view else { return }
    model.type(view.string)
    place()
    followCaret()
  }

  func selectionChanged() {
    guard !isTaking else { return }
    showCaret()
    followCaret()
  }

  /// Undo, a suggestion or the size of the letters changed the text from outside.
  func takeFromModel() {
    guard let view, current != nil else { return }
    let text = model.typedText
    if view.string != text {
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
    }
    place()
    followCaret()
  }

  // MARK: Places

  /// The note as it is, or as it will be once something is typed.
  private var note: TextNote? {
    if let note = model.typedNote { return note }
    guard let current, let page = model.page(current.page) else { return nil }
    let start = model.textStart
    guard case .text(let note) = Mark.text("", at: start.point, on: page, size: start.size).kind
    else { return nil }
    return note
  }

  private var geometry: TypingGeometry? {
    guard let current, let page = model.page(current.page) else { return nil }
    switch current.target {
    case .text: return note.map { .note($0.letterPlaces) }
    case .blank(let place):
      guard let blank = model.blank(at: place) else { return nil }
      let text = view?.string ?? model.typedText
      let placed = model.engines.forms.placement(of: text, in: blank, on: page)
      return .answer(placed.carets, area: blank.area)
    }
  }

  /// Puts the text view over the words, also while the page is scrolled and zoomed.
  func place() {
    guard let view, let current, let sheet else { return }
    var area: CGRect
    var size = TextNote.usualSize
    switch current.target {
    case .text:
      guard let note else { return }
      area = note.frame
      size = note.size
    case .blank(let place):
      guard let blank = model.blank(at: place) else { return }
      area = blank.area
    }
    area.size.height = max(area.height, size * 1.4)
    let frame = sheet.onDesk(area)
    if view.frame != frame { view.frame = frame }
    if view.bounds.size != area.size { view.setBoundsSize(area.size) }
    let font = Lettering.font(ofSize: size) as NSFont
    if view.font != font { view.font = font }
    showCaret()
  }

  private func showCaret() {
    guard let view, let sheet, let geometry else { return }
    let range = view.selectedRange()
    let marked = view.hasMarkedText() ? view.markedRange() : NSRange(location: 0, length: 0)
    func letters(_ range: NSRange) -> [CGRect] {
      range.length == 0
        ? []
        : geometry.areas(of: range.location..<range.location + range.length).map(sheet.onDesk)
    }
    desk.overlay.showTyping(caret: caret, selected: letters(range), marked: letters(marked))
  }

  /// Where the caret is on the desk. There is none while something is selected.
  private var caret: CGRect? {
    guard let view, let sheet, let geometry else { return nil }
    let range = view.selectedRange()
    guard range.length == 0, let line = geometry.caret(before: range.location) else { return nil }
    let place = sheet.onDesk(line)
    let width = max(1.5, min(1.4 * sheet.scale.width, 3))
    // Turned words have a caret that lies down.
    return place.height >= place.width
      ? CGRect(x: place.midX - width / 2, y: place.minY, width: width, height: place.height)
      : CGRect(x: place.minX, y: place.midY - width / 2, width: place.width, height: width)
  }

  /// Brings the caret back into view, and only when someone types or moves it. Whoever scrolls away
  /// to look something up stays there, whatever else changes meanwhile.
  private func followCaret() {
    if let caret, !caret.isNull { view?.scrollsTo(caret, in: desk) }
  }

  private func onPage(_ point: NSPoint) -> CGPoint? {
    guard let view, let sheet else { return nil }
    return sheet.onPage(desk.view.convert(point, from: view))
  }

  func index(at point: NSPoint) -> Int {
    guard let place = onPage(point), let geometry, let view else { return 0 }
    return min(geometry.index(at: place), view.string.utf16.count)
  }

  func placeCaret(at point: CGPoint) {
    guard let view, let geometry else { return }
    view.setSelectedRange(
      NSRange(location: min(geometry.index(at: point), view.string.utf16.count), length: 0))
  }

  func screenRect(of range: NSRange) -> NSRect? {
    guard let geometry, let sheet, let window = desk.view.window else { return nil }
    let area =
      geometry.areas(of: range.location..<range.location + range.length).first
      ?? geometry.caret(before: range.location)
    return area.map {
      window.convertToScreen(desk.view.convert(sheet.onDesk($0), to: nil))
    }
  }

  /// Whether the words would all be drawn. Nothing may be typed that then isn't on the page.
  func hasRoom(for text: String) -> Bool {
    guard let current, let page = model.page(current.page) else { return true }
    switch current.target {
    case .text: return text.utf8.count <= Limits.textLength
    case .blank(let place):
      guard let blank = model.blank(at: place), text.utf16.count > model.typedText.utf16.count
      else { return true }
      return model.engines.forms.placement(of: text, in: blank, on: page).remainder.isEmpty
    }
  }

  // MARK: Keys

  /// Returns true if the key did something here and the text view shouldn't see it.
  @discardableResult
  func perform(_ selector: Selector) -> Bool {
    guard let view, let current else { return false }
    let blank: FormBlank? =
      if case .blank(let place) = current.target { model.blank(at: place) } else { nil }
    switch selector {
    case #selector(NSResponder.cancelOperation), #selector(NSStandardKeyBindingResponding.complete):
      model.endTyping()
    case #selector(NSResponder.insertTab) where blank != nil: model.goToNextBlank()
    case #selector(NSResponder.insertBacktab) where blank != nil:
      model.goToNextBlank(backwards: true)
    case #selector(NSResponder.insertNewline) where blank != nil && blank?.kind != .block:
      model.goToNextBlank()
    case #selector(NSResponder.deleteBackward), #selector(NSResponder.deleteForward):
      // Delete in a blank that is empty already says that it isn't one.
      guard view.string.isEmpty, case .blank(let place) = current.target else { return false }
      model.ignore(place)
    case #selector(NSResponder.moveUp): return step(up: true, selects: false)
    case #selector(NSResponder.moveDown): return step(up: false, selects: false)
    case #selector(NSResponder.moveUpAndModifySelection): return step(up: true, selects: true)
    case #selector(NSResponder.moveDownAndModifySelection): return step(up: false, selects: true)
    default: return false
    }
    return true
  }

  /// Goes a line up or down where the words really stand.
  private func step(up: Bool, selects: Bool) -> Bool {
    guard let view, case .note(let places) = geometry else { return false }
    let range = view.selectedRange()
    let end = up ? range.location : range.location + range.length
    let here = places.caret(before: end)
    let next = places.index(
      at: CGPoint(x: here.midX, y: here.midY + (up ? here.height : -here.height) * 1.1))
    let isEdge = places.caret(before: next).midY == here.midY
    let target = isEdge ? (up ? 0 : view.string.utf16.count) : next
    if selects {
      let fixed = up ? range.location + range.length : range.location
      view.setSelectedRange(
        NSRange(location: min(target, fixed), length: abs(target - fixed)))
    } else {
      view.setSelectedRange(NSRange(location: target, length: 0))
    }
    return true
  }
}

extension TypingView {
  /// Keeps the caret in view while typing, and leaves the desk alone otherwise.
  fileprivate func scrollsTo(_ caret: CGRect, in desk: DeskController) {
    guard window?.firstResponder === self, !desk.glider.isMoving else { return }
    var free = desk.visible
    free.size.height -= 96
    guard caret.maxY > free.maxY - 4 || caret.minY < free.minY + 4, string.utf16.count > 0 else {
      return
    }
    let middle = caret.midY - free.height / 2
    desk.scroll(to: CGPoint(x: desk.origin.x, y: middle))
  }
}
