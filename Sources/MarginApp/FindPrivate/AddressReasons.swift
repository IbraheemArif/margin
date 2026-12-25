import Foundation
import MarginUI

/// Finds where somebody lives: a street with its number, a flat, a house with a name, a town and its postcode, from the
/// first of them to the last, also over commas and lines.
struct AddressReasons {
  let text: PageText
  let labels: LabelsOnPage
  let page: Int
  let isTaken: (Int) -> Bool
  let words: WordSense

  enum Kind { case unit, house, street, weakStreet, town, code, country }
  struct Piece {
    let kind: Kind
    let tokens: Range<Int>
    var weight = Reason.Weight.weak
    /// A code with its town behind it.
    var isBeforeTown = false
  }

  func sightings(in passage: Range<Int>) -> [Sighting] {
    var found: [Sighting] = []
    var index = passage.lowerBound
    while index < passage.upperBound {
      guard mayBegin(index, in: passage), var address = address(from: index, in: passage) else {
        index += 1
        continue
      }
      let end = address.tokens.upperBound
      // *Address: Nora Ellis, 14 Alder Lane*: whoever lives there is a detail of their own.
      if let home = endOfName(at: index, before: end), let rest = self.address(from: home, in: passage),
        rest.reasons.contains(where: { $0.source == .street })
      {
        address = rest
      }
      found.append(address)
      index = max(address.tokens.upperBound, end)
    }
    return found
  }

  /// Without a look at the words after it.
  private func mayBegin(_ index: Int, in passage: Range<Int>) -> Bool {
    let token = text.tokens[index]
    guard token.field == nil,
      token.hasDigit || token.isLarge || token.text == "#" || AddressWords.latinStreets.contains(token.small)
    else { return false }
    return !token.hasDigit || token.plain.count < 9
  }

  func isStart(_ index: Int, in passage: Range<Int>) -> Bool {
    index == passage.lowerBound || [.line, .passage].contains(text.tokens[index].gap) || text.tokens[index - 1].isEnd
      || text.tokens[index].gap == .broken
        && text.cells[text.cellOfToken[index]].area.width < text.tokens[index].area.height * 20
  }
  /// Whether nothing more follows on this line, or something else after a comma.
  func isStop(_ end: Int, in passage: Range<Int>) -> Bool {
    end == passage.upperBound || isStart(end, in: passage)
  }

  private static let checks: Set<String> = ["check", "cheque", "chq", "ck"]

  /// Where the line or the part before a comma ends that says who lives there: a title or a first name, and one more word at
  /// least. Nil if it says something else.
  private func endOfName(at start: Int, before last: Int) -> Int? {
    let first = text.tokens[start]
    guard WordKinds.titles.contains(first.small) || words.firstName(first) != nil else { return nil }
    let end = (start + 1..<last).first { text.tokens[$0].gap == .line || text.tokens[$0 - 1].back == "," }
    guard let end, (2...6).contains(end - start) else { return nil }
    let isName = text.tokens[start..<end].allSatisfy { token in
      (token.isLarge || WordKinds.particles.contains(token.small)) && !token.hasDigit
        && !AddressWords.houses.contains(token.small) && !AddressWords.streets.contains(token.small)
        && !WordKinds.places.contains(token.small)
    }
    return isName ? end : nil
  }

  // MARK: From its beginning to its end

  private func address(from start: Int, in passage: Range<Int>) -> Sighting? {
    // *Check 1041 Ludlow Street Apartments LLC*: the number is that of the check.
    if start > passage.lowerBound, Self.checks.contains(text.tokens[start - 1].small), isJoined(start) { return nil }
    var pieces: [Piece] = []
    var index = start
    let all = labels.asking(at: start, reach: 3)
    // *Name and address* asks for both, and then only what looks like an address is one.
    // *Policy PA 7731* has its number there.
    if all.contains(where: {
      $0.place == .beside && !$0.isLater && [.kind(.number), .kind(.tax), .reference].contains($0.answer)
    }) {
      return nil
    }
    let isForNames = all.contains {
      $0.answer == .kind(.name) || $0.answer == .somebody || $0.answer == .kind(.company)
    }
    let asked = isForNames ? [] : all.filter { $0.answer == .kind(.address) && !$0.isLater }
    // Nobody lives behind more than a dozen of these.
    while index < passage.upperBound, pieces.count < 12, index == start || !labels.isOwnAnswer(index) {
      guard let piece = piece(at: index, after: pieces, in: passage) else {
        // *Am Neuen Tor 3 in 99999 Musterstadt*
        if let last = pieces.last, last.kind == .street, ["in", "a", "en"].contains(text.tokens[index].small),
          index + 1 < passage.upperBound,
          let code = code(at: index + 1, in: passage)
        {
          pieces.append(code)
          index = code.tokens.upperBound
          continue
        }
        break
      }
      pieces.append(piece)
      index = piece.tokens.upperBound
      // *Alder Lane Homes Ltd* is called by its street.
      if piece.kind == .street, index < passage.upperBound, isJoined(index), !text.tokens[index - 1].isEnd,
        WordKinds.legalForms.contains(text.tokens[index].small)
      {
        return nil
      }
      // Behind a point a new sentence begins, but for *St.* at the end of a line.
      if index < passage.upperBound, text.tokens[index - 1].back == ".", text.tokens[index].gap != .line,
        text.tokens[index].isLarge
      {
        break
      }
      if piece.kind == .country { break }
      // After the code another address begins.
      if piece.kind == .code, !text.tokens[..<index].isEmpty, index < passage.upperBound, !isCountry(index) { break }
    }
    let isAsked = !asked.isEmpty
    // A name of a house says nothing where nothing follows.
    while let last = pieces.last, !isAsked, last.kind == .house { pieces.removeLast() }
    guard !pieces.isEmpty else { return isAsked ? answer(from: start, asked, in: passage) : nil }
    var reasons = pieces.compactMap { piece -> Reason? in
      switch piece.kind {
      case .street: Reason(.street, .address, .strong, page: page)
      case .weakStreet: Reason(.street, .address, .weak, page: page)
      case .code: Reason(.postcode, .address, piece.weight, page: page)
      case .house:
        Reason(.houseName, .address, pieces.last?.kind == .town && isHome(piece) ? .strong : .weak, page: page)
      case .unit, .town, .country: nil
      }
    }
    if isAsked {
      if let whole = answer(from: start, asked, in: passage), whole.tokens.upperBound > index { return whole }
      reasons.append(Reason(.label, .address, .certain, page: page))
    }
    guard reasons.weight(for: .address) >= [Reason].enough else { return nil }
    return sighting(start..<pieces[pieces.count - 1].tokens.upperBound, pieces, reasons)
  }

  /// *Low Fold Farm, Askrigg*: a house where somebody lives, and its town.
  private func isHome(_ house: Piece) -> Bool {
    house.tokens.count > 1 && house.tokens.contains { AddressWords.homes.contains(text.tokens[$0].small) }
  }

  private func sighting(_ tokens: Range<Int>, _ pieces: [Piece], _ reasons: [Reason]) -> Sighting {
    var keys = Set(pieces.filter { $0.kind == .street || $0.kind == .weakStreet }.map { key($0.tokens) })
    if keys.isEmpty {
      keys = Set(
        pieces.filter { $0.kind == .code || $0.kind == .house }.map { text.tokens[$0.tokens].map(\.small).joined() })
    }
    if keys.isEmpty { keys = [text.tokens[tokens].map(\.small).joined()] }
    // The street and a house with a name lead there by themselves, and the town doesn't.
    let parts = pieces.filter {
      $0.kind == .street && text.tokens[$0.tokens].contains(where: \.hasDigit)
        || $0.kind == .house && $0.tokens.count > 1
    }
    .map { said($0.tokens) }
    return Sighting(
      subject: .address(keys, parts: parts), text: said(tokens), page: page, tokens: tokens, reasons: reasons)
  }

  private func said(_ tokens: Range<Int>) -> String {
    text.tokens[tokens].map(\.text).joined(separator: " ").withoutLoosePunctuation
  }

  /// The number and the first word of a street, so that *12 Elm Ct.* and *12 Elm Court* are one.
  private func key(_ tokens: Range<Int>) -> String {
    let all = text.tokens[tokens].filter { !$0.plain.isEmpty }
    let number = all.first(where: \.hasDigit)?.small ?? ""
    let name = all.first {
      !$0.hasDigit && $0.isLarge && !AddressWords.latinStreets.contains($0.small)
        && !AddressWords.directions.contains($0.small)
    }
    return number + " " + (name?.small ?? "")
  }

  /// What stands in a cell that asks for an address: all of it, whatever it is called.
  private func answer(from start: Int, _ asked: [LabelsOnPage.Asking], in passage: Range<Int>) -> Sighting? {
    guard let place = asked.first?.place, isStart(start, in: passage) || place == .inLine,
      text.tokens[start].isLarge || text.tokens[start].hasDigit, !isTaken(start),
      !words.isLabel(text.tokens[start])
    else { return nil }
    let cell = text.cells[text.cellOfToken[start]]
    // *City, state* asks for one line, and an address goes on in the next ones.
    var end = start
    while end < passage.upperBound, end - start < 14 {
      let token = text.tokens[end]
      if end > start,
        labels.isOwnAnswer(end)
          || token.gap == .line && (labels.isLabel[text.cellOfToken[end]] || token.hasDigit && token.back == ".")
      {
        break
      }
      if end > start, token.gap == .line, place == .inLine || !token.isLarge && !token.hasDigit { break }
      if token.plain.contains("@")
        || token.hasLetter && !token.isLarge && !WordKinds.particles.contains(token.small) && !token.hasDigit
      {
        break
      }
      if isTaken(end), token.plain.count > 6 { break }
      end += 1
      if place == .inLine, token.back == "." && end > start + 2 || token.back == ";" { break }
    }
    // The beginning of a sentence is no address.
    guard end > start,
      end >= cell.tokens.upperBound || text.tokens[end - 1].isEnd || end == passage.upperBound
        || text.tokens[end].gap == .line
    else { return nil }
    let tokens = start..<end
    guard tokens.count > 1 || words.isName(text.tokens[start]) || text.tokens[start].plain.count > 4,
      looksLikeAddress(tokens)
    else { return nil }
    let weight: Reason.Weight =
      place == .inLine && text.tokens[start - 1].back != ":" && text.tokens[start].gap == .space ? .fair : .certain
    guard weight == .certain else { return nil }
    return sighting(tokens, [], [Reason(.label, .address, weight, page: page)])
  }

  /// *Generally* and *The IRS* begin a sentence behind *Address change.*, and *Prov./Terr./State* is what a form asks for.
  private func looksLikeAddress(_ tokens: Range<Int>) -> Bool {
    let (all, last) = (text.tokens[tokens], text.tokens[tokens.upperBound - 1])
    // *Netflix.com*, *Kroger #0412*, *Columbia Gas*
    let isShop =
      all.contains(where: \.isWeb)
      || last.text.hasPrefix("#") && !AddressWords.units.contains(all[tokens.lowerBound].small)
      || WordKinds.isOfCompany(last) && !AddressWords.houses.contains(last.small)
        && !AddressWords.streets.contains(last.small)
    if isShop, !all.contains(where: { AddressWords.streets.contains($0.small) }) { return false }
    return all.contains { token in
      if token.hasDigit { return true }
      let parts = token.small.split(whereSeparator: { "/.".contains($0) })
      if parts.count > 1, parts.allSatisfy({ LabelWords.certain.contains(String($0)) || $0.count < 5 }) { return false }
      if AddressWords.houses.contains(token.small) || AddressWords.streets.contains(token.small) { return true }
      return token.hasLetter && !words.isCommon(token) && words.canBeSaid(token) && !words.isLabel(token)
    }
  }

  // MARK: Its pieces

  private func piece(at index: Int, after pieces: [Piece], in passage: Range<Int>) -> Piece? {
    let isFirst = pieces.isEmpty
    let hasStreet = pieces.contains { $0.kind == .street || $0.kind == .weakStreet }
    if let unit = unit(at: index, isAfterStreet: hasStreet, in: passage) { return unit }
    if !hasStreet,
      let street = street(
        at: index, isAfterHouse: pieces.contains { $0.kind == .house || $0.kind == .unit }, in: passage)
    {
      return street
    }
    if let code = code(at: index, in: passage) { return code }
    guard isStart(index, in: passage) || isFirst || isBeforeCode(index, in: passage) else { return nil }
    let isAfterSmall = index > passage.lowerBound && !text.tokens[index - 1].isLarge && !text.tokens[index - 1].hasDigit
    if !hasStreet, isStart(index, in: passage) || isAfterSmall,
      let house = house(at: index, isInBlock: pieces.last?.kind == .house, in: passage)
    {
      return house
    }
    if isCountry(index), !isFirst { return Piece(kind: .country, tokens: index..<index + 1) }
    // *Low Fold Farm, Askrigg*
    let isAfterHome = pieces.last.map { $0.kind == .house && isHome($0) } == true
    return town(at: index, isFirst: isFirst, isAfterStreet: hasStreet || isAfterHome, in: passage)
  }

  private func isCountry(_ index: Int) -> Bool {
    AddressWords.countries.contains(text.tokens[index].small) && text.tokens[index].isLarge
  }

  private static let scottishFlat = Finder(#"^(\d{1,2}|G|B)F\d{1,2}$|^\d/\d$"#)
  private static let ordinal = Finder(#"^\d{1,3}(st|nd|rd|th)$"#)
  private static let number = Finder(#"^\d{1,5}[A-Za-z]?(?:[\-/]\d{0,4}[A-Za-z]?){0,3}$"#)
  private func isNumber(_ index: Int) -> Bool {
    let token = text.tokens[index]
    // *9. Informant* is the ninth blank of a form.
    return token.hasDigit && token.back != "." && !isTaken(index) && Self.number.isIn(token.plain)
      && !token.text.contains(where: { "%$€£:".contains($0) })
  }

  func isJoined(_ index: Int) -> Bool { text.tokens[index].gap == .space || text.tokens[index].gap == .broken }

  /// Words with capitals from here on, up to a comma or the end of a line.
  func capitals(from start: Int, atMost most: Int, in passage: Range<Int>) -> Range<Int> {
    var end = start
    while end < passage.upperBound, end - start < most {
      let token = text.tokens[end]
      guard end == start || isJoined(end), token.hasLetter, token.front == nil || end == start else { break }
      let isBetween =
        end > start && ["of", "the", "on", "upon", "le", "in"].contains(token.small)
        || WordKinds.particles.contains(token.small)
      // *1902 S 11TH ST*
      let isOrdinal = Self.ordinal.isIn(token.small)
      guard token.isLarge && !token.hasDigit || isBetween && end > start || isOrdinal else { break }
      end += 1
      // *W. Main St. at*
      if token.isEnd,
        !(token.back == "." && token.plain.count < 5 && end < passage.upperBound && isJoined(end)
          && !AddressWords.streets.contains(token.small))
      {
        break
      }
      if token.isPossessive, end < passage.upperBound, !text.tokens[end].isLarge { break }
    }
    while end > start, !text.tokens[end - 1].isLarge { end -= 1 }
    return start..<end
  }

  private func street(at index: Int, isAfterHouse: Bool, in passage: Range<Int>) -> Piece? {
    if let box = box(at: index, in: passage) { return box }
    let token = text.tokens[index]
    if isNumber(index) {
      var next = index + 1
      // *4 bis, rue …*
      if next < passage.upperBound, ["bis", "ter", "quater"].contains(text.tokens[next].small) { next += 1 }
      guard next < passage.upperBound, isJoined(next) else { return nil }
      if let latin = latin(at: next, needsNumber: false, in: passage) {
        return Piece(kind: .street, tokens: index..<latin)
      }
      guard token.back == nil || token.back == "," else { return nil }
      let run = capitals(from: next, atMost: 5, in: passage)
      // *BLEEP 4417 FOR REG. MILLER*
      guard !run.isEmpty, !words.isLabel(text.tokens[run.lowerBound]) || run.count > 1,
        !run.contains(where: { ["for", "to", "from", "with", "by", "per", "or"].contains(text.tokens[$0].small) })
      else { return nil }
      if let last = run.dropFirst().last(where: { AddressWords.streets.contains(text.tokens[$0].small) }) {
        var end = last + 1
        while end < run.upperBound,
          AddressWords.houses.contains(text.tokens[end].small)
            || AddressWords.directions.contains(text.tokens[end].small)
        { end += 1 }
        // *1111 Constitution Ave. NW*
        if end == run.upperBound, text.tokens[end - 1].back == ".", end < passage.upperBound, isJoined(end),
          text.tokens[end].isLarge, AddressWords.directions.contains(text.tokens[end].small)
        {
          end += 1
        }
        return Piece(kind: .street, tokens: index..<end)
      }
      // *19 Upper Steps* over a town and its postcode is a street as well.
      let isLine = isStart(index, in: passage) && isStop(run.upperBound, in: passage)
      return isLine && !run.contains { words.isLabel(text.tokens[$0]) }
        ? Piece(kind: .weakStreet, tokens: index..<run.upperBound) : nil
    }
    guard token.hasLetter else { return nil }
    if token.isLarge || !words.isEnglish, let end = latin(at: index, needsNumber: true, in: passage) {
      return Piece(kind: .street, tokens: index..<end)
    }
    if let end = joined(at: index, in: passage) { return Piece(kind: .street, tokens: index..<end) }
    // *Mill House, Station Lane, …*
    guard isAfterHouse, token.isLarge else { return nil }
    let run = capitals(from: index, atMost: 4, in: passage)
    let isStreet = run.count > 1 && AddressWords.streets.contains(text.tokens[run.upperBound - 1].small)
    return isStreet ? Piece(kind: .street, tokens: run) : nil
  }

  /// *rue du Moulin*, *Calle Mayor 12*. Returns where it ends.
  private func latin(at index: Int, needsNumber: Bool, in passage: Range<Int>) -> Int? {
    // *C/ Mayor 12* and *C. Mayor 12* are streets, and *Schedule C (Form 1040)* isn't.
    guard AddressWords.latinStreets.contains(text.tokens[index].small),
      text.tokens[index].back == nil && text.tokens[index].plain.count > 1
        || [".", "/"].contains(text.tokens[index].back)
    else { return nil }
    var end = index + 1
    var hasName = false
    while end < passage.upperBound, end - index < 8, isJoined(end) || text.tokens[end - 1].back == "/" {
      let token = text.tokens[end]
      let isBetween = WordKinds.particles.contains(token.small) || ["et", "aux", "au", "l", "d"].contains(token.small)
      if token.hasDigit { break }
      guard token.isLarge || isBetween || token.small.hasPrefix("l'") || token.small.hasPrefix("d'") else { break }
      hasName = hasName || token.isLarge || token.plain.contains { "'’".contains($0) }
      end += 1
      if token.isEnd { break }
    }
    guard hasName else { return nil }
    guard needsNumber else { return end }
    // *Calle Mayor, 8*
    let number = end
    guard number < passage.upperBound,
      isJoined(number) || text.tokens[number - 1].back == "," && text.tokens[number].gap == .space, isNumber(number),
      text.tokens[number].plain.count < 5
    else {
      return nil
    }
    return number + 1
  }

  /// *Birkenallee 9*, *Lange Str. 5*, *Am Neuen Tor 3*
  private func joined(at index: Int, in passage: Range<Int>) -> Int? {
    let token = text.tokens[index]
    guard token.isLarge else { return nil }
    let run = capitals(from: index, atMost: 4, in: passage)
    guard !run.isEmpty, run.upperBound < passage.upperBound else { return nil }
    let last = text.tokens[run.upperBound - 1]
    // *Alte Birkenallee 5*, and not *Anna Miller* over *Birkenallee 5*.
    let isOwn = run.count == 1 || run.count == 2 && AddressWords.beforeStreets.contains(token.small)
    let isStreet =
      isOwn && last.plain.count > 5 && AddressWords.joinedStreets.isIn(last.small) && !words.isCommon(last)
      || AddressWords.partedStreets.contains(last.small)
    let isPlace = words.language == .german && AddressWords.beforeStreets.contains(token.small) && run.count > 1
    guard isStreet || isPlace, isJoined(run.upperBound), isNumber(run.upperBound),
      text.tokens[run.upperBound].plain.count < 6 || text.tokens[run.upperBound].plain.contains("/"),
      last.back == nil || last.back == "."
    else { return nil }
    return run.upperBound + 1
  }

  /// *PO Box 100*, *RR 5 Box 12*
  private func box(at index: Int, in passage: Range<Int>) -> Piece? {
    let few = text.tokens[index..<min(index + 5, passage.upperBound)].map(\.small)
    // *RR 5 Box 12*
    if few.count > 3, few[0] == "rr", few[2] == "box", text.tokens[index + 1].hasDigit, text.tokens[index + 3].hasDigit
    {
      return Piece(kind: .street, tokens: index..<index + 4)
    }
    // *BP 100* is a box in French and something else in a doctor's letter.
    if few.first == "bp", words.language != .french { return nil }
    for box in AddressWords.boxes {
      let count = box.split(separator: " ").count
      guard few.count > count, few[..<count].joined(separator: " ") == box,
        text.tokens[index].isLoud || count > 1 || box.count > 4,
        text.tokens[index + count].hasDigit
      else { continue }
      return Piece(kind: .street, tokens: index..<index + count + 1)
    }
    return nil
  }

  private func unit(at index: Int, isAfterStreet: Bool, in passage: Range<Int>) -> Piece? {
    let token = text.tokens[index]
    let next = index + 1 < passage.upperBound && isJoined(index + 1) ? text.tokens[index + 1] : nil
    func piece(_ end: Int) -> Piece {
      let hasSide = end < passage.upperBound && isJoined(end) && AddressWords.sides.contains(text.tokens[end].small)
      return Piece(kind: .unit, tokens: index..<(hasSide ? end + 1 : end))
    }
    if token.text.hasPrefix("#") {
      if token.hasDigit, token.plain.count < 5 { return piece(index + 1) }
      return next?.hasDigit == true && (next?.plain.count ?? 9) < 5 ? piece(index + 2) : nil
    }
    // *3º B*
    if token.hasDigit, token.plain.count < 4, token.text.contains(where: { "ºª°".contains($0) }) {
      return piece(next?.isInitial == true ? index + 2 : index + 1)
    }
    // *2F1, 88 Mill Row*: the second floor of a house in Scotland, and its first door.
    if token.back == ",", Self.scottishFlat.isIn(token.plain) { return Piece(kind: .unit, tokens: index..<index + 1) }
    // *3e étage*, *2. OG*
    if token.hasDigit, token.plain.count < 5, let next, AddressWords.floors.contains(next.small), !isTaken(index) {
      return piece(index + 2)
    }
    guard token.isLarge || isAfterStreet, AddressWords.units.contains(token.small), !token.isEnd || token.back == ".",
      let next
    else { return nil }
    let isNumber =
      next.hasDigit && next.plain.count < 6 || next.plain.count == 1 && next.isLarge
      || next.isLoud && next.plain.count < 3
    return isNumber && !isTaken(index + 1) ? piece(index + 2) : nil
  }

  private func house(at index: Int, isInBlock: Bool, in passage: Range<Int>) -> Piece? {
    var run = capitals(from: index, atMost: 5, in: passage)
    // *Teach na Mara* is written with small words between.
    let line = text.cells[text.cellOfToken[index]].tokens
    if isNamed(before: index, in: passage) || isInBlock, line.lowerBound == index, line.count < 6,
      !text.tokens[line].dropLast().contains(where: { $0.back == "," }),
      text.tokens[index].isLarge,
      text.tokens[line.upperBound - 1].isLarge, !text.tokens[line].contains(where: \.hasDigit)
    {
      run = line
    }
    guard !run.isEmpty, isStop(run.upperBound, in: passage),
      !words.isLabel(text.tokens[index]) || AddressWords.houseArticles.contains(text.tokens[index].small)
        || AddressWords.houses.contains(text.tokens[index].small)
    else { return nil }
    // The lines between a person and their street or their code: *Bryn Awel*, *Teach na Mara*.
    if index > passage.lowerBound, isNamed(before: index, in: passage) || isInBlock, run.count < 5,
      leadsToAddress(run.upperBound, in: passage),
      run.allSatisfy({
        ($0 > index || words.firstName(text.tokens[$0]) == nil) && !text.tokens[$0].isInitial && !isCompany($0)
          && !WordKinds.titles.contains(text.tokens[$0].small)
      })
    {
      return Piece(kind: .house, tokens: run)
    }
    let hasHouse = run.contains { AddressWords.houses.contains(text.tokens[$0].small) }
    let hasArticle = run.count > 1 && AddressWords.houseArticles.contains(text.tokens[index].small)
    guard hasHouse && run.count > 1 || hasArticle, !run.contains(where: { isCompany($0) }) else { return nil }
    return Piece(kind: .house, tokens: run)
  }

  /// Whether a street or a code comes within the next three lines, and nothing but short ones before it.
  private func leadsToAddress(_ index: Int, in passage: Range<Int>) -> Bool {
    var line = index
    for _ in 0..<3 {
      guard line < passage.upperBound, isStart(line, in: passage) else { return false }
      let end = text.cells[text.cellOfToken[line]].tokens.upperBound
      if isNumber(line), street(at: line, isAfterHouse: false, in: passage) != nil { return true }
      if (line..<end).contains(where: { code(at: $0, in: passage).map { $0.weight == .strong } == true }) {
        return true
      }
      guard text.tokens[line].isLarge, end - line < 5, !labels.isLabel[text.cellOfToken[line]] else { return false }
      line = end
    }
    return false
  }

  /// Whether the line above begins with a title or a first name.
  private func isNamed(before index: Int, in passage: Range<Int>) -> Bool {
    guard text.tokens[index].gap == .line || text.tokens[index].gap == .broken else { return false }
    let line = text.cells[text.cellOfToken[index - 1]].tokens
    let first = text.tokens[line.lowerBound]
    return line.count < 7 && (WordKinds.titles.contains(first.small) || words.firstName(first) != nil)
  }

  func isCompany(_ index: Int) -> Bool {
    let small = text.tokens[index].small
    return WordKinds.isOfCompany(text.tokens[index]) && !WordKinds.eitherCompany.contains(small)
      && !AddressWords.houses.contains(small)
  }
}
