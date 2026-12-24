import CoreGraphics
import Foundation

// Whose line it is. `Signing.swift` knows where somebody signs. Here the words around such a place say who that is: its own
// label, what stands under the line, the start of its row, or a heading over it.
extension BlankFinder {
  /// Who signs at each of these places. Nil where nothing is said about it, and for everything that isn't signed.
  func signers(at places: [Candidate]) -> [Blank.Signer?] {
    let signed = places.indices.filter { Self.isToSign(places[$0]) }
    let areas = signed.map { places[$0].frame ?? places[$0].rect }
    var signers = [Blank.Signer?](repeating: nil, count: places.count)
    for (number, index) in signed.enumerated() {
      let others = areas.enumerated().filter { $0.offset != number }.map(\.element)
      signers[index] = who(signs: places[index], besides: others)
    }
    return signers
  }

  private static func isToSign(_ place: Candidate) -> Bool {
    place.kind == .signature
      || (place.kind == .line || place.kind == .block) && place.label.map { Signatory.mentionsSigning($0.text) } == true
  }

  /// The label counts first, then what is under the line, in its row and over it. If it names a party, a heading can't
  /// make another one of it. If it says only `Director`, the party over it counts.
  private func who(signs place: Candidate, besides others: [CGRect]) -> Blank.Signer? {
    let label = place.label.flatMap { Signatory.whoSigns($0.text, .label) }
    let under = captions(under: place, others).compactMap { Signatory.whoSigns($0.text, .caption) }
    let row = words(before: place, others).compactMap { Signatory.whoSigns($0.text, .row) }
    let over = label?.party == nil ? heading(over: place, besides: others) : nil
    let all = [label].compactMap(\.self) + under + row + [over].compactMap(\.self)
    guard !all.isEmpty else { return nil }
    var party = label?.party
    if party == nil {
      // `Landlord` over a line and `Tenant` under it can be read in two ways.
      let parties = [under, row, [over].compactMap(\.self)].compactMap { $0.lazy.compactMap(\.party).first }
      if Set(parties.map(SignerParty.init)).count == 1 { party = parties.first }
    }
    return Blank.Signer(party: party, names: all.flatMap(\.names))
  }

  /// What stands right under a line, without the heading of the next one.
  private func captions(under place: Candidate, _ others: [CGRect]) -> [Phrase] {
    guard place.isRuled, place.lines.count == 1 else { return [] }
    return captions(below: place).filter { caption in
      caption.text != place.label?.text
        && !others.contains { other in
          (0..<90).contains(caption.rect.minY - other.minY) && other.isInColumn(of: caption.rect)
        }
    }
  }

  /// The words in the same row, from the start of it to the place, up to another place to sign.
  private func words(before place: Candidate, _ others: [CGRect]) -> [Phrase] {
    let extent = place.extent
    let row = place.isRuled ? CGRect(x: 0, y: place.rect.minY, width: 0, height: 8) : place.frame ?? place.rect
    // The cells of a table belong together, however wide it is. Beside a line, words far away are about something else.
    let start = place.isRuled ? max(content.minX, extent.minX - 220) : content.minX
    guard extent.minX > start else { return [] }
    let room = CGRect(x: start, y: row.minY, width: extent.minX - start, height: row.height)
    return phraseBands.touching(room).filter { phrase in
      phrase.rect.maxX <= extent.minX + 1 && (row.minY - 4...row.maxY).contains(phrase.rect.midY)
        && !others.contains {
          $0.minX > phrase.rect.minX && $0.maxX <= extent.minX + 1 && $0.isInRow(of: phrase.rect)
        }
    }.sorted { $0.rect.maxX > $1.rect.maxX }
  }

  /// Goes up from a place to the first words that say who signs. A sentence ends the search, and so does the row of
  /// another place to sign in the same column: whatever stands from there on is about that one.
  private func heading(over place: Candidate, besides others: [CGRect]) -> Blank.Signer? {
    let extent = place.extent
    let area = place.frame ?? place.rect
    let end = others.filter { $0.minY > area.minY + 4 && $0.isInColumn(of: extent) }.map(\.minY).min() ?? .infinity
    let room = CGRect(x: extent.minX - 12, y: area.minY + 3, width: extent.width + 24, height: 200)
    let above = phraseBands.touching(room).filter { phrase in
      phrase.rect.midY > area.minY + 6 && phrase.text != place.label?.text
        && (place.isRuled
          ? abs(phrase.rect.minX - extent.minX) < 12 || abs(phrase.rect.minX - area.minX) < 12
            || abs(phrase.rect.midX - area.midX) < 12
          : phrase.rect.minX > area.minX - 12 && phrase.rect.maxX < area.maxX + 12)
    }.sorted { $0.baseline < $1.baseline }
    for phrase in above {
      // The words of a line stand in its row or right under it.
      if phrase.isRunning || phrase.rect.minY > end - 40 { return nil }
      guard let who = Signatory.whoSigns(phrase.text, .heading) else { continue }
      // Large print, and what is far away and names no party, is a title.
      let isTitle = phrase.rect.minY - area.minY > 60 || phrase.size > textSize * 1.3
      if who.party != nil || !isTitle { return who }
    }
    return nil
  }
}

extension CGRect {
  /// Whether one lies over the other.
  fileprivate func isInColumn(of other: CGRect) -> Bool { min(maxX, other.maxX) > max(minX, other.minX) }
  fileprivate func isInRow(of other: CGRect) -> Bool { minY - 4 < other.midY && other.midY < maxY + 4 }
}
