import MarginCore
import MarginUI

extension DocumentModel {
  /// Whether these pages were all read, and there are blanks on them. Otherwise nothing can be said
  /// about what is left to fill in. Nobody looks for them on pages that are left out.
  func knowsBlanks(on pages: Set<Page.ID>) -> Bool {
    pages.contains { known[$0]?.asks == true } && pages.allSatisfy { known[$0]?.isRead == true }
  }
  /// The same for all pages.
  private var knowsAllBlanks: Bool { known.totals.asking > 0 && known.totals.read == known.totals.pages }

  /// The line of serif over the margin, and the soft one under it.
  public var head: MarginHead {
    if let headOfChoosing { return headOfChoosing }
    if let goingThrough { return headOnTheWay(goingThrough) }
    let words = Words.current.margin
    let count = waitingCount
    // The message about what was found is soon gone, and nobody may take that for all there is.
    let notLooked = hasFoundDetails ? Words.current.hiding.notLooked(pagesNotLookedThrough) : nil
    let held =
      hasFoundDetails
      ? notLooked ?? words.heldAndFound(heldDetailCount, heldPageCount) : words.held(heldDetailCount, heldPageCount)
    // Only a form that is filled in is ready. Of a letter nobody knows that, nor of what wasn't read.
    guard count > 0 || knowsAllBlanks else { return headWithoutBlanks(notLooked: notLooked, held: held) }
    let offers = headOffers
    let others = noteOnSigners(words)
    // What was found has to be read again, whatever else there is to do. Otherwise the reason fits what stands under it.
    let found = hasFoundDetails ? held : nil
    guard count > 0 else {
      let spare = spareLeft
      let detail = spare > 0 ? words.maybeNothing(spare) : words.done(hasSigned, leftEmptyCount())
      // What stays as it is comes under the button.
      let note = [found == nil ? held : nil, others].compactMap(\.self).joined(separator: " ")
      return MarginHead(
        title: spare > 0 ? words.stillEmpty(spare) : words.leftToFill(0), detail: found ?? detail, offers: offers,
        note: note.isEmpty ? nil : note, words: spare > 0 ? .toNext : .plain, isDone: spare == 0)
    }
    return MarginHead(
      title: words.leftToFill(count),
      detail: found ?? whyNext(offers.first?.id, count) ?? held ?? (count > 1 ? words.nextHint : words.oneHint),
      offers: offers, note: offers.contains { $0.id == .sign } ? others : nil, words: .toNext)
  }

  /// Nothing is known to be left to do. It says where the person is, or what was blacked out.
  private func headWithoutBlanks(notLooked: String?, held: String?) -> MarginHead {
    if hasFoundDetails {
      let words = Words.current.hiding
      // Once anything was put back, or something else is black too, nobody knows any more how many details that is.
      let isSo = blackedOut.map { $0.areas == heldDetailCount && $0.found == known.totals.found } == true
      return MarginHead(
        title: words.again,
        detail: notLooked ?? blackedOut.flatMap { isSo ? words.doneMeans($0.details, $0.places) : nil }
          ?? words.areBlack(heldDetailCount))
    }
    let words = Words.current.margin
    if saysNoBlanks { return MarginHead(title: words.noBlanks, detail: words.clickToWrite, words: .plain) }
    let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
    let detail = tool == .fill && looksForBlanks ? words.looksForBlanks : held ?? chapterInView ?? ""
    return MarginHead(title: words.position(page + 1, packet.pages.count), detail: detail)
  }

  // MARK: What it offers

  /// What the head of the margin offers to do at once.
  var headOffers: [MarginHead.Offer] {
    if let goingThrough { return headOnTheWay(goingThrough).offers }
    // One thing at a time has the filled button. The answer to a question can also be other work with other blanks.
    guard cropping == nil, question == nil, !offersWait else { return [] }
    let words = Words.current.margin
    let left = waitingCount
    var offers: [MarginHead.Offer] = []
    if stopsLeft > 0, !isOnlySigningLeft(left) {
      offers.append(MarginHead.Offer(id: .fillIn, title: words.goThrough(stopCount)))
    }
    if let sign = offerToSign(words) { offers.append(sign) }
    guard left == 0, knowsAllBlanks, offers.isEmpty else { return offers }
    guard spareLeft > 0 else { return [MarginHead.Offer(id: .send, title: Words.current.bar.send)] }
    let look = MarginHead.Offer(id: .goToSpare, title: words.goThrough(1))
    let leave = MarginHead.Offer(id: .leaveSpare, title: words.notNeeded, isQuiet: true)
    return activeBlank.map(isSpare) == true ? [leave] : [look, leave]
  }

  /// The reason for what is offered first, which stands right over it. Nil if it says nothing that isn't known already.
  func whyNext(_ offer: MarginHead.Offer.ID?, _ left: Int) -> String? {
    let words = Words.current.margin
    return switch offer {
    case .fillIn: words.detailsFit(fillable.count, left)
    case .sign: whySign(left, words)
    default: nil
    }
  }

  func take(_ offer: MarginHead.Offer.ID) {
    switch offer {
    case .fillIn: goThrough()
    case .useTheRest: useTheRest()
    case .stop: stopGoingThrough()
    case .sign: signAll()
    case .signHere:
      // Where several people sign and nobody knows who this is, the person clicks the line that is theirs.
      if signers.asksWhose { signAll() } else if let line = activeBlank { sign(.blank(line)) }
    case .send: send(aim: .send)
    case .goToSpare: goToSpare()
    case .leaveSpare: ignore(spares)
    case .notNeeded: ignoreChosen()
    case .chooseMore: chooseMoreNotes()
    case .chooseNone: chooseNoNotes()
    }
  }

  /// The words of the head were pressed: they lead to what they speak of.
  func followHead() {
    if goingThrough != nil, let place = activeBlank { return showInHand(place) }
    if waitingCount > 0 { goToNextWaiting() } else if spareLeft > 0 { goToSpare() }
  }

  /// The question about earlier work was answered. The button comes a moment later, and not under a hand that is still
  /// there.
  func letOffersWait() {
    offersWait = true
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(240))
      self?.offersWait = false
      self?.desk?.handChanged()
    }
  }

  // MARK: Filled in

  /// The person has signed somewhere.
  private var hasSigned: Bool { signers.hasSigned }

  /// How many blanks somebody has left empty on purpose, and that would wait otherwise. A question is one of them.
  ///
  /// - Parameter pages: Nil for all of them.
  func leftEmptyCount(on pages: Set<Page.ID>? = nil) -> Int {
    blankChanges.ignored.reduce(0) { count, page in
      guard packet.index(of: page.key) != nil, pages?.contains(page.key) != false else { return count }
      var asked: Set<String> = []
      return count
        + (blanks[page.key] ?? []).count { blank in
          !blank.isOptional && page.value.contains(blank.id)
            && blank.choice.map { asked.insert($0.id).inserted } ?? true
        }
    }
  }

  // MARK: What may need nothing

  /// Blanks with words printed for them that aren't counted. They are only spoken of once everything else is done, and
  /// each until somebody has been there.
  private var spares: [BlankPlace] {
    guard known.totals.spare > 0 else { return [] }
    return blankPages.flatMap { page in
      (known[page]?.spare ?? []).map { BlankPlace(page: page, blank: $0) }.filter { !looked.contains($0) }
    }
  }
  private var spareLeft: Int { known.totals.spare - looked.count(where: isSpare) }

  private func isSpare(_ place: BlankPlace) -> Bool { known[place.page]?.spare.contains(place.blank) == true }

  private func goToSpare() { if let first = spares.first { goToBlank(first) } }

  /// Somebody was at a blank and has seen that it may stay empty.
  func looked(at place: BlankPlace) { if isSpare(place) { looked.insert(place) } }
}
