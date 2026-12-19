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
    guard let page = page(found.page), let first = found.areas.first, let last = found.areas.last
    else { return }
    Task { [weak self, texts] in
      let text = await texts.text(of: page)
      guard !text.isEmpty, self?.wordSelection == nil,
        let (start, end) = Highlight([first, last], turn: page.turn).ends
      else { return }
      let (from, to) = (text.index(at: start), text.index(at: end))
      guard from < to else { return }
      self?.select(
        words: WordSelection(
          page: page.id, anchor: from..<from, head: WordPlace(page: page.id, index: to)))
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
    Task { [texts] in
      var pieces: [String] = []
      for (page, letters) in parts {
        pieces.append(await texts.text(of: page).text(of: letters, except: page.blackAreas))
      }
      use(Self.joined(pieces))
    }
  }

  // MARK: Marking them

  /// Puts the highlighter over the words that are selected, as one step.
  public func highlightSelectedWords() {
    let parts = selectedLetters
    guard !parts.isEmpty else { return }
    let isInHand = options.draw.shape == .highlighter
    let ink = isInHand ? options.draw.colour.ink : .yellow
    let known = parts.map { texts.text(on: $0.page) }
    wordSelection = nil
    guard known.contains(where: { $0 == nil }) else {
      return highlight(zip(parts, known).map { ($0.page, $1, $0.letters) }, ink)
    }
    Task { [texts, weak self] in
      var read: [(Page, PrintedText?, Range<Int>)] = []
      for (page, letters) in parts { read.append((page, await texts.text(of: page), letters)) }
      self?.highlight(read, ink)
    }
  }

  private func highlight(_ parts: [(Page, PrintedText?, Range<Int>)], _ ink: Mark.Ink) {
    let gesture = Packet.Gesture()
    change { packet in
      for (page, text, letters) in parts {
        guard let words = text?.highlight(of: letters, except: page.blackAreas) else { continue }
        try packet.add(Mark(.highlight(words), ink: ink), to: page.id, during: gesture)
      }
    }
  }
}

extension Page {
  var blackAreas: [CGRect] { marks.compactMap { $0.blackout?.area } }
}

extension DocumentModel {
  /// Whether what is in hand works with the words on a page.
  var worksWithWords: Bool {
    switch tool {
    case nil, .blackOut: true
    case .draw: options.draw.shape == .highlighter
    case .text, .fill, .sign: false
    }
  }

  func wordsWereRead(on id: Page.ID) {
    guard wordSelection != nil || page(id)?.hasBlackout == true else { return }
    desk?.handChanged()
  }
}
