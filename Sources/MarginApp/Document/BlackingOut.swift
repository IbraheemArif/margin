import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// A part of a page that will be left out of the copy.
public struct Cover: Equatable, Sendable {
  public var area: CGRect
  /// The words under it, if they are known.
  public var text: String?

  public init(area: CGRect, text: String? = nil) {
    self.area = area
    self.text = text
  }

  /// All of some words, with a little room. What a PDF says about the height of its letters is often
  /// a hair too low, and then the tail of a *p* would look out from under the black.
  static func over(_ words: CGRect, text: String) -> Cover {
    Cover(area: words.insetBy(dx: -1, dy: -max(words.height * 0.08, 1)), text: text)
  }
}

/// The same as something that was blacked out, where it can still be read.
struct SameElsewhere {
  /// What its message is called.
  static let id = "elsewhere"
  /// The black areas that it is about.
  let marks: Set<Mark.ID>
  /// How each page looked when it was read.
  let places: [(place: FoundPlace, look: Page.Look)]
}

extension DocumentModel {
  /// Blacks out what was chosen, as one step, and looks whether the same is written elsewhere.
  public func blackOut(_ covers: [Cover], on page: Page.ID) {
    guard !covers.isEmpty else { return }
    let gesture = Packet.Gesture()
    let marks = covers.map { Mark.blackout($0.area, text: $0.text) }
    let isDone = change { packet in
      for mark in marks { try packet.add(mark, to: page, during: gesture) }
    }
    guard isDone else { return }
    // What it offered was about something else.
    endOffer()
    let text = covers.compactMap(\.text).joined(separator: " ")
    offerTheSameElsewhere(text, as: Set(marks.map(\.id)))
  }

  private func offerTheSameElsewhere(_ text: String, as marks: Set<Mark.ID>) {
    guard !text.isEmpty else { return }
    let pages = packet.pages
    let looks = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0.look) })
    Task { [engines, weak self] in
      var found: [FoundPlace] = []
      // A number gives something away without the words beside it.
      for text in MarginCore.LastLook.heldWords(in: [text]) {
        let more = (try? await engines.pages.places(sameAs: text, in: pages)) ?? []
        self?.remember(more, sameAs: text)
        found += more.filter { place in !found.contains { $0.holds(place) } }
      }
      self?.offer(found.compactMap { place in looks[place.page].map { (place, $0) } }, as: marks)
    }
  }

  /// The last look has to know about them, whatever the person decides.
  private func remember(_ found: [FoundPlace], sameAs text: String) {
    toldPlaces += found.compactMap { found in
      guard let page = page(found.page) else { return nil }
      return (.init(page: page.id, areas: found.areas, text: text), page.look)
    }
  }

  /// The places that can still be read, on pages that still look the way they did.
  private func open(_ places: [(place: FoundPlace, look: Page.Look)]) -> [FoundPlace] {
    places.filter { place, look in
      guard let page = page(place.page), page.look == look else { return false }
      let black = page.marks.compactMap(\.blackout?.area)
      return !place.areas.allSatisfy { area in black.contains { $0.contains(area) } }
    }.map(\.place)
  }

  /// What the offer says now, with the pages called by the numbers they have now. Nil if there is
  /// nothing left to cover, or nothing that it would be the same as.
  private func saying(_ offer: SameElsewhere) -> (title: String, detail: String, button: String)? {
    let open = open(offer.places)
    guard offer.marks.contains(where: { packet.page(with: $0) != nil }), let first = open.first,
      let number = packet.index(of: first.page)
    else { return nil }
    let words = Words.current.elsewhere
    let texts = Set(open.map(\.text.withoutLoosePunctuation))
    return (
      open.count == 1 ? words.onPage(number + 1) : words.inPlaces(open.count),
      words.wouldStay(texts.count == 1 ? texts.first : nil),
      open.count == 1 ? words.coverIt : words.coverThem
    )
  }

  private func offer(
    _ places: [(place: FoundPlace, look: Page.Look)], as marks: Set<Mark.ID>
  ) {
    let new = SameElsewhere(marks: marks, places: places)
    guard let words = saying(new) else { return }
    offer = new
    say(
      words.title, words.detail, kind: .problem, id: SameElsewhere.id, button: words.button
    ) { [weak self] in self?.cover(places) }
  }

  /// The message goes when its reason is gone.
  func updateOffer() {
    guard let offer else { return }
    guard let words = saying(offer) else { return endOffer() }
    if !resay(SameElsewhere.id, words.title, words.detail, button: words.button) {
      self.offer = nil
    }
  }

  private func endOffer() {
    offer = nil
    unsay(SameElsewhere.id)
  }

  private func cover(_ places: [(place: FoundPlace, look: Page.Look)]) {
    let gesture = Packet.Gesture()
    let open = open(places)
    change { packet in
      for place in open {
        for area in place.areas {
          try packet.add(
            .blackout(
              Cover.over(area, text: place.text).area, text: place.text,
              reason: "The same as elsewhere"), to: place.page,
            during: gesture)
        }
      }
    }
  }
}
