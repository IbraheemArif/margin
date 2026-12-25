import Foundation
import MarginUI

/// Finds who is named on a page, and what speaks for and against each: a title, a greeting, a label, how it is written, what
/// is known of its words, and what else is written in the same run of capitals.
struct NameReasons {
  let text: PageText
  let labels: LabelsOnPage
  let page: Int
  /// Words that are a part of something else: a number, a date.
  let isTaken: (Int) -> Bool
  /// Words that are a part of an address.
  let isAddress: (Int) -> Bool
  /// Words that are a part of a phone number or a mail address.
  let isContact: (Int) -> Bool
  let recognised: Recognised
  let words: WordSense
  let places: NamePlaces
  let entries: EntriesAlike
  /// Words with a capital that have an article before them somewhere on the page: *the Tenants*, and then *Tenants* too.
  let terms: Set<String>

  init(
    text: PageText, labels: LabelsOnPage, page: Int, isTaken: @escaping (Int) -> Bool,
    isAddress: @escaping (Int) -> Bool,
    isContact: @escaping (Int) -> Bool,
    recognised: Recognised, words: WordSense
  ) {
    (self.text, self.labels, self.page, self.recognised, self.words) = (text, labels, page, recognised, words)
    (self.isTaken, self.isAddress, self.isContact) = (isTaken, isAddress, isContact)
    places = NamePlaces(text: text, words: words)
    terms = Self.terms(on: text, words)
    entries = EntriesAlike(
      text, words, isContact: { isContact($0) || isAddress($0) },
      isAnswer: { labels.asking(at: $0, reach: 0).contains { $0.place == .beside } })
  }

  private static func terms(on text: PageText, _ words: WordSense) -> Set<String> {
    let articles = WordKinds.articles[words.language] ?? []
    var (sure, perhaps, elsewhere): (Set<String>, Set<String>, Set<String>) = ([], [], [])
    for index in text.tokens.indices.dropFirst() {
      let (before, token) = (text.tokens[index - 1], text.tokens[index])
      guard token.isLarge, !token.isInitial, words.firstName(token) != .name, !WordKinds.titles.contains(token.small),
        !words.isEnglish || words.isCommon(token) || !token.small.hasSuffix("s")
      else { continue }
      if !articles.contains(before.small) || !text.isJoined(index) {
        elsewhere.insert(token.small)
      } else if before.isLarge {
        perhaps.insert(token.small)
      } else {
        sure.insert(token.small)
      }
    }
    // *La Torre* is a family that never stands without its article, and *Il Segretario* does.
    return sure.union(perhaps.intersection(elsewhere))
  }

  /// What the Mac takes some words for.
  struct Recognised {
    var people: Set<Int> = []
    /// Places and companies.
    var others: Set<Int> = []
  }

  /// A few words that may be somebody, with what was seen of them.
  struct Candidate {
    var tokens: Range<Int>
    /// Titles before it that aren't in `name`.
    var titles: Int
    var name: PersonName
    var reasons: [Reason]

    var weight: Int { reasons.weight(for: .name) }
  }

  /// Whoever is named on the page, and where companies are.
  func sightings() -> (people: [Sighting], companies: [Range<Int>]) {
    var candidates: [Candidate] = []
    var companies: [Range<Int>] = []
    for passage in text.passages {
      var here: [Candidate] = []
      for run in runs(in: passage) {
        let (people, company) = look(at: run, in: passage)
        here += people
        companies += company
      }
      addGivenNameBeforeFamily(&here)
      addNeighbours(&here)
      candidates += here
    }
    for index in candidates.indices where hasNumberBeside(candidates[index].tokens) {
      candidates[index].reasons.append(reason(.contact, .fair))
    }
    let alike = entries.inColumns(candidates.map { (tokens: $0.tokens, weight: $0.weight) })
    for index in candidates.indices where alike.contains(candidates[index].tokens.lowerBound) {
      // A single word that everybody uses is a heading there.
      let isHeading = candidates[index].reasons.contains { $0.kind == nil } && !candidates[index].name.isWhole
      guard candidates[index].weight > 0 || candidates[index].weight == 0 && !isHeading else { continue }
      candidates[index].reasons.append(reason(.alike, .strong))
    }
    let people = candidates.filter { $0.weight > 1 && ($0.name.saying.count > 1 || $0.weight >= [Reason].enough) }.map {
      one in
      let tokens = places.whole(one.tokens, in: text.passage(of: one.tokens.lowerBound))
      return Sighting(
        subject: .person(one.name), text: text.said(tokens), page: page, tokens: tokens, reasons: one.reasons)
    }
    return (people, companies)
  }

  /// Whoever stands on a line with a phone number or a mail address is the one to call.
  private func hasNumberBeside(_ tokens: Range<Int>) -> Bool {
    let cell = text.cellOfToken[tokens.lowerBound]
    let area = text.cells[cell].area
    if text.cells[cell].tokens.count < 14, text.cells[cell].tokens.contains(where: isContact) { return true }
    return text.cells[max(cell - 4, 0)..<min(cell + 5, text.cells.count)].contains { other in
      abs(other.area.midY - area.midY) < area.height * 0.3 && other.tokens.count < 6
        && other.tokens.contains(where: isContact)
    }
  }

  // MARK: One run

  private func look(at run: Range<Int>, in passage: Range<Int>) -> (people: [Candidate], companies: [Range<Int>]) {
    let first = run.lowerBound + run.prefix { isTitle($0) }.count
    let bare = first..<run.upperBound
    guard !bare.isEmpty else { return ([], []) }
    let titles = first - places.beginning(of: first, in: passage)
    var companies: [Range<Int>] = []
    var rest = bare
    // In a line of capitals *TRANSFER ANNA MILLER BOOK CLUB* names somebody first. In doubt it is a person.
    let isPaid =
      bare.lowerBound > passage.lowerBound && places.isDealing(bare.lowerBound - 1, isTaken: isTaken, in: passage)
      || bare.contains { WordKinds.beforeTo.contains(text.tokens[$0].small) && text.tokens[$0].isLoud }
    if titles == 0, isWithPartners(bare.upperBound, in: passage) { return ([], [bare]) }
    if titles == 0, !isPaid, let end = endOfCompany(in: bare) {
      companies = [bare.lowerBound..<end]
      rest = end..<bare.upperBound
      // *Miller Homes Ltd* is no person, also if a label asks for one.
      if rest.isEmpty { return ([], companies) }
    }
    var people: [Candidate] = []
    let parts = parts(of: rest, isNamed: titles > 0)
    for part in parts {
      let isFirst = part.lowerBound == bare.lowerBound
      guard var one = candidate(part, titles: isFirst ? titles : 0, in: passage) else { continue }
      // *Rosa Miller Poetry Prize*: the last word says what all of it is.
      let end = text.tokens[bare.upperBound - 1]
      if titles == 0, one.tokens.upperBound < bare.upperBound, !end.isLoud,
        WordKinds.places.contains(end.small) || WordKinds.isOfCompany(end)
      {
        one.reasons.append(objection(.placeWord, .certain))
      }
      people.append(one)
    }
    return (people, companies)
  }

  // MARK: One candidate

  private func candidate(_ part: Range<Int>, titles: Int, in passage: Range<Int>) -> Candidate? {
    var context = context(of: part, titles: titles, in: passage)
    let isLoud = part.allSatisfy { text.tokens[$0].isLoud || text.tokens[$0].isInitial || isBetween($0) }
    let isSure = context.contains { $0.weight == .certain || $0.source == .title }
    var tokens = part
    if isLoud, !isSure {
      // Where everything is written with capitals, nothing says where a name ends.
      // *MILLER/ANNA MRS* and *MILLER, ANNA* have their order.
      if !hasTurn(part, in: passage) {
        guard let name = loudName(in: part, isNamed: !context.isEmpty) else { return nil }
        if name.lowerBound > part.lowerBound { context = [] }
        tokens = name
      }
    } else {
      // *Rosa Miller MRCVS*, *Miller MSA*
      if !isSure, let end = abbreviation(in: part) {
        tokens = part.lowerBound..<end
        // *Roth IRA*: with one word before it, it is what something is called.
        if tokens.count == 1, !WordKinds.suffixes.contains(text.tokens[end].small) {
          context.append(objection(.everydayWord, .strong))
        }
      }
      if tokens.count(where: { !isBetween($0) }) > 5 { return nil }
    }
    var reasons = context
    var name: PersonName
    if titles == 0,
      let turned = turned(
        tokens, in: passage,
        isAsked: entries.isTurned(tokens.lowerBound)
          || context.contains { $0.source == .label && $0.weight == .certain })
    {
      (tokens, name) = (turned.tokens, turned.name)
      reasons.append(reason(.wayOfWriting, .fair))
      if turned.isKnown { reasons.append(reason(.firstName, .fair)) }
    } else {
      name = self.name(tokens)
      reasons += writing(tokens, isLoud: isLoud)
    }
    let isAsked = context.contains { $0.weight.rawValue >= [Reason].enough }
    reasons += against(tokens, isNamed: titles > 0, isAsked: isAsked, in: passage)
    // *Mrs A.*
    guard name.saying.contains(where: { !$0.isInitial }) || titles > 0 && text.tokens[tokens.lowerBound].back == "."
    else { return nil }
    // *Sehr geehrter Herr Kollege*, *Dear Mr Chairman*
    if tokens.count == 1, WordKinds.addressed.contains(text.tokens[tokens.lowerBound].small) { return nil }
    if !isLoud, tokens.contains(where: recognised.people.contains) {
      reasons.append(reason(.recogniser, .fair))
    } else if titles == 0, !isAsked, !isLoud, tokens.contains(where: recognised.others.contains) {
      reasons.append(objection(.recogniser, .fair))
    }
    if titles > 0 { tokens = tokens.lowerBound - titles..<tokens.upperBound }
    return Candidate(tokens: tokens, titles: titles, name: name, reasons: reasons)
  }

  func reason(_ source: Reason.Source, _ weight: Reason.Weight) -> Reason {
    Reason(source, .name, weight, page: page)
  }
  func objection(_ source: Reason.Source, _ weight: Reason.Weight) -> Reason {
    Reason(source, nil, weight, page: page)
  }

  /// In a line of capitals: what they are called first, with initials, and one more word: *A DE LA PENA VIOLIN LESSONS*.
  private func loudName(in part: Range<Int>, isNamed: Bool) -> Range<Int>? {
    let first = part.first { index in
      isNamed && index == part.lowerBound || words.firstName(text.tokens[index]) != nil || text.tokens[index].isInitial
    }
    // *MILLER T J*
    let initials = part.reversed().prefix { text.tokens[$0].isInitial }.count
    if initials > 0, initials < part.count, first.map({ $0 >= part.upperBound - initials }) ?? true {
      return part.upperBound - initials - 1..<part.upperBound
    }
    // *ZIELKE MARIA*: the family first, and nobody else on the line.
    if let first, first > part.lowerBound, first == part.upperBound - 1, part.count < 4,
      (part.lowerBound..<first).allSatisfy({ words.isUnknown(text.tokens[$0]) }),
      isAlone(part, in: text.passage(of: part.lowerBound))
    {
      return part
    }
    guard let first else {
      // *ZIELKE MARTINEK* is only somebody together with one of the family who is known.
      let isLikeName =
        (2...3).contains(part.count)
        && part.allSatisfy { words.isUnknown(text.tokens[$0]) && text.tokens[$0].plain.count > 3 }
      return isLikeName ? part : nil
    }
    var end = first + 1
    while end < part.upperBound, text.tokens[end].isInitial || isBetween(end) { end += 1 }
    if end < part.upperBound, !words.isLabel(text.tokens[end]), words.canBeSaid(text.tokens[end]) { end += 1 }
    // Another one that no dictionary has belongs to it as well, where the dictionary knows the language.
    while words.isEnglish, end < part.upperBound, words.isUnknown(text.tokens[end]), end - first < 4 { end += 1 }
    while end > first + 1, isBetween(end - 1) { end -= 1 }
    return first..<end
  }

  /// Where a few capitals stand among words that aren't written like that. They are short for something, and no part of a
  /// name. Nil if there are none. *MILLER Anna* has the family first, as it is written in some countries, and *Luca ROSSI* last.
  private func abbreviation(in part: Range<Int>) -> Int? {
    guard !text.tokens[part.lowerBound].isLoud else { return nil }
    return part.dropFirst().first { index in
      let token = text.tokens[index]
      let isFamily =
        (part.lowerBound..<index).count { !text.tokens[$0].isInitial && !isBetween($0) } == 1 && token.plain.count > 2
        && words.canBeSaid(token)
        // *Miller MSA*
        && (words.firstName(text.tokens[part.lowerBound]) == .name
          || token.plain.count > 3 && words.firstName(text.tokens[part.lowerBound]) != nil)
      // *Hamish Bell BSc*
      if WordKinds.suffixes.contains(token.small), token.plain.count(where: \.isUppercase) > 1 { return true }
      let isSeveral =
        token.plain.count > 2 && token.plain.last == "s" && token.plain.dropLast().allSatisfy(\.isUppercase)
      return isSeveral
        || token.isLoud && token.plain.count < 7 && !token.plain.contains("-") && !isBetween(index) && !isFamily
    }
  }

  private func name(_ tokens: Range<Int>) -> PersonName {
    let all = tokens.map { text.tokens[$0] }
    let written = all.map(\.plain)
    let loud = all.prefix { $0.isLoud }.count
    // *MILLER Anna* and *MILLER T*
    if loud > 0, loud < all.count, all[loud...].allSatisfy({ !$0.isLoud }) {
      return PersonName(given: Array(written[loud...]), family: Array(written[..<loud]))
    }
    let initials = all.reversed().prefix { $0.isInitial }.count
    if initials > 0, initials < all.count, !all[0].isInitial, words.firstName(all[0]) == nil {
      // *Miller T* and *Heath F.*
      if initials == 1, all.count == 2, !all[0].isLoud { return PersonName(written) }
      return PersonName(given: Array(written.suffix(initials)), family: Array(written.dropLast(initials)))
    }
    guard all.count > 1 else { return PersonName(written) }
    // In capitals a statement writes the family first as often as last.
    if all.allSatisfy({ $0.isLoud || $0.isInitial }), words.firstName(all[0]) == nil, !all[0].isInitial {
      return PersonName(written)
    }
    let first = all.dropFirst().firstIndex { WordKinds.particles.contains($0.small) } ?? all.count - 1
    return PersonName(given: Array(written[..<first]), family: Array(written[first...]))
  }

  private func hasTurn(_ part: Range<Int>, in passage: Range<Int>) -> Bool {
    turned(part, in: passage, isAsked: entries.isTurned(part.lowerBound)) != nil
  }

  /// *Miller, Anna* and *Miller, A. B.*: the family, a comma, and what somebody is called first.
  private func turned(
    _ part: Range<Int>, in passage: Range<Int>, isAsked: Bool
  ) -> (tokens: Range<Int>, name: PersonName, isKnown: Bool)? {
    let last = part.upperBound - 1
    // *IRA, Archer MSA*
    let second = last + 2
    if text.tokens[last].isLoud, second < passage.upperBound, !text.tokens[last + 1].isLoud, text.isJoined(second),
      text.tokens[second].isLoud,
      !words.canBeSaid(text.tokens[second])
        || text.tokens[second].plain.count < 5 && !WordKinds.suffixes.contains(text.tokens[second].small)
    {
      return nil
    }
    // *Dad, Rob*
    if part.count == 1,
      WordKinds.kin.contains(text.tokens[last].small) || WordKinds.titles.contains(text.tokens[last].small)
    {
      return nil
    }
    let isTicket = text.tokens[last].back == "/" && text.tokens[last].isLoud
    guard text.tokens[last].back == "," || isTicket, part.count(where: { !isBetween($0) }) < 4,
      last + 1 < passage.upperBound,
      text.tokens[last + 1].gap != .line, isLarge(last + 1), !isTitle(last + 1), text.tokens[last + 1].front == nil
    else { return nil }
    // *Anna Miller, Peter Smith* are two.
    if words.firstName(text.tokens[part.lowerBound]) != nil, part.count > 1, !isBetween(part.lowerBound + 1) {
      return nil
    }
    let isLoud = text.tokens[last + 1].isLoud
    var part = part
    // *INSD MILLER, ANNA*: in a line of capitals only the word before the comma is the family.
    if isLoud, !isAsked, let before = part.last(where: { $0 < last && !isBetween($0) }) {
      part = before + 1..<part.upperBound
    }
    // The next line of a list is the next entry.
    let cell = text.cells[text.cellOfToken[part.lowerBound]].tokens
    let limit = entries.isTurned(cell.lowerBound) ? cell.upperBound : passage.upperBound
    var end = last + 1
    while end < limit, end - last < 5 {
      let token = text.tokens[end]
      guard end == last + 1 || token.gap == .space || token.gap == .broken, isLarge(end) || isBetween(end),
        !words.isLabel(token), !WordKinds.suffixes.contains(token.small) || token.isInitial,
        !(isTicket && WordKinds.titles.contains(token.small))
      else { break }
      // In a line of capitals only what surely belongs to it.
      if isLoud, !isAsked, end > last + 1, words.firstName(token) == nil, !token.isInitial { break }
      end += 1
      if token.isEnd { break }
    }
    guard end > last + 1 else { return nil }
    let given = last + 1..<end
    let isKnown = words.firstName(text.tokens[last + 1]) != nil
    let isShort = given.allSatisfy { text.tokens[$0].isInitial }
    // *Estate of Anna Miller, Case No. 4* has a word there that hardly anybody is called.
    if !isAsked, !isShort, part.count(where: { !isBetween($0) }) > 1, words.firstName(text.tokens[last + 1]) != .name {
      return nil
    }
    // *Miller, CPA*
    let isDegree =
      given.count == 1 && isLoud && text.tokens[last + 1].plain.count < 5 && !text.tokens[last].isLoud && !isKnown
    // *Bristol, England*, *BUTCHER, DAYTON OH*, *Miller, Director*
    let next = end < passage.upperBound ? text.tokens[end] : nil
    let isTown = next.map { WordKinds.states.contains($0.plain) && $0.gap == .space } == true
    let hasTitle = isTicket && next.map { WordKinds.titles.contains($0.small) && $0.isLoud } == true
    guard isAsked || isKnown || isShort || hasTitle, !isTown, !isDegree,
      !WordKinds.roles.contains(text.tokens[last + 1].small)
    else {
      return nil
    }
    let name = PersonName(given: given.map { text.tokens[$0].plain }, family: part.map { text.tokens[$0].plain })
    return (part.lowerBound..<end, name, isKnown)
  }
  // MARK: Several people

  /// *Anna and Peter Miller* are two of one family.
  private func addGivenNameBeforeFamily(_ all: inout [Candidate]) {
    for index in all.indices.dropLast() {
      let (one, other) = (all[index], all[index + 1])
      let (end, start) = (one.tokens.upperBound, other.tokens.lowerBound)
      guard one.name.saying.count == 1, let family = other.name.family,
        other.name.parts[family...].contains(where: { !$0.isBetween && !$0.isInitial }), start == end + 1,
        WordKinds.and.contains(text.tokens[end].small), other.weight >= [Reason].enough,
        words.firstName(text.tokens[end - 1]) != nil || words.isUnknown(text.tokens[end - 1])
      else { continue }
      all[index].name = PersonName(
        given: [one.name.parts[0].written], family: other.name.parts[family...].map(\.written))
      all[index].reasons.append(reason(.list, .strong))
    }
  }

  /// In a row of people everybody is somebody: *Anna Miller (chair), Rosa Baker, Grace Wood*.
  private func addNeighbours(_ all: inout [Candidate]) {
    func isBeside(_ one: Candidate, _ other: Candidate) -> Bool {
      let between = one.tokens.upperBound..<max(other.tokens.lowerBound, one.tokens.upperBound)
      let isRow =
        one.tokens.last.map { text.tokens[$0].back == "," } == true
        || between.count > 0
          && between.allSatisfy { index in
            let token = text.tokens[index]
            return WordKinds.and.contains(token.small) || !token.hasLetter && !token.hasDigit || token.front == "("
              || token.back == ")"
              || token.text.hasSuffix("),")
          }
      return between.count < 3 && isRow && !between.contains { [.passage].contains(text.tokens[$0].gap) }
    }
    for _ in 0..<2 {
      for index in all.indices where all[index].weight < [Reason].enough && all[index].weight > 1 {
        let neighbours = [index - 1, index + 1].filter { all.indices.contains($0) && all[$0].weight >= [Reason].enough }
        let isOne = neighbours.contains { $0 < index ? isBeside(all[$0], all[index]) : isBeside(all[index], all[$0]) }
        if isOne { all[index].reasons.append(reason(.list, .fair)) }
      }
    }
  }
}
