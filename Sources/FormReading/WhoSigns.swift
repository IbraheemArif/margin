import CoreGraphics
import Foundation

// Whose line it is. `Signing.swift` knows where somebody signs. Here the words around such a place say who that is: its own
// label, what stands under the line, a heading over it, or the start of its row.
extension BlankFinder {
  /// Who signs at each of these places. Nil where nobody is named, and for everything that isn't signed.
  func signers(at places: [Candidate]) -> [Blank.Signer?] {
    let signed = places.indices.filter { Self.isToSign(places[$0]) }
    guard !signed.isEmpty else { return places.map { _ in nil } }
    let areas = signed.map { places[$0].frame ?? places[$0].rect }
    let groups = groups(of: areas)
    var signers = [Blank.Signer?](repeating: nil, count: places.count)
    for (number, index) in signed.enumerated() {
      let others = areas.enumerated().filter { $0.offset != number }.map(\.element)
      signers[index] = who(signs: places[index], besides: others).map {
        Blank.Signer(role: $0.role, name: $0.name, group: groups[number])
      }
    }
    return signers
  }

  private static func isToSign(_ place: Candidate) -> Bool {
    place.kind == .signature
      || (place.kind == .line || place.kind == .block) && place.label.map { Signatory.mentionsSigning($0.text) } == true
  }

  private typealias Who = (role: String?, name: String?)

  private func who(signs place: Candidate, besides others: [CGRect]) -> Who? {
    let label = place.label.flatMap { Signatory.whoSigns($0.text, .label) }
    if let label, label.role != nil, label.name != nil { return label }
    var found: Who = (label?.role, label?.name)
    let captions = place.isRuled && place.lines.count == 1 ? self.captions(below: place) : []
    var under: (role: String, rect: CGRect)?
    for caption in captions where caption.text != place.label?.text {
      guard let who = Signatory.whoSigns(caption.text, .caption) else { continue }
      if under == nil, let role = who.role { under = (role, caption.rect) }
      found.name = found.name ?? who.name
    }
    if found.role == nil {
      let over = whoIsBeside(place, others) ?? heading(over: place, besides: others)
      found.name = found.name ?? over?.name
      switch (over?.role, under) {
      case (let over?, let under?) where SignerRole(over) != SignerRole(under.role):
        // `For the employer` over the line, and what somebody is there under it: `Head of People`.
        let isPost = Signatory.whoSigns(under.role, .heading) == nil
        // `Landlord` over the line and `Tenant` under it. If another line follows, that is whose heading it is.
        // Otherwise one can't tell whether somebody signs for the other or both of them are meant.
        let isNext = others.contains { other in
          other.minY < under.rect.minY && under.rect.minY - other.minY < 90
            && CGRect.overlapAcross(other, under.rect) > 0
        }
        guard isPost || isNext else { return (nil, found.name) }
        found.role = over
      case (let over, let under): found.role = under?.role ?? over
      }
    }
    return found.role == nil && found.name == nil ? (label == nil ? nil : (nil, nil)) : found
  }

  /// `Tenant    Signature ________`, and the first cell of a row.
  private func whoIsBeside(_ place: Candidate, _ others: [CGRect]) -> Who? {
    let extent = place.extent
    let row = place.isRuled ? CGRect(x: 0, y: place.rect.minY, width: 0, height: 8) : place.frame ?? place.rect
    let room = CGRect(x: extent.minX - 220, y: row.minY, width: 218, height: row.height)
    let before = phraseBands.touching(room).filter { phrase in
      phrase.rect.maxX <= extent.minX + 1 && (row.minY - 4...row.maxY).contains(phrase.rect.midY)
        && !others.contains { $0.minX > phrase.rect.minX && $0.maxX <= extent.minX && $0.touchesRow(of: phrase.rect) }
    }
    return before.sorted { $0.rect.maxX > $1.rect.maxX }.lazy.compactMap { Signatory.whoSigns($0.text, .heading) }.first
  }

  /// Goes up from a place to the first words that name somebody. A sentence ends the search, and so does the line of
  /// somebody else.
  private func heading(over place: Candidate, besides others: [CGRect]) -> Who? {
    let extent = place.extent
    let area = place.frame ?? place.rect
    let room = CGRect(x: extent.minX - 12, y: area.minY + 3, width: extent.width + 24, height: 200)
    let above = phraseBands.touching(room).filter { phrase in
      phrase.rect.midY > area.minY + 6 && phrase.text != place.label?.text
        && (place.isRuled
          ? abs(phrase.rect.minX - extent.minX) < 12 || abs(phrase.rect.minX - area.minX) < 12
            || abs(phrase.rect.midX - area.midX) < 12
          : phrase.rect.minX > area.minX - 12 && phrase.rect.maxX < area.maxX + 12)
    }.sorted { $0.baseline < $1.baseline }
    for phrase in above {
      // What stands over somebody else's line, or right under it, is about them.
      let isPassed = others.contains { other in
        other.minY < phrase.rect.minY + 40 && other.minY > area.minY + 4
          && CGRect.overlapAcross(other, phrase.rect) > 0 && CGRect.overlapAcross(other, area) > 0
      }
      if phrase.isRunning || isPassed { return nil }
      guard let who = Signatory.whoSigns(phrase.text, .heading) else { continue }
      // Print that is far away or large is a title, and two words with capitals look like a name.
      let isNear = phrase.rect.minY - area.minY < 50 && phrase.size < textSize * 1.3
      guard who.role != nil || isNear else { continue }
      return who
    }
    return nil
  }

  /// Which places are signed together: beside each other, or below each other with nothing to read in between.
  private func groups(of areas: [CGRect]) -> [Int] {
    var groups = Array(areas.indices)
    for (index, area) in areas.enumerated() {
      for (other, above) in areas.enumerated() where other != index {
        let drop = above.minY - area.minY
        guard drop >= -4, drop < 150, abs(drop) < 4 || CGRect.overlapAcross(area, above) > 0,
          abs(drop) < 4 || !hasSentence(between: area, and: above), groups[other] != groups[index]
        else { continue }
        let (old, new) = (groups[index], groups[other])
        for place in groups.indices where groups[place] == old { groups[place] = new }
      }
    }
    return groups
  }

  private func hasSentence(between lower: CGRect, and upper: CGRect) -> Bool {
    let room = CGRect(
      x: min(lower.minX, upper.minX), y: lower.minY + 2,
      width: max(lower.maxX, upper.maxX) - min(lower.minX, upper.minX),
      height: max(0, upper.minY - lower.minY - 4))
    return phraseBands.touching(room).contains { phrase in
      phrase.isRunning && (lower.minY + 2...upper.minY - 2).contains(phrase.rect.midY)
    }
  }
}

extension CGRect {
  fileprivate static func overlapAcross(_ a: CGRect, _ b: CGRect) -> CGFloat {
    min(a.maxX, b.maxX) - max(a.minX, b.minX)
  }

  fileprivate func touchesRow(of other: CGRect) -> Bool { minY - 4 < other.midY && other.midY < maxY + 4 }
}
