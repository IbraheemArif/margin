import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import os

// Finding what is private, looking at it, and only then blacking it out.

/// What was found, and what of it will be covered.
struct Hiding: Equatable {
  /// Page by page, in the order it is read.
  var found: [PrivatePlace] = []
  var kinds = Set(PrivateKind.allCases.filter(\.isUsuallyPrivate))
  /// Places that stay as they are although their kind goes.
  var spared: Set<Int> = []
  /// How much was looked through, or nil when all of it was.
  var progress: Double? = 0
  /// How many of each kind there are on the pages that were read so far, once it has taken a while. A few more turn up
  /// at the end, because then the names of the whole document are known.
  var soFar: [PrivateKind: Int]?
  /// Pages that couldn't be looked through, although they may have words on them.
  var unread: [Page.ID] = []
  /// Where the keys are, also if its kind is switched off meanwhile.
  var reached: Int?

  /// The place in hand, if it is marked on its page.
  var inHand: Int? { reached.flatMap { isMarked($0) ? $0 : nil } }

  /// Whether it can be covered or spared. A kind that isn't wanted isn't shown.
  func isMarked(_ index: Int) -> Bool { found.indices.contains(index) && kinds.contains(found[index].kind) }

  func isCovered(_ index: Int) -> Bool { kinds.contains(found[index].kind) && !spared.contains(index) }

  var covered: [PrivatePlace] { found.indices.filter(isCovered).map { found[$0] } }

  /// One of the places on a page that can be covered or spared.
  func index(at point: CGPoint, on page: Page.ID) -> Int? {
    found.indices.last { index in
      let place = found[index].place
      return place.page == page && kinds.contains(found[index].kind)
        && place.areas.contains { $0.insetBy(dx: -3, dy: -2).contains(point) }
    }
  }
}

extension [PrivatePlace] {
  /// How many black areas they make. What goes on in the next line makes two, and the margin counts them like that.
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
    labels = nil
    marginRule.ask()
    hiding = Hiding()
    desk?.handChanged()
    // Tab goes from place to place now, wherever the keyboard was.
    desk?.takeKeyboard()
    let pages = packet.pages
    hidingPages = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
    let (typed, known) = (typedPrivately, savedPrivately)
    hidingKind = Task { [engines, weak self] in
      let unread = OSAllocatedUnfairLock(initialState: [Page.ID]())
      let found = try? await PrivateKinds.places(
        in: pages, typed: typed, known: known, with: engines.pages,
        onPart: { part, soFar in
          Task { @MainActor in
            guard let done = self?.hiding?.progress, done < part else { return }
            self?.hiding?.progress = part
            self?.hiding?.soFar = soFar
          }
        }, onUnread: { id in unread.withLock { $0.append(id) } })
      guard !Task.isCancelled, let self, self.hiding != nil else { return }
      self.hiding?.unread = unread.withLock { $0 }
      self.show(found ?? [], of: pages)
    }
  }

  private func show(_ found: [PrivatePlace], of pages: [Page]) {
    let looks = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0.look) })
    let open = found.filter { item in
      guard let page = page(item.place.page), looks[page.id] == page.look else { return false }
      return !item.place.isHidden(under: page.blackAreas)
    }
    guard !open.isEmpty else {
      let unread = unreadPages
      endHiding()
      let words = Words.current.hiding
      let left = words.unread(unread)
      return say(
        words.none, left ?? words.noneMeans, kind: left == nil ? .notice : .problem, id: "hiding", isDanger: left != nil
      )
    }
    hiding?.found = open
    hiding?.progress = nil
    hiding?.soFar = nil
    // If nothing is found but dates, they are what somebody came for.
    if hiding?.covered.isEmpty == true { hiding?.kinds = Set(PrivateKind.allCases) }
    desk?.handChanged()
    if let first = hiding?.covered.first?.place, desk?.sees(first.page) != true {
      desk?.reveal(first.page, first.areas.first, isGentle: true)
    }
  }

  func endHiding() {
    guard hiding != nil else { return }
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
        guard let before = hidingPages[id], let now = page(id) else { return true }
        return ![now].showTheSame(as: [before])
      }
  }

  func toggleHiding(_ kind: PrivateKind) {
    finishLargeStep()
    guard var now = hiding else { return }
    if now.kinds.remove(kind) == nil {
      now.kinds.insert(kind)
      // Whoever asks for a kind again means all of it.
      now.spared = now.spared.filter { now.found[$0].kind != kind }
    }
    hiding = now
    desk?.handChanged()
  }

  func toggleHiding(at index: Int) {
    finishLargeStep()
    guard hiding?.found.indices.contains(index) == true else { return }
    if hiding?.spared.remove(index) == nil { hiding?.spared.insert(index) }
    // Whoever goes round with the keys goes on from what was pressed last.
    if hiding?.reached != nil { hiding?.reached = index }
    desk?.handChanged()
  }

  /// Tab: goes to the next place that is marked, or back one. The first is on the page in view. Returns false if there
  /// is none any more.
  func goToPrivatePlace(backwards: Bool) -> Bool {
    guard let hiding else { return false }
    let marked = hiding.found.indices.filter(hiding.isMarked)
    let next: Int?
    if let reached = hiding.reached {
      next = backwards ? marked.last { $0 < reached } : marked.first { $0 > reached }
    } else if backwards {
      next = nil
    } else {
      let here = currentPage.flatMap { packet.index(of: $0) } ?? 0
      next = marked.first { (packet.index(of: hiding.found[$0].place.page) ?? 0) >= here } ?? marked.first
    }
    goToPrivatePlace(next)
    return next != nil
  }

  func goToPrivatePlace(_ index: Int?) {
    guard hiding != nil else { return }
    if hiding?.reached != index {
      hiding?.reached = index
      desk?.handChanged()
    }
    guard let index, let place = hiding?.found[index].place, let first = place.areas.first else { return }
    desk?.reveal(place.page, place.areas.dropFirst().reduce(first) { $0.union($1) }, isGentle: true)
  }

  /// Covers everything that was chosen, in one step. Each has its note in the margin then, where it can be put back.
  func hideWhatWasFound() {
    // Pressed twice, it is done once.
    finishLargeStep()
    guard let places = hiding?.covered, !places.isEmpty else { return }
    let unread = unreadPages
    // The places stay marked until all of them are black. Whoever closes the list before that has pressed the button all
    // the same, and what takes it back is Undo.
    change(many: places.areaCount) { [weak self] in
      self?.forgetHiding()
    } _: { packet in
      try Self.cover(places, in: &packet)
    } then: { [weak self] in
      if $0 != nil { self?.didHide(places, besides: unread) }
    }
  }

  nonisolated private static func cover(_ places: [PrivatePlace], in packet: inout Packet) throws {
    let gesture = Packet.Gesture()
    for (kind, place) in places.map({ ($0.kind, $0.place) }) {
      for (index, area) in place.areas.enumerated() {
        // Each has its own note, and is looked for by itself wherever else it may be written.
        let text = place.text(inArea: index)
        // What was typed has a frame of its own, and is known from itself. Print needs some room for the tails of its
        // letters.
        let cover = place.mark == nil ? Cover.over(area, text: text) : Cover(area: area)
        try packet.add(
          .blackout(cover.area, text: cover.text, reason: kind.rawValue), to: place.page, during: gesture)
      }
    }
  }

  /// - Parameter unread: The pages that nobody could look through.
  private func didHide(_ places: [PrivatePlace], besides unread: [Int]) {
    let words = Words.current.hiding
    // The black can be seen, and the margin says to read the pages once more.
    if let left = words.unread(unread) {
      say(words.done(places.areaCount), left, kind: .problem, id: "hiding", isDanger: true)
    } else if !marginIsOpen {
      say(words.done(places.areaCount), words.readAgain, id: "hiding")
    }
  }

  /// The pages that couldn't be looked through, by the numbers they have now.
  private var unreadPages: [Int] { (hiding?.unread ?? []).compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted() }

  /// What was written on the pages, also in blanks. A blank says what it asked for.
  private var typedPrivately: [PrivateKinds.Typed] {
    packet.pages.flatMap { page -> [PrivateKinds.Typed] in
      let blanks = known[page.id]?.blanks ?? []
      return page.marks.compactMap { mark in
        switch mark.kind {
        case .text(let note):
          return PrivateKinds.Typed(page: page.id, mark: mark.id, text: note.text, area: mark.frame)
        case .answer(let answer):
          guard case .letters = answer.place else { return nil }
          let blank = blanks.first { $0.id == answer.blank }
          let kind = blank?.date != nil ? .date : blank?.detail.map(Self.kind)
          return PrivateKinds.Typed(
            page: page.id, mark: mark.id, text: answer.value, area: mark.frame, kind: kind, asked: blank?.name)
        default: return nil
        }
      }
    }
  }

  /// What somebody saved about themselves is private wherever it stands.
  private var savedPrivately: [PrivateKinds.Known] {
    DetailKind.allCases.filter { $0 != .cityAndPostcode }.flatMap { kind in
      person.values(for: kind).map { PrivateKinds.Known(kind: Self.kind(of: kind), text: $0) }
    }
  }

  private static func kind(of detail: DetailKind) -> PrivateKind {
    switch detail {
    case .name, .givenName, .familyName: .name
    case .phone: .phone
    case .email: .email
    case .address, .city, .postcode, .cityAndPostcode: .address
    case .birthDate: .date
    }
  }
}
