import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import os

// Finding what is private, looking at it, and only then blacking it out.

/// Looking at what was found, and what of it will be covered.
struct Hiding: Equatable {
  /// All that was found, and what of it goes. Nil while the pages are read.
  var choice: PrivateChoice?
  /// How much was looked through, or nil when all of it was.
  var progress: Double? = 0
  /// How many pages were read so far.
  var pagesRead = 0
  /// How many of each kind there are on them, once it has taken a while. A few more turn up at the end, because then the
  /// names of the whole document are known.
  var soFar: [PrivateKind: Int]?
  /// Pages that couldn't be looked through, although they may have words on them.
  var unread: [Page.ID] = []
  /// The button was pressed, and what was chosen is being blacked out.
  var isGoing = false
  /// Kinds that begin off and were opened.
  var open: Set<PrivateKind> = []
  /// The place that was gone to last, and for which detail. It keeps its place also if nothing of its kind is wanted.
  private(set) var reached: Int?
  private(set) var detail: Int?
  /// Its line says which of its places that is, until something is ticked: then it says how many of them go.
  private(set) var saysWhich = false

  /// Each place once, in the order of the pages.
  var found: [PrivatePlace] { choice?.findings.places ?? [] }
  var covered: [PrivatePlace] { choice?.covered ?? [] }

  /// The place in hand, if it is marked on its page.
  var inHand: Int? { reached.flatMap { isMarked($0) ? $0 : nil } }
  /// The detail whose line is in hand.
  var detailInHand: Int? { inHand == nil ? nil : detail }

  /// Whether it can be covered or left as it is. A kind that isn't wanted isn't shown.
  func isMarked(_ place: Int) -> Bool {
    choice.map { $0.findings.places.indices.contains(place) && $0.isMarked(place, looking: saysWhich ? detail : nil) }
      ?? false
  }

  func isCovered(_ place: Int) -> Bool { choice?.isCovered(place) ?? false }

  /// Those on a page.
  func places(on page: Page.ID) -> Range<Int> { choice?.findings.onPage[page] ?? 0..<0 }

  /// One of the places on a page that can be covered or left.
  func index(at point: CGPoint, on page: Page.ID) -> Int? {
    places(on: page).last { index in
      isMarked(index) && found[index].place.areas.contains { $0.insetBy(dx: -3, dy: -2).contains(point) }
    }
  }

  // MARK: Going there

  /// - Parameter detail: For whom. Without one it is the first who has it, or whoever was in hand.
  mutating func reach(_ place: Int?, of detail: Int? = nil) {
    reached = place
    guard let place, let choice else { return (self.detail, saysWhich) = (nil, false) }
    let owners = choice.findings.owners[place].map(\.detail)
    self.detail = detail ?? (owners.contains { $0 == self.detail } ? self.detail : owners.first)
    saysWhich = true
  }

  /// The next place of a detail, or the one before, and round again. The first time it is the first one.
  func next(of detail: Int, backwards: Bool) -> Int? {
    guard let findings = choice?.findings, findings.details.indices.contains(detail) else { return nil }
    let entries = findings.entries(of: detail)
    guard self.detail == detail, let here = entries.first(where: { findings.place($0) == reached }) else {
      return entries.first.map(findings.place)
    }
    let next = backwards ? here - 1 : here + 1
    return findings.place(entries.contains(next) ? next : backwards ? entries.upperBound - 1 : entries.lowerBound)
  }

  /// Which of its places was gone to, counted from 1.
  func position(of detail: Int) -> Int? {
    guard saysWhich, self.detail == detail, let findings = choice?.findings else { return nil }
    let entries = findings.entries(of: detail)
    return entries.first { findings.place($0) == reached }.map { $0 - entries.lowerBound + 1 }
  }

  // MARK: Choosing

  /// In its place, because a copy of a hundred thousand ticks takes a while.
  mutating func change(_ change: (inout Hiding) -> Void) { change(&self) }

  mutating func toggle(_ kind: PrivateKind) {
    saysWhich = false
    choice?.toggle(kind: kind)
  }

  mutating func take(only kind: PrivateKind) {
    saysWhich = false
    choice?.take(only: kind)
  }

  mutating func toggle(detail: Int) {
    saysWhich = false
    choice?.toggle(detail: detail)
  }

  mutating func toggle(place: Int) {
    choice?.toggle(place: place)
    // Whoever goes round with the keys goes on from what was pressed last.
    if reached != nil { reach(place) }
    saysWhich = false
  }
}

/// What was blacked out from the list last, for the head of the margin.
struct BlackedOut: Equatable {
  var details: Int
  var places: Int
  /// How many black areas there were then, and how many of them because of the list. With more or less of either it isn't
  /// true any more.
  var areas: Int
  var found: Int
}

extension [PrivatePlace] {
  /// How many black areas they make. What goes on in the next line makes two.
  var areaCount: Int { reduce(0) { $0 + $1.place.areas.count } }
}

extension DocumentModel {
  func beginHiding() {
    guard sheet == nil, hiding == nil else { return }
    // It looks for what is still to be covered then.
    finishLargeStep()
    endTyping()
    select(nil)
    leaveGrid()
    endCropping()
    takeLabels()
    marginRule.ask()
    hiding = Hiding()
    desk?.handChanged()
    // Tab goes from place to place now, wherever the keyboard was.
    desk?.takeKeyboard()
    let pages = packet.pages
    hidingPages = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
    let (typed, known) = (typedPrivately, savedPrivately)
    let (watermarks, left) = (Set(typed.filter(\.isWatermark).map(\.mark)), leftReadable)
    hidingKind = Task { [engines, packet, weak self] in
      let unread = OSAllocatedUnfairLock(initialState: [Page.ID]())
      let choice = await Self.lookFor(
        packet, typed: typed, watermarks: watermarks, known: known, left: left, with: engines.pages,
        onPart: { part, read, soFar in
          Task { @MainActor in
            guard let done = self?.hiding?.progress, done < part else { return }
            self?.hiding?.progress = part
            self?.hiding?.pagesRead = read
            self?.hiding?.soFar = soFar
          }
        }, onUnread: { id in unread.withLock { $0.append(id) } })
      guard !Task.isCancelled, let self, self.hiding != nil else { return }
      self.hiding?.unread = unread.withLock { $0 }
      self.show(choice)
    }
  }

  /// Away from the main thread, also the putting in order: a long document can have a hundred thousand places.
  nonisolated private static func lookFor(
    _ packet: Packet, typed: [PrivateFinder.Typed], watermarks: Set<Mark.ID>, known: [PrivateFinder.Known],
    left: LeftReadable, with reader: any PageReading,
    onPart: @escaping @Sendable (Double, Int, [PrivateKind: Int]?) -> Void,
    onUnread: @escaping @Sendable (Page.ID) -> Void
  ) async -> PrivateChoice {
    let pages = packet.pages
    let found = try? await PrivateFinder.details(
      in: pages, typed: typed, known: known, with: reader, onPart: onPart, onUnread: onUnread)
    let black = Dictionary(uniqueKeysWithValues: pages.filter { !$0.blackAreas.isEmpty }.map { ($0.id, $0.blackAreas) })
    let findings = PrivateFindings(found ?? [], on: pages.map(\.id), black: black, watermarks: watermarks)
    let before = left.known(
      in: findings, on: Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) }), isThere: packet.keeps)
    return PrivateChoice(findings, known: before)
  }

  private func show(_ choice: PrivateChoice) {
    guard !choice.findings.isEmpty || marginIsOpen else {
      let unread = unreadPages
      endHiding()
      let words = Words.current.hiding
      let left = words.unread(unread)
      return say(
        words.none + ".", left ?? words.noneMeans, kind: left == nil ? .notice : .problem, id: "hiding",
        isDanger: left != nil
      )
    }
    hiding?.choice = choice
    // If nothing is found but dates, they are what somebody came for.
    if !choice.findings.hasPrivate { hiding?.open = Set(PrivateKind.allCases) }
    hiding?.progress = nil
    hiding?.soFar = nil
    desk?.handChanged()
    if let first = choice.findings.places.indices.first(where: choice.isCovered).map({
      choice.findings.places[$0].place
    }),
      desk?.sees(first.page) != true
    {
      desk?.reveal(first.page, first.areas.first, isGentle: true)
    }
  }

  func endHiding() {
    guard hiding != nil else { return }
    if let choice = hiding?.choice { leftReadable.leave(choice, on: hidingPages) }
    forgetHiding()
    desk?.handChanged()
  }

  private func forgetHiding() {
    hidingKind?.cancel()
    hiding = nil
    hidingPages = [:]
  }

  /// The places that were found belong to the pages as they were. On one that was turned or cropped since they would
  /// cover something else, so whoever wants to go on looks for them again. Only their order may change.
  ///
  /// - Parameter changed: Those that something was done to. The others are as they were.
  func hidingIsOutdated(by changed: Set<Page.ID>) -> Bool {
    guard hiding != nil else { return false }
    return packet.pages.count != hidingPages.count
      || changed.contains { id in
        // One that is left out of the copy, and was when the search began, is none of its business.
        let now = packet.index(of: id).map { packet.pages[$0] }
        guard let before = hidingPages[id] else { return now != nil }
        return now.map { ![$0].showTheSame(as: [before]) } ?? true
      }
  }

  func toggleHiding(_ kind: PrivateKind) { chooseHiding { $0.toggle(kind) } }
  /// For somebody who only wants the account numbers gone.
  func takeInHiding(only kind: PrivateKind) { chooseHiding { $0.take(only: kind) } }
  func toggleHiding(at place: Int) {
    chooseHiding { if $0.found.indices.contains(place) { $0.toggle(place: place) } }
  }
  func toggleHiding(detail: Int) {
    chooseHiding { if $0.choice?.findings.details.indices.contains(detail) == true { $0.toggle(detail: detail) } }
  }

  private func chooseHiding(_ change: (inout Hiding) -> Void) {
    finishLargeStep()
    guard hiding?.choice != nil else { return }
    hiding?.change(change)
    desk?.handChanged()
  }

  /// Shows the details of a kind that begins off, or puts them away again.
  func openHiding(_ kind: PrivateKind) {
    guard hiding != nil else { return }
    if hiding?.open.remove(kind) == nil { hiding?.open.insert(kind) }
  }

  /// Tab: goes to the next place that is marked, or back one. The first is on the page in view. Returns false if there
  /// is none any more.
  func goToPrivatePlace(backwards: Bool) -> Bool {
    guard let hiding else { return false }
    let all = hiding.found.indices
    let next: Int?
    if let reached = hiding.reached {
      next =
        backwards ? all[..<reached].last(where: hiding.isMarked) : all[(reached + 1)...].first(where: hiding.isMarked)
    } else if backwards {
      next = nil
    } else {
      let here = currentPage.flatMap { packet.index(of: $0) } ?? 0
      let below = packet.pages[here...].lazy.compactMap { hiding.places(on: $0.id).first(where: hiding.isMarked) }.first
      next = below ?? all.first(where: hiding.isMarked)
    }
    goToPrivatePlace(next)
    return next != nil
  }

  /// The next place of a detail, from its line in the list.
  func goToPrivatePlace(of detail: Int, backwards: Bool = false) {
    guard let place = hiding?.next(of: detail, backwards: backwards) else { return }
    goToPrivatePlace(place, of: detail)
  }

  func goToPrivatePlace(_ index: Int?, of detail: Int? = nil) {
    guard hiding != nil else { return }
    hiding?.reach(index, of: detail)
    desk?.handChanged()
    guard let index, let place = hiding?.found[index].place, let first = place.areas.first else { return }
    desk?.reveal(place.page, place.areas.dropFirst().reduce(first) { $0.union($1) }, isGentle: true)
  }

  /// Covers everything that was chosen, in one step. Each has its note in the margin then, where it can be put back.
  func hideWhatWasFound() {
    // Pressed twice, it is done once.
    finishLargeStep()
    guard let choice = hiding?.choice, choice.coveredCount > 0 else { return }
    let chosen = choice.chosen
    let unread = unreadPages
    let before = (
      hiding: hiding, pages: hidingPages, blackedOut: blackedOut, searchedPages: searchedPages, left: leftReadable
    )
    // Thousands take a moment, and nobody should wonder whether the press was taken.
    hiding?.isGoing = true
    // The places stay marked until all of them are black. Whoever closes the list before that has pressed the button all
    // the same, and what takes it back is Undo.
    change(many: choice.coveredCount) { [weak self] in
      guard let self else { return }
      forgetHiding()
      // The head of the margin says it as soon as the pages are black.
      let areas = choice.coveredAreaCount
      // What is black from an earlier look belongs to other details, and nobody knows to how many.
      blackedOut =
        known.totals.found > 0
        ? nil
        : BlackedOut(details: chosen.details, places: chosen.places, areas: heldDetailCount + areas, found: areas)
      searchedPages = Set(before.pages.keys)
      leftReadable = before.left
      leftReadable.follow(choice, on: before.pages)
    } _: { packet in
      Self.cover(choice.covered, in: &packet)
    } then: { [weak self] done in
      guard let self, let (made, failed) = done else { return }
      if failed.isEmpty {
        leftReadable.made(made)
        return didHide(chosen, besides: unread)
      }
      // Nothing is black, so the list is there again as it was, with its ticks.
      (hiding, hidingPages) = (before.hiding, before.pages)
      (blackedOut, searchedPages, leftReadable) = (before.blackedOut, before.searchedPages, before.left)
      desk?.handChanged()
      let words = Words.current.hiding
      let pages = failed.keys.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted()
      say(
        words.failed,
        failed.values.allSatisfy { $0 == .tooManyMarks } ? words.areFull(pages) : words.cannotCover(pages),
        kind: .problem, id: "hiding", isDanger: true)
    }
  }

  /// Covers all of them, or nothing: whoever has pressed the button believes that all of it is black.
  ///
  /// - Returns: What each black area is over, and the pages on which something couldn't be covered, with the reason.
  nonisolated private static func cover(
    _ places: [PrivatePlace], in packet: inout Packet
  ) -> (made: [Mark.ID: LeftReadable.Place], failed: [Page.ID: Problem]) {
    let (before, gesture) = (packet, Packet.Gesture())
    var (made, failed): ([Mark.ID: LeftReadable.Place], [Page.ID: Problem]) = ([:], [:])
    for (kind, place) in places.map({ ($0.kind, $0.place) }) {
      for (index, area) in place.areas.enumerated() {
        // Each has its own note, and is looked for by itself wherever else it may be written.
        let text = place.text(inArea: index)
        // What was typed has a frame of its own, and is known from itself. Print needs some room for the tails of its
        // letters.
        let mark = place.mark.flatMap { packet.page(place.page)?[$0] }
        // A stamp and the words beside a page number are found under their black as print is.
        let isTyped = mark?.note != nil || mark?.answer != nil
        let letters = place.letters.indices.contains(index) ? [place.letters[index]].filter { !$0.isNull } : []
        let cover =
          place.mark == nil
          ? Cover(area: WordRange.black(over: area, letters: letters, runsUp: place.runsUp), text: text)
          : Cover(area: area, text: isTyped ? nil : text)
        let black = Mark.blackout(cover.area, text: cover.text, reason: kind.rawValue)
        do {
          try packet.add(black, to: place.page, during: gesture)
          made[black.id] = before.page(place.page).map { LeftReadable.Place(place, area: index, on: $0, kind) }
        } catch {
          failed[place.page] = error as? Problem ?? .unusableMark
        }
      }
    }
    if !failed.isEmpty { packet = before }
    return (made, failed)
  }

  /// Takes marks away by hand, and remembers what was black from the list: it is readable on purpose now.
  func uncovering(_ marks: [Mark.ID], _ work: () -> Void) {
    let black = marks.compactMap { id in
      packet.page(with: id).flatMap { page in
        page[id]?.blackout.flatMap { black in
          black.kind.map { (id: id, place: LeftReadable.Place(black.area, on: page, $0)) }
        }
      }
    }
    work()
    for (id, place) in black where !packet.keeps(id) {
      leftReadable.uncover(id, at: place, among: packet.pages.lazy.map(\.id))
    }
  }

  /// - Parameter unread: The pages that nobody could look through.
  private func didHide(_ chosen: PrivateList.Chosen, besides unread: [Int]) {
    let words = Words.current.hiding
    // The black can be seen, and the margin says to read the pages once more.
    if let left = words.unread(unread) {
      say(words.done(chosen.details, chosen.places), left, kind: .problem, id: "hiding", isDanger: true)
    } else if !marginIsOpen {
      say(words.done(chosen.details, chosen.places), words.readAgain, id: "hiding")
    }
  }

  /// The pages that couldn't be looked through, by the numbers they have now.
  var unreadPages: [Int] { (hiding?.unread ?? []).compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted() }

  /// The pages that are in the copy now and weren't when private details were looked for, by the numbers they have now. One
  /// that was left out then may say everything that is black on the others.
  var pagesNotLookedThrough: [Int] {
    guard let searchedPages else { return [] }
    return packet.pages.enumerated().filter { !searchedPages.contains($0.element.id) }.map { $0.offset + 1 }
  }

  /// What was written on the pages, also in blanks, on stamps and beside the page numbers. A blank says what it asked for.
  private var typedPrivately: [PrivateFinder.Typed] {
    // Without the numbers themselves, which aren't anybody's.
    let numbers = packet.labels.numbers?.wordsWithoutNumbers ?? ""
    var watermark: String?
    return packet.pages.flatMap { page -> [PrivateFinder.Typed] in
      let blanks = known[page.id]?.blanks ?? []
      var labels: [PrivateFinder.Typed] = []
      if let mark = page.number, numbers.contains(where: { $0.isLetter || $0.isNumber }) {
        labels.append(PrivateFinder.Typed(page: page.id, mark: mark.id, text: numbers, area: mark.frame))
      }
      // It says the same everywhere, so it is looked at once.
      if let mark = page.watermark, let text = mark.stampedText, watermark == nil {
        watermark = text
        labels.append(
          PrivateFinder.Typed(page: page.id, mark: mark.id, text: text, area: mark.frame, isWatermark: true))
      }
      return labels
        + page.marks.compactMap { mark in
          switch mark.kind {
          case .text(let note):
            return PrivateFinder.Typed(page: page.id, mark: mark.id, text: note.text, area: mark.frame)
          case .stamp(let stamp):
            return PrivateFinder.Typed(page: page.id, mark: mark.id, text: stamp.text, area: mark.frame)
          case .answer(let answer):
            guard case .letters = answer.place else { return nil }
            let blank = blanks.first { $0.id == answer.blank }
            let kind = blank?.detail.map(Self.kind) ?? (blank?.date != nil ? .date : nil)
            return PrivateFinder.Typed(
              page: page.id, mark: mark.id, text: answer.value, area: mark.frame, kind: kind, asked: blank?.name)
          default: return nil
          }
        }
    }
  }

  /// What somebody saved about themselves is private wherever it stands.
  private var savedPrivately: [PrivateFinder.Known] {
    DetailKind.allCases.filter { $0 != .cityAndPostcode }.flatMap { kind in
      person.values(for: kind).map { PrivateFinder.Known(kind: Self.kind(of: kind), text: $0) }
    }
  }

  private static func kind(of detail: DetailKind) -> PrivateKind {
    switch detail {
    case .name, .givenName, .familyName: .name
    case .phone: .phone
    case .email: .email
    case .address, .city, .postcode, .cityAndPostcode: .address
    case .birthDate: .birth
    }
  }
}
