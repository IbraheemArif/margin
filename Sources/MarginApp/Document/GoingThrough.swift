import FormReading
import Foundation
import MarginCore
import MarginUI

// Going through a form: every blank that waits for the person, one after another, up to the line to sign.

/// Where somebody is who goes through the blanks.
public struct GoingThrough: Equatable, Sendable {
  /// Every stop but the line to sign, in the order they are gone to: from the first one that was in view or below it to
  /// the last of the document, and then those above. What is done stays among them, so that each keeps its number.
  private(set) var stops: [BlankPlace] = []
  private var numbers: [BlankPlace: Int] = [:]
  /// Those that somebody has decided to leave as they are for now. They still wait, and aren't gone to again.
  var decided: Set<BlankPlace> = []
  /// What stands pale in the blank in hand until it is used. Once something else is typed there, it can take its place.
  var proposal: String?
  /// The same for the blanks before, for whoever comes back to one.
  var proposed: [BlankPlace: String] = [:]
  /// Which of them the one in hand is, from 1.
  var position = 1
  /// How many there are with the line to sign.
  var count = 0
  /// What was known of the blanks when the stops were listed.
  var seen: Seen?

  struct Seen: Equatable {
    /// See `KnownPages.askedChange`.
    var asked: Int
    var signers: KeptSigners.Key
  }

  mutating func list(_ places: [BlankPlace]) {
    stops = places
    numbers = Dictionary(places.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// Where a stop is among the others, from 0.
  func index(of stop: BlankPlace) -> Int? { numbers[stop] }

  /// The first one after another that is still to be gone to. After the last one come those from the beginning.
  func next(after index: Int, where waits: (BlankPlace) -> Bool) -> BlankPlace? {
    let order = stops[min(index + 1, stops.count)...] + stops[..<min(max(index, 0), stops.count)]
    return order.first { !decided.contains($0) && waits($0) }
  }
}

extension DocumentModel {
  // MARK: What it stops at

  /// What waits on a page and is written or ticked, in the order of reading. A question is one stop, which its first box
  /// stands for. Lines to sign and what belongs to others aren't among them, nor is a date beside a line that may be
  /// somebody else's: whose it is, only the signature says.
  func stops(on page: Page.ID, _ facts: PageFacts) -> [FormBlank.ID] {
    guard let others = currentSigners.noStops[page] else { return facts.asked }
    return facts.asked.filter { !others.contains($0) }
  }

  private func isStop(_ place: BlankPlace) -> Bool {
    known[place.page]?.unfilled.contains(place.blank) == true
      && currentSigners.noStops[place.page]?.contains(place.blank) != true
  }

  /// How many of them still wait.
  var stopsLeft: Int { known.totals.asked - currentSigners.noStopCount }

  /// The first line that is the person's own. As long as nobody can tell, the first one that can be.
  var lineToSign: BlankPlace? { signers.own.first ?? signers.waiting.first }

  /// How many stops there would be. All lines to sign are one, the last.
  var stopCount: Int { stopsLeft + (lineToSign == nil ? 0 : 1) }

  /// The stop that a blank belongs to. For the boxes of a question that is the first one.
  func stop(at place: BlankPlace) -> BlankPlace {
    guard let choice = blank(at: place)?.choice,
      let first = known[place.page]?.blanks.first(where: { $0.choice?.id == choice.id })
    else { return place }
    return BlankPlace(page: place.page, blank: first.id)
  }

  /// Nothing is left but the line to sign, and that is in hand.
  package var isAtLastStop: Bool {
    goingThrough != nil && stopsLeft == 0 && activeBlank.flatMap(blank(at:))?.kind == .signature
  }

  /// What stands pale in the blank in hand while going through, until it is used or something is typed there.
  var proposalInHand: (place: BlankPlace, value: String)? {
    guard let place = activeBlank, let value = goingThrough?.proposal, let blank = blank(at: place),
      isEmpty(blank, at: place)
    else { return nil }
    return (place, value)
  }

  /// What was proposed there and could take the place of what is typed.
  var insteadInHand: (place: BlankPlace, value: String)? {
    guard let place = activeBlank, let value = goingThrough?.proposal, let typed = answer(in: place)?.answer?.value,
      typed != value
    else { return nil }
    return (place, value)
  }

  // MARK: From one to the next

  /// Goes to the first blank that waits, at or below what is in view. Nothing is written until the person says so.
  public func goThrough() {
    hurry()
    endTyping()
    guard let first = firstStop() else { return }
    var through = GoingThrough()
    through.list([first])
    follow(&through)
    goingThrough = through
    // The paper has one size for all of the way.
    desk?.beginComingClose(to: closeStops(at: through.stops + [lineToSign].compactMap(\.self)))
    goToBlank(first)
  }

  private func firstStop() -> BlankPlace? {
    var first: BlankPlace?
    for page in blankPages {
      guard let facts = known[page] else { continue }
      let stops = Set(stops(on: page, facts))
      for blank in facts.blanks where stops.contains(blank.id) {
        let place = BlankPlace(page: page, blank: blank.id)
        first = first ?? place
        if desk?.isAboveView(page, blank.area) != true { return place }
      }
    }
    return first
  }

  /// *Stop*. What was done stays done.
  func stopGoingThrough() { endTyping() }

  /// Lists the stops again if any has come or the pages are others: from a page that was only read now, or because
  /// something was undone. Each goes to its place among the rest.
  private func follow(_ through: inout GoingThrough) {
    let seen = GoingThrough.Seen(asked: known.askedChange, signers: signersKey)
    if through.seen != seen {
      through.seen = seen
      list(&through)
    }
    through.count = through.stops.count + (lineToSign == nil ? 0 : 1)
    // In a blank that is no stop the number of the last one stays, but nobody is at the eighth of seven.
    through.position = min(through.position, max(through.count, 1))
  }

  private func list(_ through: inout GoingThrough) {
    let before = Dictionary(grouping: through.stops, by: \.page).mapValues { Set($0.map(\.blank)) }
    let pages = Set(blankPages).union(before.keys).compactMap { page in packet.index(of: page).map { ($0, page) } }
    var places: [BlankPlace] = []
    for (_, page) in pages.sorted(by: { $0.0 < $1.0 }) {
      let facts = known[page] ?? PageFacts()
      let waiting = Set(stops(on: page, facts))
      // What is done stays a stop, also a blank that isn't needed and isn't shown any more.
      let done = (before[page] ?? []).subtracting(facts.unfilled)
      guard !waiting.isEmpty || !done.isEmpty else { continue }
      for blank in (blanks[page] ?? []) + (blankChanges.added[page] ?? [])
      where waiting.contains(blank.id) || done.contains(blank.id) {
        places.append(BlankPlace(page: page, blank: blank.id))
      }
    }
    let first = through.stops.first { places.contains($0) }.flatMap(places.firstIndex(of:)) ?? 0
    through.list(Array(places[first...] + places[..<first]))
  }

  /// What going through shows at a blank, and which stop that is.
  func arriving(at place: BlankPlace, _ blank: FormBlank, _ through: GoingThrough) -> GoingThrough {
    var through = through
    follow(&through)
    let stop = stop(at: place)
    through.decided.remove(stop)
    if let index = through.index(of: stop) {
      through.position = index + 1
    } else if isAtLastStop {
      through.position = through.count
    }
    through.proposal = through.proposed[stop]
    if blank.kind == .tick || blank.kind == .signature {
      through.proposal = nil
    } else if isEmpty(blank, at: place) {
      // When something else happened, nobody knows. Return would write today, and nobody would look.
      let isKnown = blank.date?.isPlain != false
      through.proposal = isKnown ? offered(skipping: through.decided).onPages[place.page]?[place.blank] : nil
      through.proposed[stop] = through.proposal
    }
    return through
  }

  /// Return while going through: uses what is proposed, or keeps what was typed, and goes on to the next. It never signs.
  ///
  /// - Parameter uses: False for Tab, which leaves the blank as it is. It still waits then.
  public func goOnThrough(using uses: Bool = true) {
    guard let place = activeBlank, goingThrough != nil, !uses || !isAtLastStop else { return }
    if uses, let proposed = proposalInHand { return use(proposed.value, in: place) }
    goToNextStop(after: stop(at: place))
  }

  /// Writes a value in the blank in hand, also in the place of what is typed there, and goes on to the next.
  func use(_ value: String, in place: BlankPlace) {
    // What has no room is refused and said, and the person stays to type something shorter.
    guard write(value, in: place) else { return }
    if let blank = blank(at: place), let kind = blank.detail, blank.date == nil { person.prefer(value, as: kind) }
    goToNextStop(after: stop(at: place))
  }

  /// Delete in an empty blank, and *Leave empty*: nothing belongs there, as the small cross says it.
  public func leaveEmpty() {
    guard let place = activeBlank, goingThrough != nil, !isAtLastStop else { return }
    ignore(place)
    letterTakenAt = .now
  }

  /// Whether Delete in an empty blank means that nothing belongs there. Whoever takes back a word presses it once too
  /// often, and that says nothing about this blank or the next: only after a pause, or once something else was pressed.
  func deleteLeaves() -> Bool {
    guard let last = letterTakenAt, Date.now.timeIntervalSince(last) < Self.deletePause else { return true }
    letterTakenAt = .now
    return false
  }
  private static let deletePause: TimeInterval = 1

  /// - Parameters:
  ///   - here: The stop that is left. It may be gone from the page by now.
  ///   - last: Where that was, if it is.
  func goToNextStop(after here: BlankPlace, at last: CloseStop? = nil) {
    guard var through = goingThrough else { return }
    follow(&through)
    if isStop(here) { through.decided.insert(here) }
    goingThrough = through
    if let next = through.next(after: through.index(of: here) ?? index(before: here, in: through), where: isStop) {
      return goToBlank(next)
    }
    if stopsLeft == 0, activeBlank.flatMap(blank(at:))?.kind != .signature, let line = lineToSign {
      return goToBlank(line)
    }
    // The paper takes back its size, with the last blank still in view.
    if let last { desk?.endComingClose(.keeping(last)) }
    endTyping()
    let head = head
    desk?.announce(Words.current.margin.said(head.title, head.detail))
  }

  /// Shift-Tab while going through: back to the stop before, also to one that is done.
  func goBackThrough() {
    guard var through = goingThrough, let place = activeBlank else { return }
    follow(&through)
    goingThrough = through
    let here =
      isAtLastStop ? through.stops.count : through.index(of: stop(at: place)) ?? index(before: place, in: through) + 1
    if let before = through.stops[..<here].last(where: { blank(at: $0) != nil }) { goToBlank(before) }
  }

  /// Where a blank that is no stop lies among them: after which one, as one reads.
  private func index(before place: BlankPlace, in through: GoingThrough) -> Int {
    let order = allBlanks.map(\.place)
    guard let here = order.firstIndex(of: place) else { return through.stops.count }
    let before = Set(order[..<here])
    return through.stops.indices.last { before.contains(through.stops[$0]) } ?? through.stops.count - 1
  }

  /// Pages were read, or are others. The number follows, and nobody stays at a blank that is gone.
  func stopsMayBeOther() {
    guard var through = goingThrough else { return }
    let seen = GoingThrough.Seen(asked: known.askedChange, signers: signersKey)
    if through.seen == seen, activeBlank.flatMap(blank(at:)) != nil { return }
    guard let place = activeBlank, let blank = blank(at: place) else {
      // Its page is gone, or was read again and has other blanks.
      return endTyping()
    }
    let proposal = through.proposal
    through = arriving(at: place, blank, through)
    // What somebody is just looking at doesn't change under their eyes.
    if proposal != nil { through.proposal = proposal }
    if through != goingThrough { goingThrough = through }
  }

  // MARK: Questions

  /// A click on a box, wherever that is.
  func pressBox(_ place: BlankPlace) {
    guard goingThrough != nil else {
      // It isn't lit afterwards, so that the next key doesn't take the tick away again.
      endTyping()
      select(nil)
      return toggleTick(place)
    }
    let stop = stop(at: place)
    if let activeBlank, self.stop(at: activeBlank) == stop {
      if activeBlank != place { goToBox(place) }
    } else if goingThrough?.index(of: stop) != nil || isStop(stop) {
      goToBlank(place)
    }
    toggleTick(place)
  }

  /// A double click on the words of a box takes the word, as everywhere. What its first half did is taken back, as if it
  /// had never been.
  func takeBackTickByWords() {
    guard boxPressedByWords != nil else { return }
    change { $0.undo() }
  }

  /// The arrows go from box to box in a question, and tick none of them. Returns false if none is in hand.
  func goToOtherBox(isNext: Bool) -> Bool {
    guard goingThrough != nil, let place = activeBlank, let boxes = boxes(with: place),
      let here = boxes.firstIndex(where: { $0.id == place.blank })
    else { return false }
    let next = here + (isNext ? 1 : -1)
    if boxes.indices.contains(next) {
      goToBox(BlankPlace(page: place.page, blank: boxes[next].id))
      sayBox()
    }
    return true
  }

  private func goToBox(_ place: BlankPlace) {
    activeBlank = place
    hasStrayLetters = false
    desk?.handChanged()
    desk?.takeKeyboard()
  }

  /// The boxes of the question that one of them belongs to.
  private func boxes(with place: BlankPlace) -> [FormBlank]? {
    guard let choice = blank(at: place)?.choice else { return nil }
    return blanks(on: place.page).filter { $0.choice?.id == choice.id }
  }

  /// Delete at a question that has no tick means that none of its boxes is needed. Returns false for anything else.
  func leaveQuestionEmpty() -> Bool {
    guard goingThrough != nil, let place = activeBlank, let choice = blank(at: place)?.choice,
      !isAnswered(choice, on: place.page)
    else { return false }
    if deleteLeaves() { leaveEmpty() }
    return true
  }

  // MARK: The line to sign

  /// What is typed while a line to sign is in hand. Space signs it, but only as a key of its own: not right after somebody
  /// has come there, and never among letters. Returns false if it signs.
  ///
  /// - Parameter isLine: False for a question. Its boxes are ticked by whoever is quick at the keys, so only letters speak
  ///   against it there.
  func takesLetters(_ letters: String, isLine: Bool = true) -> Bool {
    if letters == " " {
      return hasStrayLetters
        || isLine && goingThrough != nil && Date.now.timeIntervalSince(arrivedAt) < Self.restAtLine
    }
    // Whoever sees nothing appear knows why, and whoever only hears has to be told once.
    if isLine, !hasStrayLetters { desk?.announce(Words.current.margin.isLineToSign) }
    hasStrayLetters = true
    return true
  }
  private static let restAtLine: TimeInterval = 0.5

  // MARK: Back

  /// Undo or Redo was about something in a blank. While going through, the hand goes there. Returns false if it was
  /// about anything else.
  ///
  /// - Parameters:
  ///   - before: What was known of the page.
  ///   - aside: The step, if it was about what is needed.
  func returnThrough(to page: Page.ID?, before: PageFacts?, aside: UUID?) -> Bool {
    guard goingThrough != nil else { return false }
    if let place = aside.flatMap({ blankSteps[$0] })?.places.first {
      if blank(at: place) != nil { goToBlank(stop(at: place)) } else { goToNextStop(after: place) }
      return true
    }
    guard let page, let before, let now = known[page] else { return false }
    let other = now.blanks.first {
      before.empty.contains($0.id) != now.empty.contains($0.id) || before.answers[$0.id] != now.answers[$0.id]
    }
    guard let other else { return false }
    let place = BlankPlace(page: page, blank: other.id)
    // Of a few letters that were taken back in the blank in hand, that already says it.
    if let activeBlank, stop(at: activeBlank) == stop(at: place) {
      showInHand(activeBlank)
    } else {
      goToBlank(place)
    }
    return true
  }

  /// Brings the paper close to the blank in hand, with its note. The letters go there from this moment, also while the
  /// paper is still on its way.
  func showInHand(_ place: BlankPlace) {
    // The one after it is drawn before anybody is there.
    let after = goingThrough.flatMap { through in
      through.index(of: stop(at: place)).flatMap { through.next(after: $0, where: isStop) }
    }
    let stops = closeStops(at: [place] + [after ?? lineToSign].compactMap(\.self))
    guard let here = stops.first else { return }
    // Nobody may have looked at these pages so far, and where a label is printed is known from the words.
    for page in stops.compactMap({ page($0.page) }) { texts.read(page) }
    labelAwaited = page(place.page).map(texts.isRead) == false ? place : nil
    desk?.beginComingClose(to: stops)
    desk?.comeClose(to: here, note: .blank(place), noteHeight: nil)
  }

  /// The words of a page are read. If the paper has gone to a blank there without knowing where its label is, it goes
  /// on so that both are in view. Whoever types already, or has moved the paper, keeps it where it is.
  func labelCame(on page: Page.ID) {
    guard let place = labelAwaited, place.page == page else { return }
    labelAwaited = nil
    guard goingThrough != nil, activeBlank == place, typedText.isEmpty, desk?.closeIsTheirs == false else { return }
    showInHand(place)
  }

  // MARK: What is said

  /// The head of the margin on the way.
  func headOnTheWay(_ through: GoingThrough) -> MarginHead {
    let words = Words.current.margin
    let stop = MarginHead.Offer(id: .stop, title: words.stop, isQuiet: true)
    if isAtLastStop {
      return MarginHead(
        title: words.onlySignatureLeft, detail: signers.asksWhose ? whySign(waitingCount, words) ?? "" : "",
        offers: [MarginHead.Offer(id: .signHere, title: words.sign), stop], words: .toNext)
    }
    let rest = fillable.count { $0.place != activeBlank }
    return MarginHead(
      title: words.progress(through.position, through.count), detail: keysInHand(words),
      // The one that is always there comes first, so that it never moves under the pointer.
      offers: [stop] + (rest > 1 ? [MarginHead.Offer(id: .useTheRest, title: words.useTheRest, isQuiet: true)] : []),
      words: .toNext)
  }

  /// What the keys do at the blank in hand.
  private func keysInHand(_ words: Words.Margin) -> String {
    if proposalInHand != nil { return words.returnUses }
    guard let place = activeBlank, let blank = blank(at: place) else { return "" }
    if blank.kind == .tick { return words.spaceTicks }
    let isBare = blank.kind != .signature && isEmpty(blank, at: place)
    // In a large blank Return begins a line as soon as something stands there.
    if blank.kind == .block { return isBare ? words.typeThenTab : words.tabGoesOn }
    return isBare ? words.typeThenReturn : words.returnGoesOn
  }

  /// For VoiceOver, which reads nothing by itself when the blank changes and the note stays where it is.
  func sayStop() {
    guard let through = goingThrough, let place = activeBlank, let blank = blank(at: place) else { return }
    let words = Words.current.margin
    let page = Words.current.pages.page((packet.index(of: place.page) ?? 0) + 1).lowercased()
    let name = blank.choice?.name ?? blank.name
    let where_ = words.stopSaid(name, page, through.position, through.count)
    if isAtLastStop {
      desk?.announce(
        [words.said(words.onlySignatureLeft, ""), words.said(where_, words.spaceSigns)].joined(separator: " "))
      return
    }
    let value: String? =
      if let boxes = boxes(with: place) { boxSaid(place, blank, among: boxes) } else {
        proposalInHand?.value ?? answer(in: place)?.answer?.value
      }
    let isBare = blank.kind != .signature && isEmpty(blank, at: place)
    let keys = keysInHand(words) + (isBare ? " " + words.deleteLeavesEmpty : "")
    desk?.announce(words.said([where_, value].compactMap(\.self).joined(separator: ", "), keys))
  }

  /// *Yes, box 1 of 2, not ticked*.
  private func sayBox() {
    guard let place = activeBlank, let blank = blank(at: place), let boxes = boxes(with: place) else { return }
    desk?.announce(boxSaid(place, blank, among: boxes))
  }

  private func boxSaid(_ place: BlankPlace, _ blank: FormBlank, among boxes: [FormBlank]) -> String {
    Words.current.margin.box(
      blank.name, (boxes.firstIndex { $0.id == blank.id } ?? 0) + 1, boxes.count, !isEmpty(blank, at: place))
  }

  /// A tick came or went with the space bar, and nothing on the screen says so by itself.
  func sayTick() { if goingThrough != nil { sayBox() } }
}
