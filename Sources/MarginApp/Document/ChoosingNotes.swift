import Foundation
import MarginCore
import MarginUI

// Several blanks at once, for the part of a form that is meant for somebody else.

extension DocumentModel {
  /// The blanks whose notes are chosen, in the order of the pages.
  var chosenBlanks: [BlankPlace] { chosenNotes.isEmpty ? [] : waitingPlaces.filter { chosenNotes.contains($0) } }

  /// Everything that waits and has a note, from the first page to the last.
  private var waitingPlaces: [BlankPlace] {
    noteFacts.compactMap { fact in
      guard case .blank(let place) = fact.target else { return nil }
      return place
    }
  }

  /// - Parameter isRange: Also takes everything between this one and the one before.
  func chooseNote(_ place: BlankPlace, isRange: Bool) {
    endTyping()
    select(nil)
    let all = waitingPlaces
    if isRange, let last = lastChosen, let from = all.firstIndex(of: last), let to = all.firstIndex(of: place) {
      chosenNotes.formUnion(all[min(from, to)...max(from, to)])
    } else if chosenNotes.remove(place) == nil {
      chosenNotes.insert(place)
    }
    lastChosen = place
    desk?.handChanged()
  }

  /// All notes of the page in view, and with the next press those of the whole document.
  func chooseMoreNotes() {
    let all = waitingPlaces
    let here = all.filter { $0.page == currentPage }
    chosenNotes = Set(here.isEmpty || chosenNotes.isSuperset(of: here) ? all : here).union(chosenNotes)
    desk?.handChanged()
  }

  func chooseNoNotes() {
    guard !chosenNotes.isEmpty else { return }
    (chosenNotes, lastChosen) = ([], nil)
    desk?.handChanged()
  }

  /// Says of all that are chosen that nothing belongs there.
  func ignoreChosen() {
    let places = chosenBlanks
    chooseNoNotes()
    ignore(places)
  }

  /// What the head of the margin says meanwhile.
  var headOfChoosing: MarginHead? {
    let count = chosenBlanks.count
    guard count > 0 else { return nil }
    let words = Words.current.margin
    return MarginHead(
      title: words.chosen(count), detail: words.notCountedAnyMore(count),
      offers: [
        MarginHead.Offer(id: .notNeeded, title: words.markNotNeeded),
        MarginHead.Offer(id: .chooseMore, title: words.chooseAll),
        MarginHead.Offer(id: .chooseNone, title: words.cancel),
      ], words: .plain)
  }
}
