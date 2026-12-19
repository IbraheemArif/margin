import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Finding words: those that are printed on the pages, and those that someone wrote on them.

extension DocumentModel {
  public func openFind() { find.isOpen = true }
  func closeFind() { find.isOpen = false }

  public func setFind(_ state: FindState) { find = state }

  func findChanged(from old: FindState) {
    if find.isOpen != old.isOpen {
      findStart = nil
      if !find.isOpen { return endFinding() }
    }
    guard find.text != old.text else { return }
    foundPrinted = FoundWords()
    let text = find.text
    guard WordSearch(text) != nil else {
      finding?.cancel()
      foundPlaces = []
      find.result = .idle
      desk?.handChanged()
      return
    }
    // Every letter begins where the first one did, and not where a word led that was mistyped.
    if findStart == nil { findStart = currentPage }
    // Waits for the next letter, so that only the last word is looked for.
    look(for: text, after: .milliseconds(120)) { [weak self] in self?.goToFirstFound() }
  }

  private func endFinding() {
    finding?.cancel()
    let last = currentFound
    foundPrinted = FoundWords()
    foundPlaces = []
    find.text = ""
    find.result = .idle
    if let pictureHint, message?.id == pictureHint { message = nil }
    pictureHint = nil
    // What was found stays selected, so that it can be copied, marked or extended with the keys. But
    // someone who was typing goes on with that.
    if typing == nil, tool == nil || tool == .fill, let last { select(last) }
    desk?.handChanged()
  }

  private func look(
    for text: String, after pause: Duration = .zero, _ done: @escaping () -> Void
  ) {
    finding?.cancel()
    find.result = .looking
    let pages = packet.pages
    finding = Task { [engines, weak self] in
      if pause > .zero { try? await Task.sleep(for: pause) }
      guard !Task.isCancelled else { return }
      let found = (try? await engines.pages.search(for: text, in: pages)) ?? FoundWords()
      guard !Task.isCancelled, let self, self.find.text == text else { return }
      self.foundPrinted = found
      self.foundPlaces = self.everyFound
      done()
      self.sayWhatIsUnread()
      self.desk?.handChanged()
    }
  }

  // MARK: What was found

  public var currentFound: FoundPlace? {
    guard case .found(let current, _) = find.result, foundPlaces.indices.contains(current - 1)
    else { return nil }
    return foundPlaces[current - 1]
  }

  /// Page by page: what is printed, and then what was written there.
  private var everyFound: [FoundPlace] {
    guard let search = WordSearch(find.text) else { return [] }
    let printed = Dictionary(grouping: foundPrinted.places, by: \.page)
    return packet.pages.flatMap { page in
      (printed[page.id] ?? []) + page.marks.flatMap { written(in: $0, on: page, search) }
    }
  }

  private func written(in mark: Mark, on page: Page, _ search: WordSearch) -> [FoundPlace] {
    let text: String
    let places: TypingGeometry
    switch mark.kind {
    case .text(let note): (text, places) = (note.text, .note(note.letterPlaces))
    case .answer(let answer):
      text = answer.value
      let blank = blanks(on: page.id).first { $0.id == answer.blank }
      places = .answer(
        blank.map { engines.forms.placement(of: text, in: $0, on: page).carets } ?? [],
        area: answer.area)
    default: return []
    }
    return search.places(in: text).map { letters in
      let areas = places.areas(of: letters.location..<letters.upperBound)
      return FoundPlace(
        page: page.id, areas: areas.isEmpty ? [mark.frame] : areas,
        text: (text as NSString).substring(with: letters), mark: mark.id)
    }
  }

  /// The pages or the words on them are different. What was found follows, and the paper stays.
  func followFound(isOtherPages: Bool) {
    guard find.isOpen, case let text = find.text, WordSearch(text) != nil else { return }
    // The same place as before, counted on its page, because it may lie elsewhere on it now.
    let before = currentFound.map { place in
      (
        page: place.page,
        number: foundPlaces.prefix { $0 != place }.count { $0.page == place.page }
      )
    }
    let stay = { [weak self] in
      guard let self else { return }
      let here = foundPlaces.indices.filter { self.foundPlaces[$0].page == before?.page }
      let same = here.isEmpty ? nil : here[min(before?.number ?? 0, here.count - 1)]
      self.showFound(same ?? self.firstFound)
    }
    if isOtherPages {
      // Until they are read again nothing is lit in a wrong place.
      foundPlaces = []
      foundPrinted = FoundWords()
      look(for: text, stay)
    } else if case let places = everyFound, places != foundPlaces, find.result != .looking {
      foundPlaces = places
      stay()
    }
  }

  // MARK: Going there

  public func findStep(_ step: FindStep) {
    guard case .found(let current, let total) = find.result, total > 0 else { return }
    // The next word that is looked for begins where this leads.
    findStart = nil
    showFound((current - 1 + (step == .next ? 1 : -1) + total) % total)
    revealFound()
  }

  /// Begins where the person was when they opened Find, and not at the beginning of the document.
  private var firstFound: Int {
    let start = (findStart ?? currentPage).flatMap { packet.index(of: $0) } ?? 0
    return foundPlaces.firstIndex { (packet.index(of: $0.page) ?? 0) >= start } ?? 0
  }

  private func goToFirstFound() {
    showFound(firstFound)
    // Someone who has scrolled or clicked on the page meanwhile stays there.
    if findStart != nil { revealFound() }
  }

  private func showFound(_ index: Int) {
    let count = foundPlaces.count
    find.result = count == 0 ? .nothing : .found(current: index + 1, total: count)
  }

  private func revealFound() {
    desk?.handChanged()
    guard let place = currentFound else { return }
    desk?.reveal(place.page, place.areas.first, isGentle: true)
  }

  /// Someone who looks for a number before sending must not take a picture for a page without it.
  private func sayWhatIsUnread() {
    let pages = foundPrinted.unread.compactMap { packet.index(of: $0) }.map { $0 + 1 }
    guard !pages.isEmpty else {
      if let pictureHint, message?.id == pictureHint { message = nil }
      return
    }
    guard pictureHint == nil else { return }
    let words = Words.current.selecting
    pictureHint = mention(words.unread(pages, pages.count == packet.pages.count), words.unreadDetail(pages.count))
  }
}
