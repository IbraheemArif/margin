import CoreGraphics
import MarginCore
import MarginUI
import Observation

// What the margin, its head, the toolbar and the menus have to know about the pages. It is kept for each page and worked
// out again only for those that something has changed, because a document can have thousands.

/// Something that was found on single pages, such as the blanks of each. Notes and numbers follow from it, so nobody can
/// change it without it being told which page that is about.
@MainActor
final class FoundOnPages<Value: Equatable> {
  private var values: [Page.ID: Value] = [:]
  private let tell: ([Page.ID]) -> Void

  init(_ tell: @escaping ([Page.ID]) -> Void) { self.tell = tell }

  subscript(page: Page.ID) -> Value? {
    get { values[page] }
    set {
      guard values[page] != newValue else { return }
      values[page] = newValue
      tell([page])
    }
  }

  var count: Int { values.count }

  func pages(where isWanted: (Value) -> Bool) -> [Page.ID] { values.filter { isWanted($0.value) }.map(\.key) }

  func removeAll() {
    let pages = Array(values.keys)
    values = [:]
    tell(pages)
  }
}

/// What there is to know about one page. It follows from the page and from what was read and said about it, and from
/// nothing else: what is in hand, and what the other pages say, comes on top of it wherever it is asked for.
struct PageFacts {
  /// Somebody has looked for blanks on it.
  var isRead = false
  /// There were none, and nobody has added one.
  var isBare = false
  /// Its blanks, with what the person said about them, and how the page looks that they are on.
  var blanks: [FormBlank] = []
  var look: Page.Look?
  /// Those of them with nothing in them, and among those the ones that somebody has to fill in. Which of these wait for
  /// this person depends on who signed on other pages: see `DocumentModel.waiting(on:_:)`.
  var empty: Set<FormBlank.ID> = []
  var unfilled: Set<FormBlank.ID> = []
  /// How many notes that makes. The boxes of a question have one together.
  var unfilledNotes = 0
  /// Those among them that somebody writes or ticks, in the order of reading. The first box of a question speaks for all
  /// of them, and lines to sign aren't among them. See `DocumentModel.stops(on:_:)`.
  var asked: [FormBlank.ID] = []
  /// Blanks with words printed for them that nobody has to fill in and that are empty.
  var spare: [FormBlank.ID] = []
  /// The lines to sign and the places for a date, which say together with those of all other pages whose is whose.
  var signing: [SigningPlace] = []
  /// Somebody is named at one of the lines.
  var namesSigners: Bool { signing.contains { $0.blank.signerHoldingBack != nil } }

  struct SigningPlace: Equatable {
    let blank: FormBlank
    /// On a line that is signed.
    let signature: Signature?
    let isUnfilled: Bool
    /// The names that somebody typed at it. Those that are printed there are the blank's.
    var typed: [String] = []
  }
  /// What is written in the others.
  var answers: [FormBlank.ID: String] = [:]
  /// There is something to fill in, or was before it was filled in.
  var hasBlanks = false

  var blackouts = 0
  /// Where they lie, for telling after a change which of them is new there or has gone.
  var black: [Mark.ID: CGRect] = [:]
  /// How many of them are black because the app found something there, and not because somebody saw it.
  var found = 0
  /// Anything was put on it, also on a part that was cut off.
  var isMarked = false
  var hasAnswers = false
  var hasRemark = false
  var hasBookmark = false

  /// The notes about it that nothing changes but the page itself.
  var held: PageNotes?
  var own: PageNotes?
  var comments: PageNotes?
  var crooked: PageNotes?

  /// Whether some of its blanks have to be filled in.
  var asks: Bool { blanks.contains { !$0.isOptional } }
}

/// Some notes about one page. As long as they say the same they are the same object, so whoever shows them sees at once
/// that there is nothing to do.
final class PageNotes {
  let page: Page.ID
  let facts: [NoteFact]
  /// As the margin has them, without their places.
  private(set) lazy var shown = facts.map(\.note)

  /// Nil if there are none.
  init?(_ facts: [NoteFact], on page: Page.ID) {
    guard !facts.isEmpty else { return nil }
    (self.page, self.facts) = (page, facts)
  }

  func saysTheSame(as other: PageNotes?) -> Bool { other.map { $0 === self || $0.facts == facts } ?? false }
}

/// What is known of all pages that are sent.
@MainActor
@Observable
final class KnownPages {
  /// How many pages there are of each kind, and how many notes and black areas on all of them.
  struct Totals: Equatable {
    var pages = 0
    var read = 0
    var bare = 0
    var withBlanks = 0
    var asking = 0
    var unfilled = 0
    var unfilledNotes = 0
    var asked = 0
    var spare = 0
    var namingSigners = 0
    var blackouts = 0
    var withFound = 0
    var found = 0
    var marked = 0
    var withAnswers = 0
    var withRemark = 0
    var withOwn = 0
    var commented = 0
    var crooked = 0

    fileprivate mutating func count(_ facts: PageFacts, _ way: Int) {
      func one(_ isSo: Bool) -> Int { isSo ? way : 0 }
      pages += way
      read += one(facts.isRead)
      bare += one(facts.isBare)
      withBlanks += one(facts.hasBlanks)
      asking += one(facts.asks)
      unfilled += one(!facts.unfilled.isEmpty)
      unfilledNotes += way * facts.unfilledNotes
      asked += way * facts.asked.count
      spare += way * facts.spare.count
      namingSigners += one(facts.namesSigners)
      blackouts += way * facts.blackouts
      withFound += one(facts.found > 0)
      found += way * facts.found
      marked += one(facts.isMarked)
      withAnswers += one(facts.hasAnswers)
      withRemark += one(facts.hasRemark)
      withOwn += one(facts.own != nil)
      commented += one(facts.comments != nil)
      crooked += one(facts.crooked != nil)
    }
  }

  /// What the views ask. It changes far less often than the numbers, and only then are they made again.
  struct Signs: Equatable {
    /// Something is to be filled in, by whomever.
    var isUnfilled = false
    var namesSigners = false
    var hasBlanks = false
    var hasFound = false
    var hasRemarks = false
    var hasComments = false
    var isCrooked = false
    var isMarked = false

    fileprivate init(_ totals: Totals) {
      isUnfilled = totals.unfilled > 0
      namesSigners = totals.namingSigners > 0
      hasBlanks = totals.withBlanks > 0
      hasFound = totals.withFound > 0
      hasRemarks = totals.withRemark > 0
      hasComments = totals.commented > 0
      isCrooked = totals.crooked > 0
      isMarked = totals.marked > 0
    }
  }

  /// Notes that nothing changes but their page, each kind from the first page to the last.
  struct Notes {
    fileprivate(set) var held: [PageNotes] = []
    fileprivate(set) var own: [PageNotes] = []
    fileprivate(set) var comments: [PageNotes] = []
    fileprivate(set) var crooked: [PageNotes] = []

    fileprivate enum Kind: CaseIterable {
      case held, own, comments, crooked

      func notes(_ facts: PageFacts) -> PageNotes? {
        switch self {
        case .held: facts.held
        case .own: facts.own
        case .comments: facts.comments
        case .crooked: facts.crooked
        }
      }

      var list: WritableKeyPath<Notes, [PageNotes]> {
        switch self {
        case .held: \.held
        case .own: \.own
        case .comments: \.comments
        case .crooked: \.crooked
        }
      }
    }
  }

  private(set) var signs = Signs(Totals())
  private(set) var totals = Totals()
  /// Goes up when something about blanks is different anywhere.
  private(set) var blanksChange = 0
  /// Goes up when something about a line to sign or a date is different, or the pages are. A letter that is typed anywhere
  /// else is no reason to ask again whose line is whose.
  private(set) var signingChange = 0
  /// Goes up when a blank waits that didn't before, when they come in another order, or when the pages are others. Whoever
  /// goes from one to the next has to look again only then, and not when one of them is done.
  @ObservationIgnored private(set) var askedChange = 0
  /// Goes up when a page or a bookmark has come, gone or moved.
  private(set) var contentsChange = 0
  /// Goes up when a note says something else, has come or gone, or stands beside another page.
  @ObservationIgnored private(set) var notesChange = 0
  @ObservationIgnored private var facts: [Page.ID: PageFacts] = [:]
  /// Kept until pages come to them or go. See `notes` and `pagesWithBlanks`.
  @ObservationIgnored private var orderedNotes: Notes?
  @ObservationIgnored private var orderedBlanks: [Page.ID]?
  /// How many pages were looked at until now. The tests count them.
  @ObservationIgnored private(set) var looks = 0

  subscript(page: Page.ID) -> PageFacts? { facts[page] }

  // MARK: Following the pages

  /// Looks at some pages again, and brings everything up to date that is known of all of them.
  ///
  /// - Parameters:
  ///   - isOther: Pages have come or gone, or lie in another order.
  ///   - place: Where a page is among the others.
  ///   - look: What there is to know about a page now. Nil if it isn't sent any more.
  func follow(
    _ changed: some Sequence<Page.ID>, isOther: Bool, place: (Page.ID) -> Int?, _ look: (Page.ID) -> PageFacts?
  ) {
    var totals = totals
    var (blanksAre, contentsAre, notesAre, signingIs) = (isOther, isOther, isOther, isOther)
    if isOther {
      (orderedBlanks, orderedNotes) = (nil, nil)
      askedChange += 1
    }
    for page in changed {
      looks += 1
      let old = facts[page]
      let new = look(page)?.keepingNotes(of: old)
      if let old { totals.count(old, -1) }
      if let new { totals.count(new, 1) }
      facts[page] = new
      if !PageFacts.areAlikeInBlanks(old, new) {
        blanksAre = true
        if old?.blanks.isEmpty != new?.blanks.isEmpty { orderedBlanks = nil }
        if !(new?.asked ?? []).comesInOrder(in: old?.asked ?? []) { askedChange += 1 }
      }
      if old?.signing ?? [] != new?.signing ?? [] { signingIs = true }
      if old?.hasBookmark ?? false != new?.hasBookmark ?? false { contentsAre = true }
      for kind in Notes.Kind.allCases {
        let (before, now) = (old.flatMap(kind.notes), new.flatMap(kind.notes))
        guard before !== now else { continue }
        notesAre = true
        // One of them only says something else, and takes the place of the one before.
        guard let now, before != nil, let index = orderedNotes?[keyPath: kind.list].index(of: page, place) else {
          orderedNotes = nil
          continue
        }
        orderedNotes?[keyPath: kind.list][index] = now
      }
    }
    if blanksAre { blanksChange += 1 }
    if signingIs { signingChange += 1 }
    if contentsAre { contentsChange += 1 }
    if notesAre { notesChange += 1 }
    if self.totals != totals { self.totals = totals }
    if case let signs = Signs(totals), self.signs != signs { self.signs = signs }
  }

  /// The chapters or the names of pages are different.
  func contentsAreOther() { contentsChange += 1 }

  /// Nothing of it is true any more, because another document takes the place of this one.
  func forget() {
    (facts, totals, orderedNotes, orderedBlanks) = ([:], Totals(), nil, nil)
    blanksChange += 1
    askedChange += 1
    signingChange += 1
  }

  // MARK: In order

  /// The pages with blanks, from the first to the last.
  func pagesWithBlanks(_ place: (Page.ID) -> Int?) -> [Page.ID] {
    // Whoever shows them has to hear when there are others.
    _ = blanksChange
    if let orderedBlanks { return orderedBlanks }
    let pages = inOrder(place) { !$0.blanks.isEmpty }.map(\.0)
    orderedBlanks = pages
    return pages
  }

  func notes(_ place: (Page.ID) -> Int?) -> Notes {
    if let orderedNotes { return orderedNotes }
    var notes = Notes()
    for (_, facts) in inOrder(place, { facts in Notes.Kind.allCases.contains { $0.notes(facts) != nil } }) {
      for kind in Notes.Kind.allCases {
        if let some = kind.notes(facts) { notes[keyPath: kind.list].append(some) }
      }
    }
    orderedNotes = notes
    return notes
  }

  private func inOrder(
    _ place: (Page.ID) -> Int?, _ isWanted: (PageFacts) -> Bool
  ) -> [(Page.ID, PageFacts)] {
    // Only the places are sorted. What is known of a page is a lot to carry around.
    var places: [(place: Int, page: Page.ID)] = []
    for (page, facts) in facts where isWanted(facts) { if let place = place(page) { places.append((place, page)) } }
    return places.sorted { $0.place < $1.place }.compactMap { _, page in facts[page].map { (page, $0) } }
  }
}

extension [PageNotes] {
  /// Where the notes of a page are. They lie in the order of the pages, so half of them can be ruled out with each look.
  fileprivate func index(of page: Page.ID, _ place: (Page.ID) -> Int?) -> Int? {
    guard let goal = place(page) else { return nil }
    var (low, high) = (0, count)
    while low < high {
      let middle = (low + high) / 2
      guard let here = place(self[middle].page) else { return nil }
      if here < goal { low = middle + 1 } else { high = middle }
    }
    return low < count && self[low].page == page ? low : nil
  }
}

extension PageFacts {
  fileprivate static func areAlikeInBlanks(_ old: PageFacts?, _ new: PageFacts?) -> Bool {
    let (old, new) = (old ?? PageFacts(), new ?? PageFacts())
    return old.empty == new.empty && old.unfilled == new.unfilled && old.answers == new.answers
      && old.hasBlanks == new.hasBlanks && old.look == new.look && old.blanks == new.blanks
  }

  /// The same, with the notes from before where they say the same.
  fileprivate func keepingNotes(of old: PageFacts?) -> PageFacts {
    guard let old else { return self }
    var facts = self
    if let held, held.saysTheSame(as: old.held) { facts.held = old.held }
    if let own, own.saysTheSame(as: old.own) { facts.own = old.own }
    if let comments, comments.saysTheSame(as: old.comments) { facts.comments = old.comments }
    if let crooked, crooked.saysTheSame(as: old.crooked) { facts.crooked = old.crooked }
    return facts
  }
}

extension Array where Element: Equatable {
  /// Whether all of these are in another list in the same order, whatever else is between them there.
  fileprivate func comesInOrder(in others: [Element]) -> Bool {
    var rest = others[...]
    return allSatisfy { element in
      guard let index = rest.firstIndex(of: element) else { return false }
      rest = rest[(index + 1)...]
      return true
    }
  }
}
