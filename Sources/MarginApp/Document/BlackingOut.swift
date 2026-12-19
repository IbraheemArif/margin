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
  static func over(_ words: CGRect, text: String?) -> Cover {
    Cover(area: words.insetBy(dx: -1, dy: -max(words.height * 0.08, 1)), text: text)
  }
}

/// The same as something that was blacked out, where it can still be read.
struct SameElsewhere {
  let message: MarginMessage.ID
  /// The black areas that it is about.
  let marks: Set<Mark.ID>
  /// How each page looked when it was read.
  let places: [(place: FoundPlace, look: Page.Look)]
}

extension DocumentModel {
  /// Blacks out what was chosen, as one step, and looks whether the same is written elsewhere.
  public func blackOut(_ covers: [Cover], on page: Page.ID) { blackOut([(page, covers)]) }

  /// The words that are selected, for someone who chose them first and then the tool.
  func blackOutSelectedWords() {
    withSelectedWords { [weak self] parts in
      guard let self else { return }
      self.blackOut(
        parts.map { page, text, letters in
          let words = self.texts.words(on: page)
          let areas = text.areas(of: text.wholeWords(around: letters), except: page.blackAreas)
          return (page.id, areas.map { .over($0, text: WordRange.text(under: $0, in: words)) })
        })
    }
  }

  private func blackOut(_ parts: [(page: Page.ID, covers: [Cover])]) {
    let gesture = Packet.Gesture()
    var made: Set<Mark.ID> = []
    let isDone = change { packet in
      for (page, covers) in parts {
        for cover in covers {
          if let mark = try black(cover, on: page, in: &packet, during: gesture) {
            made.insert(mark)
          }
        }
      }
    }
    guard isDone, !made.isEmpty else { return }
    // What it offered was about something else.
    endOffer()
    let text = parts.flatMap(\.covers).compactMap(\.text).joined(separator: " ")
    offerTheSameElsewhere(text, as: made)
  }

  /// Covers one area, unless it is black already. Black areas that it covers as well make way for
  /// it, so that putting it back uncovers everything under it.
  private func black(
    _ cover: Cover, reason: String? = nil, on id: Page.ID, in packet: inout Packet,
    during gesture: Packet.Gesture
  ) throws -> Mark.ID? {
    guard let page = packet.pages.first(where: { $0.id == id }) else { return nil }
    let black = page.marks.filter(\.isBlackout)
    guard !black.contains(where: { $0.frame.holds(cover.area) }) else { return nil }
    let mark = Mark.blackout(cover.area, text: cover.text, reason: reason)
    try packet.add(mark, to: id, during: gesture)
    let under = black.filter { cover.area.holds($0.frame) }.map(\.id)
    if !under.isEmpty { packet.delete(marks: under, during: gesture) }
    return mark.id
  }

  /// Says what lies under black areas where they are now. A page that nobody has read yet is read
  /// first.
  func lookUnder(
    _ marks: [Mark.ID], in packet: inout Packet, during gesture: Packet.Gesture
  ) throws {
    for id in marks {
      guard let page = packet.page(with: id), var mark = page[id], var blackout = mark.blackout
      else { continue }
      guard texts.text(on: page) != nil else {
        unread[id] = gesture
        texts.read(page)
        continue
      }
      blackout.text = WordRange.text(under: blackout.area, in: texts.words(on: page))
      mark.kind = .blackout(blackout)
      try packet.replace(mark, during: gesture)
    }
  }

  /// The words on a page are known now.
  func lookUnderUnread(on page: Page.ID) {
    let waiting = unread.filter { packet.page(with: $0.key)?.id == page }
    guard !waiting.isEmpty else { return }
    for id in waiting.keys { unread[id] = nil }
    change { packet in
      for (id, gesture) in waiting { try lookUnder([id], in: &packet, during: gesture) }
    }
  }

  // MARK: The same elsewhere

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
      let black = page.blackAreas
      return !place.areas.allSatisfy { area in black.contains { $0.hides(area) } }
    }.map(\.place)
  }

  private func offer(
    _ places: [(place: FoundPlace, look: Page.Look)], as marks: Set<Mark.ID>
  ) {
    let open = open(places)
    guard marks.contains(where: { packet.page(with: $0) != nil }), let title = title(of: open)
    else { return }
    say(
      title, "It would still be in the copy.", kind: .problem,
      button: open.count == 1 ? "Cover it too" : "Cover them too"
    ) { [weak self] in self?.cover(places) }
    offer = message.map { SameElsewhere(message: $0.id, marks: marks, places: places) }
  }

  private func title(of places: [FoundPlace]) -> String? {
    guard let first = places.first, let number = packet.index(of: first.page) else { return nil }
    return places.count == 1
      ? "The same is written on page \(number + 1)."
      : "The same is written in \(places.count) more places."
  }

  /// The message goes when its reason is gone, and always calls a page by its number of now.
  func updateOffer() {
    guard let offer else { return }
    guard message?.id == offer.message else { return self.offer = nil }
    let isBlack = offer.marks.contains { packet.page(with: $0) != nil }
    guard isBlack, let title = title(of: open(offer.places)) else { return endOffer() }
    if message?.title != title { message?.title = title }
  }

  private func endOffer() {
    if let offer, message?.id == offer.message { message = nil }
    offer = nil
  }

  private func cover(_ places: [(place: FoundPlace, look: Page.Look)]) {
    let gesture = Packet.Gesture()
    let open = open(places)
    change { packet in
      for place in open {
        for area in place.areas {
          _ = try black(
            .over(area, text: place.text), reason: "The same as elsewhere", on: place.page,
            in: &packet, during: gesture)
        }
      }
    }
  }
}

extension CGRect {
  /// Whether all of another area lies in this one. Only what arithmetic leaves over may stick out:
  /// nothing that was black may be seen again because of this.
  func holds(_ other: CGRect) -> Bool { insetBy(dx: -0.01, dy: -0.01).contains(other) }

  /// Whether nothing of a word could be read under this. A PDF says that words are a good deal
  /// higher than their letters.
  func hides(_ word: CGRect) -> Bool {
    let part = intersection(word)
    return !part.isNull && part.width >= word.width * 0.9 && part.height >= word.height * 0.5
  }
}
