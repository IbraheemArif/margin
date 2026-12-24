import FormReading
import Foundation
import MarginCore
import MarginUI

// What it means for the document whose line is whose: what is signed all at once, what is left to do, and what is said.

extension DocumentModel {
  /// See `Signers`. It is worked out when somebody asks for the first time after a page or a blank has changed.
  var signers: Signers {
    // Whoever shows it has to hear of those changes, also while it is kept.
    _ = (packet.pages.count, blanks.count, blankChanges.added.count, clearForms.count)
    let names = person.wholeNames
    if let kept = keptSigners, kept.names == names { return kept.signers }
    var lines: [Signers.Line] = []
    var dates: [Signers.DateLine] = []
    // Most pages of a long document have nothing on them, and nobody has to look for a signature there.
    let bare = Set(packet.pages.lazy.filter { $0.marks.isEmpty }.map(\.id))
    for (place, blank) in allBlanks {
      if blank.kind == .signature {
        let isSigned = !bare.contains(place.page) && !isEmpty(blank, at: place)
        // A name alone under some line is often only a caption.
        guard !blank.isOptional || isSigned || blank.signer?.role != nil else { continue }
        lines.append(
          Signers.Line(
            place: place, signer: blank.signer, area: blank.area, isSigned: isSigned, isOptional: blank.isOptional))
      } else if blank.date?.isPlain == true {
        dates.append(Signers.DateLine(place: place, area: blank.area))
      }
    }
    let signers = Signers(
      lines, dates: dates, names: names, isWhole: lookedThrough.isEmpty && unreadForms.isEmpty)
    keptSigners = (names, signers)
    return signers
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
    let names = signers.leavingEmpty()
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
    let dates = datesWithLines.count { place in blank(at: place).map { waits($0, at: place) } ?? false }
    return left <= signers.waiting.count + dates
  }

  /// Somebody else signs here too, and nobody knows whose line is whose. The first line is shown, and the person clicks
  /// the one that is theirs.
  func goToLines() {
    guard let first = signers.waiting.first else { return }
    choose(.sign, opensPad: false)
    goToBlank(first)
  }
}

extension Person {
  /// The names that are kept, each from the first to the last word.
  var wholeNames: [String] {
    let names = values(for: .name)
    guard names.isEmpty, let given = details[.givenName], let family = details[.familyName] else { return names }
    return ["\(given) \(family)"]
  }
}
