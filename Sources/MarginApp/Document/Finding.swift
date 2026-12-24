import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Finding words: those that are printed on the pages, and those that someone wrote on them.

extension DocumentModel {
  /// The word that was looked for last stands in the field again, and the paper stays where it is.
  public func openFind() { openFind { [weak self] in self?.showWhereToGoOn() } }
  func closeFind() { find.isOpen = false }

  private func openFind(_ then: @escaping () -> Void) {
    guard !find.isOpen else { return }
    leaveGrid()
    let text = lastFind?.text ?? ""
    find = FindState(isOpen: true, text: text)
    if !text.isEmpty { look(for: text, then) }
  }

  public func setFind(_ state: FindState) {
    if state.isOpen, !find.isOpen { openFind() } else { find = state }
  }

  func findChanged(from old: FindState) {
    if find.isOpen, !find.text.isEmpty, !old.isOpen || old.text.isEmpty { marginRule.ask() }
    if find.isOpen != old.isOpen {
      foundListIsClosed = false
      findStart = nil
      if !find.isOpen { endFinding() }
      // Whoever opens it looks for the last word by itself.
      return
    }
    guard find.isOpen, find.text != old.text else { return }
    isBeforeFound = false
    foundPrinted = FoundWords()
    let text = find.text
    guard WordSearch(text) != nil else {
      finding?.cancel()
      foundPlaces = []
      find.result = .idle
      find.progress = nil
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
    // One that was only counted was never gone to.
    let last = isBeforeFound ? nil : currentFound
    if WordSearch(find.text) != nil { lastFind = (find.text, last) }
    foundPrinted = FoundWords()
    foundPlaces = []
    find.text = ""
    find.result = .idle
    find.progress = nil
    unsay(Self.unreadPages)
    saidUnread = false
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
    find.progress = nil
    let pages = packet.pages
    finding = Task { [engines, weak self] in
      if pause > .zero { try? await Task.sleep(for: pause) }
      guard !Task.isCancelled else { return }
      let found = (try? await engines.pages.search(for: text, in: pages)) ?? FoundWords()
      guard !Task.isCancelled, let self, self.find.text == text else { return }
      self.foundPrinted = found
      self.foundPlaces = self.everyFound
      if found.unread.isEmpty || !self.foundPlaces.isEmpty { done() }
      self.desk?.handChanged()
      if !found.unread.isEmpty { await self.lookThroughScans(for: text, done) }
      guard !Task.isCancelled, self.find.isOpen, self.find.text == text else { return }
      self.sayWhatIsUnread()
    }
  }

  /// Reads the pages that are only pictures, from the one in view on, and adds what is found there as it comes.
  private func lookThroughScans(for text: String, _ done: () -> Void) async {
    let here = currentPage.flatMap { packet.index(of: $0) } ?? 0
    let unread = Set(foundPrinted.unread)
    let scans = (packet.pages[here...] + packet.pages[..<here]).filter { unread.contains($0.id) }
    for (number, page) in scans.enumerated() {
      find.progress = Double(number) / Double(scans.count)
      _ = try? await engines.pages.words(on: page)
      let more = try? await engines.pages.search(for: text, in: [page])
      guard !Task.isCancelled, find.isOpen, find.text == text else { return }
      guard let more, more.unread.isEmpty else { continue }
      foundPrinted.unread.removeAll { $0 == page.id }
      foundPrinted.scans += more.scans
      guard !more.places.isEmpty else { continue }
      let (isFirst, current) = (foundPlaces.isEmpty, currentFound)
      foundPrinted.places += more.places
      foundPlaces = everyFound
      if isFirst { done() } else if let index = current.flatMap(foundPlaces.firstIndex) { showFound(index) }
      desk?.handChanged()
    }
    find.progress = nil
    if foundPlaces.isEmpty { done() }
  }

  // MARK: What was found

  public var currentFound: FoundPlace? {
    guard case .found(let current, _) = find.result, foundPlaces.indices.contains(current - 1)
    else { return nil }
    return foundPlaces[current - 1]
  }

  /// Page by page: what is printed, and then what was written there.
  private var everyFound: [FoundPlace] { found(on: packet.pages) }

  private func found(on pages: [Page]) -> [FoundPlace] {
    guard let search = WordSearch(find.text) else { return [] }
    let printed = Dictionary(grouping: foundPrinted.places, by: \.page)
    return pages.flatMap { page in
      guard printed[page.id] != nil || !page.marks.isEmpty else { return [FoundPlace]() }
      let all = (printed[page.id] ?? []) + page.marks.flatMap { written(in: $0, on: page, search) }
      // What is blacked out can't be read any more, and nobody should think that it can.
      let black = page.blackAreas
      guard !black.isEmpty else { return all }
      return all.filter { !$0.isHidden(under: black) }.map { place in
        // What stands beside it may be under black.
        var place = place
        (place.before, place.after) = ("", "")
        return place
      }
    }
  }

  private func written(in mark: Mark, on page: Page, _ search: WordSearch) -> [FoundPlace] {
    let text: String
    let places: TypingGeometry
    switch mark.kind {
    case .text(let note): (text, places) = (note.text, .note(note.letterPlaces))
    case .answer(let answer):
      text = answer.value
      let blank = known[page.id]?.blanks.first { $0.id == answer.blank }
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
  ///
  /// - Parameter changed: Those that something was done to.
  func followFound(isOtherPages: Bool, _ changed: Set<Page.ID>) {
    guard find.isOpen, case let text = find.text, WordSearch(text) != nil else { return }
    if !isOtherPages {
      // Nearly always nothing of what was found is on them.
      let now = Dictionary(grouping: found(on: changed.compactMap { page($0) }), by: \.page)
      let before = Dictionary(grouping: foundPlaces.filter { changed.contains($0.page) }, by: \.page)
      guard now != before else { return }
    }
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

  /// Whether there is another place to go to, also after Find was closed.
  var canFindMore: Bool { currentFound != nil || !find.isOpen && lastFind != nil }

  /// Goes to one of the places that were chosen from the list.
  func goToFound(_ index: Int) {
    guard foundPlaces.indices.contains(index) else { return }
    (findStart, isBeforeFound) = (nil, false)
    showFound(index)
    revealFound()
  }

  public func findStep(_ step: FindStep) {
    guard find.isOpen else {
      guard lastFind != nil else { return }
      return openFind { [weak self] in
        self?.showWhereToGoOn()
        self?.findStep(step)
      }
    }
    guard case .found(let current, let total) = find.result, total > 0 else { return }
    // The next word that is looked for begins where this leads.
    findStart = nil
    let way = step == .previous ? -1 : isBeforeFound ? 0 : 1
    isBeforeFound = false
    showFound((current - 1 + way + total) % total)
    revealFound()
  }

  /// Counts from the place where one was when Find was closed, if that is still in view. Otherwise the
  /// next one from here on is what comes next.
  private func showWhereToGoOn() {
    let last = lastFind?.place.flatMap { place in
      place.page == currentPage ? foundPlaces.firstIndex(of: place) : nil
    }
    showFound(last ?? firstFound)
    isBeforeFound = last == nil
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
    find.hasMore = foundPrinted.hasMore
  }

  private func revealFound() {
    desk?.handChanged()
    guard let place = currentFound else { return }
    leaveGrid()
    desk?.reveal(place.page, place.areas.first, isGentle: true)
  }

  /// The name of the message that says which pages can't be searched.
  private static let unreadPages = "unread"

  /// Someone who looks for a number before sending must not take a picture for a page without it, and has to know that
  /// one can be missed on a scan.
  private func sayWhatIsUnread() {
    let words = Words.current.selecting
    let isBlind = !foundPrinted.unread.isEmpty
    let pages = (isBlind ? foundPrinted.unread : foundPlaces.isEmpty ? foundPrinted.scans : [])
      .compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted()
    guard !pages.isEmpty else { return unsay(Self.unreadPages) }
    let isAll = pages.count == packet.pages.count
    let title = isBlind ? words.unread(pages, isAll) : words.areScans(pages, isAll)
    let detail = isBlind ? words.unreadDetail(pages.count) : words.areScansDetail
    if resay(Self.unreadPages, title, detail, button: nil) { return }
    // That a page can't be read is said once for as long as Find is open. That nothing was found on a scan is said of
    // every word, because the next one may be the number that matters.
    if isBlind, saidUnread { return }
    if isBlind { saidUnread = true }
    say(title, detail, kind: .problem, id: Self.unreadPages)
  }
}

extension FoundPlace {
  /// Whether nothing of it can be read any more.
  func isHidden(under black: [CGRect]) -> Bool {
    areas.allSatisfy { area in black.contains { $0.hides(area) } }
  }
}
