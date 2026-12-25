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
    let words = Words.current.margin
    let count = waitingCount
    // The message about what was found is soon gone, and nobody may take that for all there is.
    let notLooked = hasFoundDetails ? Words.current.hiding.notLooked(pagesNotLookedThrough) : nil
    let held =
      hasFoundDetails
      ? notLooked ?? words.heldAndFound(heldDetailCount, heldPageCount) : words.held(heldDetailCount, heldPageCount)
    // Only a form that is filled in is ready. Of a letter nobody knows that, nor of what wasn't read.
    guard count > 0 || knowsAllBlanks else {
      let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
      if hasFoundDetails {
        let words = Words.current.hiding
        // Once anything was put back, or something else is black too, nobody knows any more how many details that is.
        let isSo = blackedOut.map { $0.areas == heldDetailCount && $0.found == known.totals.found } == true
        return MarginHead(
          title: words.again,
          detail: notLooked ?? blackedOut.flatMap { isSo ? words.doneMeans($0.details, $0.places) : nil }
            ?? words.areBlack(heldDetailCount))
      }
      return MarginHead(
        title: words.position(page + 1, packet.pages.count), detail: aboutNoBlanks ?? held ?? chapterInView ?? "")
    }
    let offers = headOffers
    let note = goingThrough == nil ? noteOnSigners(words) : nil
    return MarginHead(
      title: words.leftToFill(count),
      // What was found has to be read again, whatever else there is to do. Otherwise the reason fits what stands under it.
      detail: (hasFoundDetails ? held : nil) ?? whyNext(offers.first?.id, count) ?? held
        ?? (count == 0 ? note ?? words.ready : count > 1 ? words.nextHint : words.oneHint), offers: offers,
      note: offers.contains { $0.id == .sign } ? note : nil)
  }
}
