import FormReading
import Foundation
import MarginCore
import MarginUI

// What it means for the document whose line is whose: what is signed all at once, what is left to do, and what is said.

extension DocumentModel {
  /// See `Signers`.
  var signers: Signers { currentSigners.signers }

  /// What decides whose line is whose. As long as it is the same, so is the answer.
  var signersKey: KeptSigners.Key {
    KeptSigners.Key(
      signing: known.signingChange, names: person.wholeNames, signature: person.signatures.first?.id,
      isWhole: lookedThrough.isEmpty && unreadForms.isEmpty)
  }

  /// The answer from before if it is still right, and otherwise a new one.
  var currentSigners: KeptSigners {
    let key = signersKey
    if let kept = keptSigners, kept.key == key { return kept }
    let inUse = person.signatures.first.flatMap { Signature($0) }
    var lines: [Signers.Line] = []
    var dates: [Signers.DateLine] = []
    let pages = blankPages.compactMap { id in known[id].map { (id, $0.signing) } }.filter { !$0.1.isEmpty }
    for (page, places) in pages {
      for spot in places {
        let (blank, place) = (spot.blank, BlankPlace(page: page, blank: spot.blank.id))
        guard blank.kind == .signature else {
          dates.append(Signers.DateLine(place: place, area: blank.area))
          continue
        }
        let state: Signers.Line.State =
          spot.signature.map { inUse?.isSame(as: $0) == false ? .signedByAnother : .signed } ?? .empty
        // A name alone under some line is often only a caption.
        guard !blank.isOptional || state != .empty || blank.signer?.party != nil else { continue }
        lines.append(
          Signers.Line(
            place: place, signer: blank.signerHoldingBack, typed: spot.typed, area: blank.area, state: state,
            isOptional: blank.isOptional))
      }
    }
    var new = KeptSigners(key: key, signers: Signers(lines, dates: dates, names: key.names, isWhole: key.isWhole))
    if !new.signers.others.isEmpty {
      for (page, places) in pages {
        let others = places.filter(\.isUnfilled).map(\.blank.id).filter {
          new.signers.others.contains(BlankPlace(page: page, blank: $0))
        }
        guard !others.isEmpty else { continue }
        new.notWaiting[page] = Set(others)
        new.notWaitingCount += others.count
      }
    }
    // A date beside a line that may be somebody else's comes after the signature, which says whose it is.
    let left = new.signers.others.union(new.signers.datesOfWaiting.subtracting(new.signers.ownDates))
    for (page, places) in pages where !left.isEmpty {
      let dates = places.filter { $0.isUnfilled && $0.blank.kind != .signature }.map(\.blank.id)
      let passedBy = Set(dates.filter { left.contains(BlankPlace(page: page, blank: $0)) })
      guard !passedBy.isEmpty else { continue }
      new.noStops[page] = passedBy
      new.noStopCount += passedBy.count
    }
    keptSigners = new
    return new
  }

  /// The blanks of a page that wait for this person: those that are to be filled in, without the lines of others.
  func waiting(on page: Page.ID, _ facts: PageFacts) -> Set<FormBlank.ID> {
    guard let others = currentSigners.notWaiting[page] else { return facts.unfilled }
    return facts.unfilled.subtracting(others)
  }

  /// How many notes that makes.
  func waitingNotes(on page: Page.ID, _ facts: PageFacts) -> Int {
    facts.unfilledNotes - (currentSigners.notWaiting[page]?.count ?? 0)
  }

  /// Whether a line is for somebody else, or a date beside it. It isn't left to do then. Whoever clicks it anyway signs
  /// it all the same.
  func isSomebodyElses(_ blank: FormBlank, at place: BlankPlace) -> Bool {
    (blank.kind == .signature || blank.date != nil) && signers.others.contains(place)
  }

  /// The dates that are written with a signature, and so aren't proposed before.
  var datesWithLines: Set<BlankPlace> { signers.datesOfWaiting.union(signers.ownDates) }

  /// The lines that are for somebody else, or may be, with their dates. The last look only says that they are empty, and
  /// nobody is held up because of them. As long as nothing is signed, that is only what is certain.
  func signedByOthers(on pages: [Page]) -> Set<BlankPlace> {
    let signers = signers
    guard pages.contains(where: { $0.marks.contains(where: \.isSignature) }) else { return signers.others }
    return signers.others.union(signers.waiting).union(signers.datesOfWaiting)
      .subtracting(signers.own).subtracting(signers.ownDates)
  }

  /// Whether a blank is left to do for this person.
  func isWaiting(_ place: BlankPlace) -> Bool {
    known[place.page].map { waiting(on: place.page, $0).contains(place.blank) } ?? false
  }

  /// What the margin offers about signing, if a line waits.
  func offerToSign(_ words: Words.Margin) -> MarginHead.Offer? {
    let signers = signers
    guard !signers.waiting.isEmpty else { return nil }
    let isQuiet = !isOnlySigningLeft(waitingCount)
    guard !signers.own.isEmpty else { return MarginHead.Offer(id: .sign, title: words.sign, isQuiet: isQuiet) }
    let (count, hasDates) = (signers.own.count, !datesToSign.isEmpty)
    func title(as names: [String]) -> String { words.signAll(count, hasDates, signers.hasBegun, names) }
    return MarginHead.Offer(
      id: .sign, title: title(as: signers.names), isQuiet: isQuiet,
      shorter: signers.names.isEmpty
        ? nil
        : MarginHead.Offer.Shorter(
          title: title(as: []),
          note: [words.asSigner(signers.names), noteOnSigners(words)].compactMap(\.self).joined(separator: " ")))
  }

  /// *Landlord and Witness stay empty.*
  func noteOnSigners(_ words: Words.Margin) -> String? {
    let names = signers.left.others
    return names.isEmpty ? nil : words.stayEmpty(names)
  }

  /// The reason for *Sign*, right over it.
  func whySign(_ left: Int, _ words: Words.Margin) -> String? {
    let signers = signers
    if signers.asksWhose, isOnlySigningLeft(left) {
      // Several lines on a page for one party: only the person knows how many of them are theirs.
      if signers.left.more.count == 1, case let (party?, count) = signers.left.more[0],
        signers.knowsParty || signers.parties.count == 1
      {
        return words.linesFor(count, party, !signers.isUntouched)
      }
      return signers.parties.count > 1 && !signers.knowsParty ? words.signHere(signers.parties) : words.notAllNamed
    }
    return signers.own.isEmpty == signers.waiting.isEmpty && signers.waiting.count == left
      ? words.signatureIsMissing(left) : nil
  }

  /// Nobody signs a form that is still empty.
  func isOnlySigningLeft(_ left: Int) -> Bool {
    left <= signers.waiting.count + offered(skipping: goingThrough?.decided ?? []).datesWithLines
  }

  /// Somebody else signs here too, and nobody knows whose line is whose. The first line is shown, and the person clicks
  /// the one that is theirs.
  func goToLines() {
    guard let first = signers.waiting.first else { return }
    choose(.sign, opensPad: false)
    goToBlank(first)
  }
}

/// Whose line is whose, and for as long as what.
struct KeptSigners {
  struct Key: Equatable {
    /// See `KnownPages.signingChange`.
    var signing: Int
    /// The names in *Yours*, and the signature that is in use.
    var names: [String]
    var signature: StoredSignature.ID?
    /// No page is still to be looked through.
    var isWhole: Bool
  }

  let key: Key
  let signers: Signers
  /// The lines and dates of others that are still empty, page by page. They wait, but not for this person.
  fileprivate(set) var notWaiting: [Page.ID: Set<FormBlank.ID>] = [:]
  fileprivate(set) var notWaitingCount = 0
  /// Dates that going through passes by: those of others, and those beside lines that may be theirs.
  fileprivate(set) var noStops: [Page.ID: Set<FormBlank.ID>] = [:]
  fileprivate(set) var noStopCount = 0

  init(key: Key, signers: Signers) { (self.key, self.signers) = (key, signers) }
}

extension Person {
  /// The names that are kept, each from the first to the last word.
  var wholeNames: [String] {
    let names = values(for: .name)
    guard names.isEmpty, let given = details[.givenName], let family = details[.familyName] else { return names }
    return ["\(given) \(family)"]
  }
}
