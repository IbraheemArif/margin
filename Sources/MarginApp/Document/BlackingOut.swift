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

extension DocumentModel {
  /// Blacks out what was chosen, as one step, and looks whether the same is written elsewhere.
  public func blackOut(_ covers: [Cover], on page: Page.ID) {
    guard !covers.isEmpty else { return }
    let gesture = Packet.Gesture()
    let isDone = change { packet in
      for cover in covers {
        try packet.add(
          .blackout(cover.area, text: cover.text), to: page, during: gesture)
      }
    }
    if isDone { offerTheSameElsewhere(covers.compactMap(\.text).joined(separator: " ")) }
  }

  private func offerTheSameElsewhere(_ text: String) {
    guard !text.isEmpty else { return }
    let pages = packet.pages
    Task { [engines, weak self] in
      var found: [FoundPlace] = []
      // A number gives something away without the words beside it.
      for text in MarginCore.LastLook.heldWords(in: [text]) {
        let more = (try? await engines.pages.places(sameAs: text, in: pages)) ?? []
        self?.remember(more, sameAs: text)
        found += more.filter { place in !found.contains { $0.holds(place) } }
      }
      self?.offer(found)
    }
  }

  /// The last look has to know about them, whatever the person decides.
  private func remember(_ found: [FoundPlace], sameAs text: String) {
    toldPlaces += found.compactMap { found in
      guard let page = page(found.page) else { return nil }
      return (.init(page: page.id, areas: found.areas, text: text), page.look)
    }
  }

  private func offer(_ found: [FoundPlace]) {
    let open = found.filter { place in
      guard let page = page(place.page) else { return false }
      let black = page.marks.compactMap(\.blackout?.area)
      return !place.areas.allSatisfy { area in black.contains { $0.contains(area) } }
    }
    guard let first = open.first, let number = packet.index(of: first.page) else { return }
    let isOne = open.count == 1
    say(
      isOne
        ? "The same is written on page \(number + 1)."
        : "The same is written in \(open.count) more places.",
      "It would still be in the copy.", kind: .problem,
      button: isOne ? "Cover it too" : "Cover them too"
    ) { [weak self] in self?.cover(open) }
  }

  private func cover(_ places: [FoundPlace]) {
    let gesture = Packet.Gesture()
    change { packet in
      for place in places {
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
