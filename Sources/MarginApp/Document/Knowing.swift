import FormReading
import Foundation
import MarginCore
import MarginUI

// Working out what there is to know about a page, and what follows from all of them together. What it depends on tells by
// itself when it is different: the pages in `change`, the words of a page in `wordsWereRead`, and whatever else was found
// or said in `DocumentModel`, under *Read from the pages*. Nobody else has to think of it.

extension DocumentModel {
  /// Something about these pages is different.
  ///
  /// - Parameter isOther: Pages have come or gone, or lie in another order.
  func know(_ pages: some Sequence<Page.ID>, isOther: Bool = false) {
    known.follow(pages, isOther: isOther, place: { packet.index(of: $0) }) { id in packet.page(id).map(facts(of:)) }
  }

  /// All that is known about a page, from the beginning.
  func facts(of page: Page) -> PageFacts {
    var facts = PageFacts()
    let (found, added) = (blanks[page.id], blankChanges.added[page.id])
    facts.isRead = found != nil
    facts.isBare = found?.isEmpty == true && added == nil
    facts.comments = PageNotes(commentFacts(on: page), on: page.id)
    facts.crooked = PageNotes(crookedFacts(on: page), on: page.id)
    if !page.marks.isEmpty || !page.cutOff.isEmpty {
      facts.isMarked = true
      for mark in page.marks {
        if let blackout = mark.blackout {
          facts.blackouts += 1
          facts.black[mark.id] = blackout.area
          if blackout.kind != nil { facts.found += 1 }
        }
        if mark.answer != nil { facts.hasAnswers = true }
        if mark.remark != nil { facts.hasRemark = true } else if mark.isPlace { facts.hasBookmark = true }
      }
      if facts.blackouts > 0 { facts.held = PageNotes(heldFacts(on: page), on: page.id) }
      facts.own = PageNotes(ownFacts(on: page), on: page.id)
    }
    if found?.isEmpty == false || added?.isEmpty == false {
      facts.look = page.look
      facts.hasBlanks = added?.isEmpty == false
      take(blanks(on: page), on: page, into: &facts)
    }
    return facts
  }

  private func take(_ blanks: [FormBlank], on page: Page, into facts: inout PageFacts) {
    facts.blanks = blanks
    if facts.asks { facts.hasBlanks = true }
    facts.empty = Set(blanks.filter { isEmpty($0, on: page, among: blanks) }.map(\.id))
    let answered = Set(blanks.filter { !facts.empty.contains($0.id) }.compactMap(\.choice?.id))
    var asked: Set<String> = []
    for blank in blanks where !blank.isOptional && facts.empty.contains(blank.id) {
      if let choice = blank.choice, answered.contains(choice.id) { continue }
      facts.unfilled.insert(blank.id)
    }
    let typed = facts.isMarked ? namesTyped(on: page, among: blanks) : [:]
    facts.signing = blanks.filter { $0.kind == .signature || $0.date?.isPlain == true }.map { blank in
      PageFacts.SigningPlace(
        blank: blank, signature: signature(on: blank.id, of: page, among: blanks)?.nameWritten,
        isUnfilled: facts.unfilled.contains(blank.id), typed: typed[blank.id] ?? [])
    }
    for blank in blanks {
      // The first box of a question speaks for all of them.
      if let choice = blank.choice, !asked.insert(choice.id).inserted { continue }
      guard facts.unfilled.contains(blank.id) else { continue }
      facts.unfilledNotes += 1
      if blank.kind != .signature { facts.asked.append(blank.id) }
    }
    let own = Set((blankChanges.added[page.id] ?? []).map(\.id))
    facts.spare = blanks.filter { $0.isSpare && facts.empty.contains($0.id) && !own.contains($0.id) }.map(\.id)
    guard facts.isMarked else { return }
    for answer in page.marks.compactMap(\.answer) {
      if let blank = answer.blank, facts.answers[blank] == nil { facts.answers[blank] = answer.value }
    }
  }

  /// The pages with blanks, in their order.
  var blankPages: [Page.ID] { known.pagesWithBlanks { packet.index(of: $0) } }

  // MARK: What can be read

  /// What decides which words of a page can be read: how it lies, and what covers it and where.
  struct Readable: Equatable {
    let look: Page.Look
    let covers: [Mark.ID]
    let areas: [CGRect]

    init(_ page: Page) {
      look = page.look
      covers = page.marks.filter { $0.cover != nil }.map(\.id)
      areas = page.blackAreas
    }
  }

  /// Whether other words can be read after a change. The offer to cover the same elsewhere follows from that alone, and
  /// it can be about thousands of places, which nobody should go through for every step of a box that is moved.
  func canReadOtherWords(after changes: PageChanges) -> Bool {
    guard !offers.isEmpty else {
      readable = [:]
      return false
    }
    var isOther = changes.isOtherOrder
    for id in changes.pages {
      let now = page(id).map(Readable.init)
      if readable[id] != now { isOther = true }
      readable[id] = now
    }
    return isOther
  }

  // MARK: What is offered

  /// What all blanks together offer to do. A value is proposed once in a document, so what one page is offered depends on
  /// the others. It is kept until a blank, a saved detail or the day is another one.
  struct Offered {
    struct Key: Equatable {
      var blanks: Int
      /// What decides whose lines are whose.
      var signers: KeptSigners.Key
      var decided: Set<BlankPlace>
      var active: BlankPlace?
      var details: [DetailKind: [String]]
      var day: DateComponents
    }

    fileprivate(set) var key: Key?
    /// What is proposed for each blank that waits, in the order of reading, and the same for each page.
    fileprivate(set) var proposals: [(place: BlankPlace, value: String)] = []
    fileprivate(set) var onPages: [Page.ID: [FormBlank.ID: String]] = [:]
    /// The dates that are written with the lines that are signed all at once.
    fileprivate(set) var dates: [(place: BlankPlace, value: String)] = []
    /// How many dates wait that come with a signature, whoever's it is.
    fileprivate(set) var datesWithLines = 0
    /// The proposals without any of those.
    fileprivate(set) var fillable: [(place: BlankPlace, value: String)] = []

    /// What fits in the empty blanks of each page, as long as that page is as it is.
    fileprivate var fitting: [Page.ID: (look: PageBlanks, values: [FormBlank.ID: String])] = [:]
    /// The notes of the blanks that wait on each page, with what was proposed there.
    fileprivate var notes: [Page.ID: (look: PageBlanks, proposed: [FormBlank.ID: String], notes: PageNotes?)] = [:]
    /// What the names of blanks ask for. Reading that out of a name takes a while, and a long form has few names.
    fileprivate var asking: [String: [String]] = [:]
  }

  /// Where a value stands already or is proposed, so that nobody has to go through all of those places for the next blank
  /// that it fits. It says the same as `isAlike` with each of them.
  private struct Given {
    private let detail: DetailKind?
    private let asks: [String]
    /// Two of them ask for something else already, so no other blank is like all of them.
    private var isMixed = false
    private var areas: [Page.ID: [CGRect]] = [:]

    init(_ blank: FormBlank, asks: [String]) { (detail, self.asks) = (blank.detail, asks) }

    mutating func add(_ blank: FormBlank, asks: [String], on page: Page.ID) {
      if blank.detail != detail || asks != self.asks { isMixed = true }
      areas[page, default: []].append(blank.area)
    }

    func allows(_ blank: FormBlank, asks: [String], on page: Page.ID) -> Bool {
      !isMixed && blank.detail == detail && asks == self.asks
        && areas[page]?.contains { DocumentModel.areRows(blank.area, $0) } != true
    }
  }

  /// What the fitting values and the notes of a page depend on.
  struct PageBlanks: Equatable {
    let blanks: [FormBlank]
    let empty: Set<FormBlank.ID>
    let waiting: Set<FormBlank.ID>
    let look: Page.Look?

    init(_ facts: PageFacts, waiting: Set<FormBlank.ID>) {
      (blanks, empty, self.waiting, look) = (facts.blanks, facts.empty, waiting, facts.look)
    }
  }

  /// - Parameter decided: Blanks that were decided while going through. Whatever was left empty there may be proposed
  ///   further on.
  func offered(skipping decided: Set<BlankPlace>) -> Offered {
    let key = Offered.Key(
      blanks: known.blanksChange, signers: signersKey, decided: decided, active: activeBlank, details: person.every,
      day: Calendar.current.dateComponents([.year, .month, .day], from: .now))
    if keptOffer.key == key { return keptOffer }
    var new = Offered()
    if keptOffer.key?.details == key.details, keptOffer.key?.day == key.day {
      (new.fitting, new.notes) = (keptOffer.fitting, keptOffer.notes)
    }
    var asking = keptOffer.asking
    func asks(_ blank: FormBlank) -> [String] {
      if let known = asking[blank.name] { return known }
      let words = Blank.Purpose.telling(blank.name)
      asking[blank.name] = words
      return words
    }
    new.key = key
    let pages = blankPages.compactMap { id in known[id].map { (id, $0) } }
    var given: [String: Given] = [:]
    for (page, facts) in pages where !facts.answers.isEmpty {
      for blank in facts.blanks where blank.kind != .tick && blank.kind != .signature {
        guard let value = facts.answers[blank.id], !value.isEmpty else { continue }
        let asks = asks(blank)
        given[value.lowercased(), default: Given(blank, asks: asks)].add(blank, asks: asks, on: page)
      }
    }
    let (withLines, own) = (datesWithLines, Set(signers.ownDates))
    for (page, facts) in pages {
      let values = fitting(on: page, facts, &new)
      let waiting = waiting(on: page, facts)
      for blank in facts.blanks where blank.kind != .signature {
        let place = BlankPlace(page: page, blank: blank.id)
        let isWaiting = waiting.contains(blank.id)
        if isWaiting, withLines.contains(place) { new.datesWithLines += 1 }
        // Any date that is asked for can be today's for the blank in hand.
        guard let value = place == activeBlank ? suggestion(for: blank, at: place) : values[blank.id] else { continue }
        if facts.empty.contains(blank.id), own.contains(place) { new.dates.append((place, value)) }
        guard isWaiting, blank.kind != .tick, !decided.contains(place) else { continue }
        let key = value.lowercased()
        let asks = asks(blank)
        guard given[key]?.allows(blank, asks: asks, on: page) != false else { continue }
        given[key, default: Given(blank, asks: asks)].add(blank, asks: asks, on: page)
        new.proposals.append((place, value))
        new.onPages[page, default: [:]][blank.id] = value
      }
    }
    new.asking = asking
    new.fillable = new.proposals.filter { !withLines.contains($0.place) }
    keptOffer = new
    return new
  }

  /// The details that would fit in the blanks of a page, whichever of them is in hand.
  private func fitting(on page: Page.ID, _ facts: PageFacts, _ offered: inout Offered) -> [FormBlank.ID: String] {
    let look = PageBlanks(facts, waiting: facts.unfilled)
    if let known = offered.fitting[page], known.look == look { return known.values }
    var values: [FormBlank.ID: String] = [:]
    for blank in facts.blanks where facts.empty.contains(blank.id) && blank.kind != .tick && blank.kind != .signature {
      values[blank.id] = suggestion(for: blank, at: BlankPlace(page: page, blank: blank.id), isInHand: false)
    }
    offered.fitting[page] = (look, values)
    return values
  }

  /// The notes of everything that waits, page by page.
  var waitingNotes: [PageNotes] {
    let offered = offered(skipping: goingThrough?.decided ?? [])
    return blankPages.compactMap { page in
      guard let facts = known[page] else { return nil }
      let proposed = offered.onPages[page] ?? [:]
      guard activeBlank?.page != page else {
        return same(PageNotes(waitingFacts(on: page, facts, proposed), on: page), .waiting)
      }
      guard facts.unfilledNotes > 0 else { return nil }
      // A signature on another page can say that a line here is somebody else's.
      let look = PageBlanks(facts, waiting: waiting(on: page, facts))
      if let kept = keptOffer.notes[page], kept.look == look, kept.proposed == proposed { return kept.notes }
      let notes = PageNotes(waitingFacts(on: page, facts, proposed), on: page)
      keptOffer.notes[page] = (look, proposed, notes)
      return notes
    }
  }

  // MARK: Notes that something in hand changes

  /// Notes that are made anew each time, because they are about what is in hand.
  enum LooseNotes: Hashable {
    case waiting, writing, newRemark, chosenWords
    case difference(Int)
  }

  /// The same object as the last time if it still says the same.
  func same(_ new: PageNotes?, _ kind: LooseNotes) -> PageNotes? {
    guard let new else { return nil }
    if let old = looseNotes[kind], new.saysTheSame(as: old) { return old }
    looseNotes[kind] = new
    return new
  }
}

extension FormBlank {
  /// Words are printed for it, but nobody can tell from the page that it has to be filled in.
  var isSpare: Bool {
    guard isOptional, kind != .tick, kind != .signature else { return false }
    return name != Words.current.blanks.line && !name.isEmpty
  }
}
