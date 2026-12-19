import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Blanks and what is written in them.

extension DocumentModel {
  // MARK: Finding them

  /// Reads the pages that haven't been read yet, or look different since.
  func readNewPages() {
    let new = packet.pages.filter { readLooks[$0.id] != $0.look }
    guard !new.isEmpty else { return }
    for page in new { readLooks[page.id] = page.look }
    let before = reading
    // Reading hundreds of pages must not slow down drawing the one that is looked at.
    reading = Task(priority: .utility) { [engines, weak self] in
      await before?.value
      for page in new {
        guard !Task.isCancelled else { return }
        do {
          let found = try await engines.forms.blanks(on: page)
          self?.take(found, on: page.id)
        } catch { self?.readLooks[page.id] = nil }
      }
      self?.finishReading()
    }
  }

  private func take(_ found: [FormBlank], on page: Page.ID) {
    let before = blanks[page]
    guard before != found else { return }
    blanks[page] = found
    // Most pages have none, and saying so for each of five hundred would take a while.
    if before?.isEmpty == false || !found.isEmpty { desk?.handChanged() }
  }

  /// Filling is what a form is for, so its tool is picked up without being asked.
  private func finishReading() {
    guard tool == nil, selectedMarks.isEmpty, !hasSelectedWords, sheet == nil, !packet.canUndo,
      allBlanks.contains(where: { $0.blank.kind != .signature && !$0.blank.isOptional })
    else { return }
    tool = .fill
    desk?.handChanged()
  }

  /// The blanks on a page with what the person said about them.
  public func blanks(on page: Page.ID) -> [FormBlank] {
    let ignored = blankChanges.ignored[page] ?? []
    let found = (blanks[page] ?? []).filter { !ignored.contains($0.id) }
    guard let added = blankChanges.added[page],
      let place = packet.pages.first(where: { $0.id == page })?.fromFile
    else { return found }
    return found
      + added.map { blank in
        var blank = blank
        blank.area = blank.area.applying(place)
        return blank
      }
  }

  public func blank(at place: BlankPlace) -> FormBlank? {
    blanks(on: place.page).first { $0.id == place.blank }
  }

  var allBlanks: [(place: BlankPlace, blank: FormBlank)] {
    packet.pages.flatMap { page in
      blanks(on: page.id).map { (BlankPlace(page: page.id, blank: $0.id), $0) }
    }
  }

  // MARK: What is in them

  func page(_ id: Page.ID) -> Page? { packet.pages.first { $0.id == id } }

  /// The answer in a blank, if something was filled in.
  public func answer(in place: BlankPlace) -> Mark? {
    page(place.page)?.marks.first { $0.answer?.blank == place.blank }
  }

  /// Whether nothing was done about a blank yet.
  func isEmpty(_ blank: FormBlank, at place: BlankPlace) -> Bool {
    guard let page = page(place.page) else { return false }
    if blank.kind == .signature {
      let line = blank.area.insetBy(dx: -4, dy: -12)
      return !page.marks.contains { $0.isSignature && $0.frame.intersects(line) }
    }
    return !page.marks.contains { $0.answer?.blank == blank.id }
  }

  // MARK: Going from one to the next

  public func goToBlank(_ place: BlankPlace?, isGentle: Bool = true) {
    if typing != nil { endTyping() }
    // It may have been one that was added and left empty.
    let place = place.flatMap { blank(at: $0) == nil ? nil : $0 }
    if let place, tool != .fill, blank(at: place)?.kind != .signature { tool = .fill }
    letGo()
    activeBlank = place
    if let place, let blank = blank(at: place) {
      if blank.kind != .tick, blank.kind != .signature {
        typing = Typing(
          target: .blank(place), page: place.page, mark: answer(in: place)?.id ?? UUID())
        typingPace.rest()
      }
      desk?.handChanged()
      desk?.reveal(place.page, blank.area.insetBy(dx: -8, dy: -24), isGentle: isGentle)
    } else {
      desk?.handChanged()
    }
  }

  /// The next blank in reading order, and after the last one the first.
  public func goToNextBlank(backwards: Bool = false) {
    let all = allBlanks.map(\.place)
    guard !all.isEmpty else { return }
    var next = backwards ? all.count - 1 : 0
    if let active = activeBlank, let index = all.firstIndex(of: active) {
      next = (index + (backwards ? -1 : 1) + all.count) % all.count
    } else if let current = currentPage.flatMap({ packet.index(of: $0) }), !backwards {
      next =
        all.firstIndex { place in (packet.index(of: place.page) ?? 0) >= current } ?? 0
    }
    goToBlank(all[next])
  }

  // MARK: Filling them in

  /// Puts a value in a blank, as it was typed so far.
  func fill(_ place: BlankPlace, with value: String, during gesture: Packet.Gesture?) {
    guard let page = page(place.page), let blank = blank(at: place) else { return }
    let set = engines.forms.placement(of: value, in: blank, on: page)
    let existing = answer(in: place)
    change { packet in
      guard let letters = set.place else {
        if let existing { packet.delete(marks: [existing.id], during: gesture) }
        return
      }
      if let existing {
        try packet.setAnswer(of: existing.id, to: value, at: letters, during: gesture)
      } else {
        let answer = Answer(value, place: letters, area: blank.area, blank: blank.id)
        let id = typing?.target == .blank(place) ? typing?.mark : nil
        try packet.add(
          Mark(.answer(answer), id: id ?? UUID()), to: place.page, during: gesture)
      }
    }
  }

  /// Ticks a box, or takes the tick away. Only one of several boxes that answer one question keeps
  /// its tick.
  public func toggleTick(_ place: BlankPlace) {
    guard let blank = blank(at: place), blank.kind == .tick else { return }
    let gesture = Packet.Gesture()
    if let mark = answer(in: place) {
      change { $0.delete(marks: [mark.id], during: gesture) }
    } else {
      if let choice = blank.choice {
        let others = blanks(on: place.page).filter { $0.choice?.id == choice.id }
          .compactMap { answer(in: BlankPlace(page: place.page, blank: $0.id))?.id }
        if !others.isEmpty { change { $0.delete(marks: others, during: gesture) } }
      }
      fill(place, with: "✓", during: gesture)
    }
  }

  /// One of the person's details that would fit, unless something else was typed.
  public func suggestion(for blank: FormBlank, at place: BlankPlace) -> String? {
    guard let kind = blank.detail, let detail = person.details[kind], !detail.isEmpty else {
      return nil
    }
    let typed = answer(in: place)?.answer?.value ?? ""
    guard typed != detail, detail.lowercased().hasPrefix(typed.lowercased()) else { return nil }
    return detail
  }

  /// Fills in the suggested detail and goes to the next blank that waits.
  public func useSuggestion(at place: BlankPlace) {
    guard let blank = blank(at: place), let value = suggestion(for: blank, at: place) else {
      return
    }
    let wasActive = activeBlank == place
    typingPace.rest()
    fill(place, with: value, during: nil)
    if wasActive { goToNextBlank() } else { desk?.typedTextChanged() }
  }

  // MARK: Blanks that aren't, and others that are

  /// Says that an empty blank isn't one.
  public func ignore(_ place: BlankPlace) {
    guard let blank = blank(at: place), isEmpty(blank, at: place) else { return }
    endTyping()
    if let index = blankChanges.added[place.page]?.firstIndex(where: { $0.id == place.blank }) {
      blankChanges.added[place.page]?.remove(at: index)
    } else {
      blankChanges.ignored[place.page, default: []].insert(place.blank)
      let words = Words.current.typing
      say(words.notCounted(blank.name), button: Words.current.margin.putBack) { [weak self] in
        self?.countAgain(place)
      }
    }
    blanksChanged()
  }

  private func countAgain(_ place: BlankPlace) {
    guard blankChanges.ignored[place.page]?.remove(place.blank) != nil else { return }
    if blankChanges.ignored[place.page]?.isEmpty == true { blankChanges.ignored[place.page] = nil }
    blanksChanged()
  }

  private func blanksChanged() {
    // Something else is left to do than when it was sent.
    sentAt = nil
    desk?.handChanged()
    keepSoon()
  }

  /// Makes a blank where someone clicked with Fill and none was found. If someone said before that
  /// there is none, it is one again.
  public func addBlank(at point: CGPoint, on page: Page) {
    let ignored = blankChanges.ignored[page.id] ?? []
    if let blank = blanks[page.id]?.first(where: {
      ignored.contains($0.id) && $0.area.insetBy(dx: -2, dy: -2).contains(point)
    }) {
      let place = BlankPlace(page: page.id, blank: blank.id)
      countAgain(place)
      return goToBlank(place)
    }
    Task { [engines, weak self] in
      guard let found = try? await engines.forms.blank(at: point, on: page) else { return }
      self?.add(found, on: page)
    }
  }

  /// A blank someone added and then left empty is gone again. It can't be seen, so nobody could
  /// take it away.
  func forgetIfUnused(_ place: BlankPlace) {
    guard let index = blankChanges.added[place.page]?.firstIndex(where: { $0.id == place.blank }),
      answer(in: place) == nil,
      // What was undone may come back, and needs its blank.
      !packet.canRedo
    else { return }
    blankChanges.added[place.page]?.remove(at: index)
    keepSoon()
  }

  private func add(_ found: FormBlank, on page: Page) {
    var blank = found
    // Kept the way the file measures, so that it stays in its place when the page is turned.
    blank.area = blank.area.applying(page.fromFile.inverted())
    blankChanges.added[page.id, default: []].append(blank)
    keepSoon()
    goToBlank(BlankPlace(page: page.id, blank: blank.id))
  }
}
