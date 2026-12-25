import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// Something that people often have to hold back, once for the whole document: a number, or a person with all ways in which
/// their name is written.
struct PrivateDetail: Equatable, Sendable {
  var kind: PrivateKind
  /// How it is written best.
  var text: String
  /// What stands before it on the page, if it is so short that it says nothing without that.
  var label: String?
  /// In the order of the pages. A family name by itself can be in the places of each of the family.
  var places: [FoundPlace]
  /// Whether it is taken before anybody has chosen. A date rarely says who somebody is, and neither does the number of an
  /// office.
  var beginsOn: Bool
  /// Why it was found, the strongest first.
  var reasons: [Reason] = []
}

/// One place of something private.
struct PrivatePlace: Equatable, Sendable {
  var kind: PrivateKind
  var place: FoundPlace
  var beginsOn = true
}

extension [PrivateDetail] {
  /// All places of all of them in the order of the pages, each once.
  func places(on pages: [Page.ID]) -> [PrivatePlace] {
    let numbers = Dictionary(pages.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    let all = flatMap { detail in
      detail.places.map { PrivatePlace(kind: detail.kind, place: $0, beginsOn: detail.beginsOn) }
    }
    var seen: Set<[CGFloat]> = []
    return all.enumerated().sorted { one, other in
      let (first, second) = (numbers[one.element.place.page] ?? 0, numbers[other.element.place.page] ?? 0)
      return first == second
        ? one.element.place.order == other.element.place.order
          ? one.offset < other.offset : one.element.place.order < other.element.place.order : first < second
    }.map(\.element).filter { item in
      let area = item.place.areas.first ?? .zero
      let key = [
        CGFloat(numbers[item.place.page] ?? 0), area.minX, area.minY, area.maxX, item.place.mark == nil ? 0 : 1,
      ]
      return seen.insert(key).inserted
    }
  }
}
