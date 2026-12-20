import AppKit
import MarginCore
import MarginUI

// What can be done with words that are selected on a page: changing the selection with the keyboard,
// and what the Mac offers for words everywhere.

extension DeskController {
  // MARK: Shift and the arrow keys

  /// Returns false if nothing is selected that could be extended.
  func extendSelection(_ key: NSEvent.SpecialKey, _ flags: NSEvent.ModifierFlags) -> Bool {
    guard var selection = model.wordSelection, let page = model.page(selection.head.page) else {
      return false
    }
    // Two keys quickly after one another may come before the next page was read.
    guard let text = model.texts.text(on: page) else { return true }
    let index = min(selection.head.index, text.count)
    if !selection.anchor.isEmpty {
      // A word that was double-clicked stays whole for the pointer. The keys go letter by letter.
      let start =
        index >= selection.anchor.upperBound
        ? selection.anchor.lowerBound : selection.anchor.upperBound
      selection.anchor = start..<start
    }
    let forward = key == .rightArrow || key == .downArrow
    let next =
      key == .leftArrow || key == .rightArrow
      ? text.index(from: index, forward: forward, byWord: flags.contains(.option))
      : text.index(from: index, up: !forward)
    selection.head.index = next
    if next == index, let beyond = self.page(beside: page, after: forward) {
      selection.head = WordPlace(page: beyond.id, index: forward ? 0 : .max)
      model.texts.read(beyond)
    }
    model.select(words: selection)
    let caret = text.caret(before: next)
    if selection.head.page == page.id, !caret.isNull {
      reveal(page.id, caret.insetBy(dx: -8, dy: -24), isGentle: false)
    } else {
      reveal(selection.head.page, nil, isGentle: false)
    }
    let words = text.text(of: min(index, next)..<max(index, next), except: page.blackAreas)
    if !words.isEmpty { accessibility.say(words) }
    return true
  }

  private func page(beside page: Page, after isAfter: Bool) -> Page? {
    guard let index = model.packet.index(of: page.id) else { return nil }
    let other = index + (isAfter ? 1 : -1)
    return model.packet.pages.indices.contains(other) ? model.packet.pages[other] : nil
  }

  // MARK: The pointer

  /// A click with the other button selects the word under the pointer first, unless it is on what is
  /// selected already. Returns false if no word is there.
  @discardableResult
  func selectWord(under point: DeskPoint) -> Bool {
    guard let text = model.texts.text(on: point.page),
      let word = text.word(at: point.point, within: 3, except: point.page.blackAreas)
    else { return false }
    let isSelected = model.selectedLetters.contains {
      $0.page.id == point.page.id && $0.letters.overlaps(word)
    }
    guard !isSelected else { return true }
    let found = text.word(around: text.index(at: point.point))
    model.select(
      words: WordSelection(
        page: point.page.id, anchor: found,
        head: WordPlace(page: point.page.id, index: found.upperBound)))
    return true
  }

  // MARK: Looking words up

  /// Shows the Mac's dictionary at the words that are selected.
  func lookUpSelection() {
    guard let (page, letters) = model.selectedLetters.first, let sheet = sheet(of: page.id),
      let text = model.texts.text(on: page), let words = model.selectedText,
      let area = text.areas(of: letters, except: page.blackAreas).first.map(sheet.onDesk)
    else { return }
    // Over the words it shows them once more, about as large as they are.
    let size = max(area.height * 0.8, 9)
    view.showDefinition(
      for: NSAttributedString(
        string: words, attributes: [.font: NSFont.systemFont(ofSize: size)]),
      at: CGPoint(x: area.minX, y: area.maxY - area.height * 0.2))
  }

  func quickLook(_ event: NSEvent) {
    guard let point = point(event), point.isOnPage else { return }
    selectWord(under: point)
    lookUpSelection()
  }
}

// MARK: - Services

extension DeskView: @preconcurrency NSServicesMenuRequestor {
  public override func validRequestor(
    forSendType sendType: NSPasteboard.PasteboardType?,
    returnType: NSPasteboard.PasteboardType?
  ) -> Any? {
    let isForWords = sendType == .string && returnType == nil
    if isForWords, controller?.model.hasSelectedWords == true { return self }
    return super.validRequestor(forSendType: sendType, returnType: returnType)
  }

  public func writeSelection(
    to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]
  ) -> Bool {
    guard types.contains(.string), let text = controller?.model.selectedText, !text.isEmpty else {
      return false
    }
    pasteboard.declareTypes([.string], owner: nil)
    return pasteboard.setString(text, forType: .string)
  }

  public override func quickLook(with event: NSEvent) { controller?.quickLook(event) }
}

// MARK: - The menu under the pointer

extension DeskController {
  /// Over everything else in the menu, because the click was on the words.
  func addWordItems(to menu: NSMenu) {
    let words = Words.current.menus
    let start = (model.selectedText ?? "").split(whereSeparator: \.isWhitespace).prefix(4)
    let items = NSMenu()
    items.add(words.lookUp(start.joined(separator: " "))) { [weak self] in self?.lookUpSelection() }
    items.addItem(.separator())
    items.add(words.copy) { [weak self] in
      self?.view.window?.windowController?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
    }
    items.add(words.highlight) { [weak self] in self?.model.highlightSelectedWords() }
    items.add(Words.current.remarks.menu) { [weak self] in self?.model.remarkOnSelectedWords() }
    if model.canRewrite {
      items.add(Words.current.remarks.editWords) { [weak self] in self?.model.rewriteSelectedWords() }
    }
    items.addItem(.separator())
    menu.insert(items)
  }
}
