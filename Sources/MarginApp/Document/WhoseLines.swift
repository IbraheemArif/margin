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
      signing: known.signingChange, names: person.wholeNames, isWhole: lookedThrough.isEmpty && unreadForms.isEmpty)
  }

  /// The answer from before if it is still right, and otherwise a new one.
  var currentSigners: KeptSigners {
    let key = signersKey
    if let kept = keptSigners, kept.key == key { return kept }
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
        // A name alone under some line is often only a caption.
        guard !blank.isOptional || !spot.isEmpty || blank.signer?.role != nil else { continue }
        lines.append(
          Signers.Line(
            place: place, signer: blank.signer, area: blank.area, isSigned: !spot.isEmpty, isOptional: blank.isOptional)
        )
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

  /// What the margin offers about signing, if a line waits.
  func offerToSign(_ words: Words.Margin) -> MarginHead.Offer? {
    let signers = signers
    guard !signers.waiting.isEmpty else { return nil }
    let isQuiet = !isOnlySigningLeft(waitingCount)
    guard !signers.own.isEmpty else { return MarginHead.Offer(id: .sign, title: words.sign, isQuiet: isQuiet) }
    let (count, hasDates) = (signers.own.count, !datesToSign.isEmpty)
    func title(as name: String?) -> String { words.signAll(count, hasDates, signers.hasBegun, name) }
    return MarginHead.Offer(
      id: .sign, title: title(as: signers.name), isQuiet: isQuiet,
      shorter: signers.name.map { name in
        MarginHead.Offer.Shorter(
          title: title(as: nil),
          note: [words.asSigner(name), noteOnSigners(words)].compactMap(\.self).joined(separator: " "))
      })
  }

  /// *Landlord and Witness stay empty.*
  func noteOnSigners(_ words: Words.Margin) -> String? {
    let names = signers.leavingEmpty
    return names.isEmpty ? nil : words.stayEmpty(names)
  }

  /// The reason for *Sign*, right over it.
  func whySign(_ left: Int, _ words: Words.Margin) -> String? {
    let signers = signers
    if signers.asksWhose, isOnlySigningLeft(left) {
      return signers.everybody.count > 1 ? words.signHere(signers.everybody) : words.notAllNamed
    }
    return signers.own.isEmpty == signers.waiting.isEmpty && signers.waiting.count == left
      ? words.signatureIsMissing(left) : nil
  }

  /// Nobody signs a form that is still empty.
  private func isOnlySigningLeft(_ left: Int) -> Bool {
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
    /// The names in *Yours*.
    var names: [String]
    /// No page is still to be looked through.
    var isWhole: Bool
  }

  let key: Key
  let signers: Signers
  /// The lines and dates of others that are still empty, page by page. They wait, but not for this person.
  fileprivate(set) var notWaiting: [Page.ID: Set<FormBlank.ID>] = [:]
  fileprivate(set) var notWaitingCount = 0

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
