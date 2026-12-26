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
    let groups = groups(of: signers, at: places)
    for (index, number) in groups { signers[index]?.group = number }
    return signers
  }

  // MARK: Lines that stand together

  /// The number of each line that stands together with others of its party. Several people of that party sign there as a
  /// rule.
  private func groups(of signers: [Blank.Signer?], at places: [Candidate]) -> [Int: Int] {
    var parties: [SignerParty: [Int]] = [:]
    for index in places.indices {
      if let party = signers[index]?.party.flatMap(SignerParty.init) { parties[party, default: []].append(index) }
    }
    var groups: [Int: Int] = [:]
    for all in parties.values where all.count > 1 {
      let order = all.sorted {
        let (a, b) = (places[$0].rect, places[$1].rect)
        return abs(a.minY - b.minY) > 4 ? a.minY > b.minY : a.minX < b.minX
      }
      for (place, index) in order.enumerated().dropFirst() {
        // The one right before it in its row, or the nearest over it.
        guard let before = order[..<place].last(where: { standTogether(places[$0], places[index]) }) else { continue }
        // They are called by the first one, so that it is the same number each time.
        let number = groups[before] ?? before
        (groups[before], groups[index]) = (number, number)
      }
    }
    return groups
  }

  private func standTogether(_ first: Candidate, _ next: Candidate) -> Bool {
    let (one, other) = (first.frame ?? first.rect, next.frame ?? next.rect)
    if one.isInRow(of: other) {
      // Under two headings beside each other two things are signed.
      let heads = [one, other].map { area in
        phraseBands.touching(CGRect(x: area.minX, y: area.maxY, width: area.width, height: 60)).filter {
          $0.rect.width < area.width + 20 && parts($0)
        }.map(\.text)
      }
      return heads[0] == heads[1]
    }
    guard one.isInColumn(of: other), one.minY - other.minY < 240 else { return false }
    let (left, right) = (min(one.minX, other.minX), max(one.maxX, other.maxX))
    let between = CGRect(x: left, y: other.minY + 2, width: right - left, height: max(one.minY - other.minY - 3, 0))
    let captions = first.isRuled && first.lines.count == 1 ? captions(below: first).map(\.text) : []
    return !phraseBands.touching(between).contains { phrase in
      between.contains(CGPoint(x: phrase.rect.midX, y: phrase.rect.midY)) && !captions.contains(phrase.text)
        && parts(phrase)
    }
  }

  /// Whether some words between two lines say that something else begins: a sentence, or a heading. What asks for more
  /// about whoever signs doesn't, nor does what says who that is.
  private func parts(_ phrase: Phrase) -> Bool {
    guard phrase.text.count(where: \.isLetter) > 1 else { return false }
    if phrase.isRunning { return true }
    if Blank.Purpose(label: phrase.text) != nil || Signatory.isDay(phrase.text) || Signatory.isContact(phrase.text) {
      return false
    }
    if Signatory.whoSigns(phrase.text, .caption)?.party != nil { return false }
    // *Occupation* in front of a line or under it is one more thing that is asked.
    return !candidates.contains { candidate in
      candidate.kind != .tick
        && candidate.label.map { [.left, .below].contains($0.side) && $0.rect.intersects(phrase.rect) } == true
    }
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
    return Blank.Signer(
      party: party, names: all.flatMap(\.names), guesses: all.flatMap(\.guesses),
      // A party in the label says it already.
      words: label?.party == nil ? all.lazy.compactMap(\.words).first : nil, holdsBack: all.contains(where: \.holdsBack)
    )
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
