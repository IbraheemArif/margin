import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// A place between two letters on a page.
public struct WordPlace: Equatable, Sendable {
  public var page: Page.ID
  public var index: Int
}

/// Words that were selected, on one page or over several.
public struct WordSelection: Equatable, Sendable {
  public var page: Page.ID
  /// Where it began: between two letters, or all of a word or a line. It stays in the selection
  /// when that is extended.
  public var anchor: Range<Int>
  /// Where it ends, before the anchor or after it.
  public var head: WordPlace
}

// Selecting the words that are printed on the pages.

extension DocumentModel {
  /// The letters that are selected on each page, in the order of the pages.
  public var selectedLetters: [(page: Page, letters: Range<Int>)] {
    guard let selection = wordSelection, let first = packet.index(of: selection.page),
      let last = packet.index(of: selection.head.page)
    else { return [] }
    let (anchor, head) = (selection.anchor, selection.head.index)
    if first == last {
      let letters = min(anchor.lowerBound, head)..<max(anchor.upperBound, head)
      return letters.isEmpty ? [] : [(packet.pages[first], letters)]
    }
    return (min(first, last)...max(first, last)).map { index in
      // The end of a page is wherever its words end.
      let letters =
        switch index {
        case first: first < last ? anchor.lowerBound..<Int.max : 0..<anchor.upperBound
        case last: first < last ? 0..<head : head..<Int.max
        default: 0..<Int.max
        }
      return (packet.pages[index], letters)
    }
  }

  public var hasSelectedWords: Bool { !selectedLetters.isEmpty }

  func select(words: WordSelection?) {
    guard wordSelection != words else { return }
    if words != nil {
      endTyping()
      selectedMarks = []
    }
    wordSelection = words
    desk?.handChanged()
  }

  /// All words of the page that is in view. `done` is called once they are selected.
  public func selectAllWords(then done: @escaping () -> Void = {}) {
    guard let page = currentPage.flatMap({ page($0) }) else { return }
    Task { [weak self] in
      guard let self else { return }
      let text = await self.texts.text(of: page)
      guard !text.isEmpty else {
        let words = Words.current.selecting
        return self.say(words.noWords, words.noWordsDetail)
      }
      if self.tool != nil { self.choose(nil) }
      self.select(
        words: WordSelection(
          page: page.id, anchor: 0..<0, head: WordPlace(page: page.id, index: text.count)))
      done()
    }
  }

  /// Words that were looked for and found.
  func select(_ found: FoundPlace) {
    if let mark = found.mark {
      if page(found.page)?[mark]?.isLoose == true { select(mark) }
      return
    }
    guard let page = page(found.page), let source = found.source else { return }
    Task { [weak self, texts] in
      let text = await texts.text(of: page)
      guard self?.wordSelection == nil, let letters = text.letters(of: source) else { return }
      // Nobody could see what is selected, and wonder why a key does something else.
      guard let now = self?.page(page.id), !text.areas(of: letters, except: now.blackAreas).isEmpty
      else { return }
      self?.select(
        words: WordSelection(
          page: page.id, anchor: letters.lowerBound..<letters.lowerBound,
          head: WordPlace(page: page.id, index: letters.upperBound)))
    }
  }

  /// What is selected, for copying it. Nil until all of it was read.
  public var selectedText: String? {
    var pieces: [String] = []
    for (page, letters) in selectedLetters {
      guard let text = texts.text(on: page) else { return nil }
      pieces.append(text.text(of: letters, except: page.blackAreas))
    }
    return Self.joined(pieces)
  }

  private static func joined(_ pieces: [String]) -> String {
    pieces.filter { !$0.isEmpty }.joined(separator: "\n")
  }

  /// The same, also if a selection reaches over pages that nobody has looked at yet.
  func withSelectedText(_ use: @escaping (String) -> Void) {
    if let text = selectedText { return use(text) }
    let parts = selectedLetters
    Task {
      var pieces: [String] = []
      for (page, letters) in parts {
        let text = await texts.text(of: page)
        pieces.append(text.text(of: letters, except: blackAreas(onRead: page)))
      }
      use(Self.joined(pieces))
    }
  }

  /// What is black by now on a page whose words were waited for. A scan takes a while, and what somebody covers meanwhile
  /// must not get out either.
  func blackAreas(onRead page: Page) -> [CGRect] {
    guard let now = self.page(page.id) else { return page.blackAreas }
    if now.look == page.look || now.blackAreas.isEmpty { return now.blackAreas }
    // It was turned or cropped as well, so nobody can say which of the words are under it.
    return [CGRect(origin: .zero, size: page.size)]
  }

  // MARK: Marking them

  /// Puts the highlighter over the words that are selected, as one step. It takes whole words, as the tool does.
  public func highlightSelectedWords() {
    let ink = inHand.draw.shape == .highlighter ? inHand.draw.ink : .yellow
    withSelectedWords { [weak self] parts in
      self?.highlight(
        parts.compactMap { page, text, letters in
          text.highlight(of: text.wholeWords(around: letters), except: page.blackAreas).map { (page.id, $0) }
        }, ink)
    }
  }

  /// Takes the words that are selected and lets go of them, as soon as all of them are read.
  func withSelectedWords(
    _ use: @escaping ([(page: Page, text: PrintedText, letters: Range<Int>)]) -> Void
  ) {
    let parts = selectedLetters
    wordSelection = nil
    guard !parts.isEmpty else { return }
    let known = parts.compactMap { part in
      texts.text(on: part.page).map { (part.page, $0, part.letters) }
    }
    guard known.count < parts.count else { return use(known) }
    Task { [texts] in
      var read: [(Page, PrintedText, Range<Int>)] = []
      for (page, letters) in parts { read.append((page, await texts.text(of: page), letters)) }
      use(read)
    }
  }

  /// Lays highlights over words, as one step. Words that have the same one already stay as they are.
  func highlight(_ parts: [(page: Page.ID, words: Highlight)], _ ink: Mark.Ink) {
    let gesture = Packet.Gesture()
    change { packet in
      for (id, words) in parts {
        let mark = Mark(.highlight(words), ink: ink)
        guard let page = packet.page(id),
          !page.marks.contains(where: { $0.ink == ink && $0.isOver(mark) })
        else { continue }
        try packet.add(mark, to: id, during: gesture)
        try join(mark, in: &packet, during: gesture)
      }
    }
  }

  /// The same for one that was pulled over others.
  func join(_ id: Mark.ID, during gesture: Packet.Gesture) {
    guard let mark = packet.page(with: id)?[id] else { return }
    change { try join(mark, in: &$0, during: gesture) }
  }

  /// Makes one highlight out of this one and those of its colour that reach into it, and takes away
  /// what lies under it. Two would look like a colour that isn't there, and would have to be taken
  /// away one by one.
  private func join(
    _ mark: Mark, in packet: inout Packet, during gesture: Packet.Gesture
  ) throws {
    guard let page = packet.page(with: mark.id), let words = mark.highlight else { return }
    var mark = mark
    let others = page.marks.filter { $0.id != mark.id && $0.highlight != nil }
    if let text = texts.text(on: page), var letters = text.letters(under: words) {
      var same = others.filter { $0.ink == mark.ink }.compactMap(\.highlight)
        .compactMap(text.letters(under:))
      while let next = same.firstIndex(where: letters.overlaps) {
        let more = same.remove(at: next)
        letters = min(letters.lowerBound, more.lowerBound)..<max(letters.upperBound, more.upperBound)
      }
      if let all = text.highlight(of: letters, except: page.blackAreas) {
        mark.kind = .highlight(all)
        try packet.replace(mark, during: gesture)
      }
    }
    packet.delete(marks: others.filter(mark.isOver).map(\.id), during: gesture)
  }
}

extension Mark {
  /// Whether this highlight lies on all the words that another one lies on.
  fileprivate func isOver(_ other: Mark) -> Bool {
    guard let own = highlight, let words = other.highlight else { return false }
    return words.areas.allSatisfy { area in own.areas.contains { $0.holds(area) } }
  }
}

extension Page {
  var blackAreas: [CGRect] { marks.compactMap { $0.cover?.area } }
}

extension DocumentModel {
  func wordsWereRead(on id: Page.ID) {
    let learned = learnWhatIsCovered()
    if !learned.isEmpty { showChange(learned, moves: false) }
    noteLean(of: id)
    labelsWereRead()
    // What its notes and its blanks are called may have waited for that.
    let (blanks, notes) = (known.blanksChange, known.notesChange)
    know([id])
    labelCame(on: id)
    guard wordSelection != nil || known.blanksChange != blanks || known.notesChange != notes else { return }
    desk?.handChanged()
  }
}
