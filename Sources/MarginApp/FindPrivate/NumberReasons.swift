import Foundation
import MarginUI

/// Finds the numbers on a page that can belong to somebody, and what speaks for and against each: the label beside it, its
/// shape, its check digit, how it is grouped.
struct NumberReasons {
  private let text: PageText
  private let labels: LabelsOnPage
  private let page: Int
  /// Words that are a part of something else: a date, an amount.
  private let isTaken: (Int) -> Bool
  /// Whether somebody's account stands on the page, so that the number of its bank belongs to it.
  private var hasAccount = false

  init(_ text: PageText, _ labels: LabelsOnPage, page: Int, isTaken: @escaping (Int) -> Bool) {
    (self.text, self.labels, self.page, self.isTaken) = (text, labels, page, isTaken)
  }

  func sightings() -> [Sighting] {
    let found = text.passages.flatMap { sightings(in: $0) }
    guard labels.labels.joined().contains(where: { $0.answer == .bank }),
      found.contains(where: { $0.reasons.contains { [.label, .shape].contains($0.source) && $0.kind == .number } })
    else { return found }
    var again = self
    again.hasAccount = true
    return text.passages.flatMap { again.sightings(in: $0) }
  }

  /// A row of words with digits that are one number, with the letters that belong to it.
  private struct Number {
    var tokens: Range<Int>
    /// Without the letters before and after it.
    var digits: Range<Int>
    var shape: NumberShapes.Shape?
  }

  private func sightings(in passage: Range<Int>) -> [Sighting] {
    var found: [Sighting] = []
    var index = passage.lowerBound
    var before: (end: Int, asked: [LabelsOnPage.Asking])?
    while index < passage.upperBound {
      let rest = (before?.end ?? passage.lowerBound)..<passage.upperBound
      let phone = phone(from: index, in: rest)
      guard phone != nil || isGroup(index) else {
        index += 1
        continue
      }
      let number = phone ?? bankNumber(from: index, in: rest) ?? self.number(from: index, in: rest)
      index = number.tokens.upperBound
      var asked = labels.asking(at: number.tokens.lowerBound, reach: 6)
      // *Accounts 4471 093 and 4471 094*: the second one is the same.
      if asked.isEmpty, let last = before, isListed(last.end..<number.tokens.lowerBound) {
        asked = last.asked.filter { !$0.answer.isNobodys }
      }
      before = (number.tokens.upperBound, asked)
      if let sighting = sighting(of: number, asked) { found.append(sighting) }
    }
    return found
  }

  private func isListed(_ between: Range<Int>) -> Bool {
    between.count < 2
      && between.allSatisfy { WordKinds.and.contains(text.tokens[$0].small) || text.tokens[$0].plain.isEmpty }
  }

  // MARK: Which words are one number

  private static let time = Finder(#"^\d{1,2}[:.]\d{2}(:\d{2})?([ap]\.?m)?$|^\d+(st|nd|rd|th|e|er)$"#)
  private static let count = Finder(#"^\d{1,3}(,\d{2,3})+(\.\d+)?$|^\d{1,3}(\.\d{3})+,\d{1,2}$|^\d{1,3}/\d{1,4}$"#)
  private static let unit = WordKinds.words(
    "kwh mwh km kg g mg ml l cm mm m mi miles lb lbs oz ft sq hours hrs h min minutes days weeks months years pages p pp pt"
      + " words percent stunden tage jahre monate heures jours ans mois x units pcs pieces gb mb tb w kw v")
  private static let laws = WordKinds.words(
    "cfr usc u.s.c bgb stgb sgb zpo estg ao hgb gmbhg eu ue eg ec iso bs din en ansi ieee astm nfpa omb")

  /// Whether a word can be a group of a longer number: digits and what groups them, and not a time or something counted.
  static func isRow(_ token: Token) -> Bool {
    token.isDigits && !time.isIn(token.plain) && !count.isIn(token.plain)
      && !token.text.contains(where: { "%@§=;$€£#".contains($0) })
  }

  private func isGroup(_ index: Int) -> Bool {
    let token = text.tokens[index]
    guard token.hasDigit, token.plain.count < 40, !isTaken(index), token.field == nil, !token.isWeb, !token.isCounted
    else { return false }
    // *12,500* and *1,84,500.00* are counted, and nobody's number.
    return !Self.time.isIn(token.plain) && !Self.count.isIn(token.plain)
      && !token.text.contains(where: { "%@§=;".contains($0) })
  }

  /// Digits and capitals that are written as one, a few signs long, and not grouped by themselves.
  private func isSimple(_ token: Token) -> Bool {
    let digits = token.plain.count(where: \.isNumber)
    guard digits > 0, token.plain.count < 9, !token.plain.contains(where: \.isLowercase) else { return false }
    let signs = token.plain.count { !$0.isNumber && !$0.isLetter }
    // *555-0104* goes on with the area before it.
    return signs < 2 && digits < (signs == 1 ? 8 : 7)
  }

  /// *06 92345678*, *(39) 95555-0136*
  private func isAreaCode(_ token: Token) -> Bool {
    token.isDigits && token.plain.count < 6 && (token.plain.hasPrefix("0") || token.front == "(" && token.back == ")")
  }

  /// All of a phone number, however it is grouped: *(0 61 56) 99 00-17*, *0043/1/09 00 120*. A label says that it is one, or
  /// its form.
  private func phone(from start: Int, in passage: Range<Int>) -> Number? {
    let first = text.tokens[start]
    guard let sign = first.text.first, "+(0123456789".contains(sign), isPartOfPhone(first), !isTaken(start) else {
      return nil
    }
    let isAsked = labels.asking(at: start, reach: 1).contains { $0.answer == .kind(.phone) }
    guard isAsked || sign == "+" || sign == "(" || sign == "0" else { return nil }
    var (end, digits) = (start, 0)
    while end < passage.upperBound, isPartOfPhone(text.tokens[end]), !isTaken(end) {
      let token = text.tokens[end]
      guard end == start || token.gap == .space || token.gap == .broken else { break }
      // *0131 496 0200 (24 hrs)*
      if token.text.first == "(", end > start, !text.tokens[end - 1].text.hasPrefix("+"), token.text.last != ")" {
        break
      }
      digits += token.plain.count(where: \.isNumber)
      guard digits < 16 else { break }
      end += 1
      if token.back.map({ !")-‐–−/".contains($0) }) == true { break }
    }
    while end > start, text.tokens[end - 1].plain.isEmpty { end -= 1 }
    let tokens = start..<end
    guard end > start else { return nil }
    digits = compact(tokens).count
    let written = written(tokens)
    // Without a label only what no other number looks like. *0123 456* can be anything.
    let isOther = sign == "0" && first.plain != "0" && !written.contains("/")
    let isPhone = !isOther && NumberShapes.phones.contains { $0.strength != .fair && $0.pattern.isIn(written) }
    return digits < 16 && (isPhone || isAsked && digits > 6) ? Number(tokens: tokens, digits: tokens) : nil
  }

  private func isPartOfPhone(_ token: Token) -> Bool {
    let said = token.plain.isEmpty ? token.text : token.plain
    return token.mark == nil && token.field == nil && said.allSatisfy { "0123456789+()-‐–−/.".contains($0) }
      && !Self.time.isIn(token.plain) && token.back != "%"
  }

  private func number(from start: Int, in passage: Range<Int>) -> Number {
    var end = start + 1
    // Where a label asks for a number, all groups belong to it, however long they are.
    let isAnswer = isAsked(at: start)
    if isAnswer || isSimple(text.tokens[start]) || isAreaCode(text.tokens[start])
      || text.tokens[start].text.hasPrefix("+")
    {
      // No number has more than eight groups or 34 signs, but one with a sign in each. What goes on is another one, and a
      // page full of digits isn't one number.
      var (groups, signs) = (1, text.tokens[start].plain.count)
      while signs < 34, groups < 8 || signs <= groups * 2,
        let next = next(after: end - 1, isAsked: isAnswer, in: passage)
      {
        end = next + 1
        groups += 1
        signs += text.tokens[next].plain.count
      }
    }
    var number = Number(tokens: start..<end, digits: start..<end)
    // Letters that belong to it: *QQ 12 34 56 C*, *AB 1234567*.
    let (front, back) = (letters(before: start, in: passage), letters(after: end, in: passage))
    let ways = [
      (front ?? start)..<(back ?? end), start..<(back ?? end), (front ?? start)..<end, start..<end,
    ]
    for way in ways {
      if let shape = Self.shape(of: compact(way), as: written(way)) {
        (number.tokens, number.shape) = (way, shape)
        return number
      }
    }
    // *T 020 7946 0200 F 020 7946 0201*: a whole phone number has no letters.
    let digits = written(start..<end)
    if digits.count(where: \.isNumber) > 8,
      NumberShapes.phones.contains(where: { $0.strength != .fair && $0.pattern.isIn(digits) })
    {
      return number
    }
    // A label asks for all of it, or it is an abbreviation of one or two letters: *AB 123-45678*.
    func isSentence() -> Bool {
      passage.count > 5 && text.tokens[passage.prefix(200)].allSatisfy { $0.isLoud || !$0.isLarge }
    }
    if let front, isAsked(at: front) && !isSentence() || text.tokens[front].plain.count < 3 || isNumbered(front) {
      number.tokens = front..<end
    }
    if let back, isAsked(at: start) || number.tokens.lowerBound < start {
      number.tokens = number.tokens.lowerBound..<back
    }
    return number
  }

  private func isAsked(at index: Int) -> Bool {
    labels.asking(at: index, reach: 1).contains { asked in
      switch asked.answer {
      case .kind(.tax), .kind(.number), .somebody, .reference: true
      default: false
      }
    }
  }

  private static let edition = Finder(#"^\d{1,2}[\-/](?:\d{2}|20\d{2})$"#)

  /// The next group of the same number.
  private func next(after index: Int, isAsked: Bool, in passage: Range<Int>) -> Int? {
    var next = index + 1
    guard next < passage.upperBound, !isEnd(index) else { return nil }
    // *987 – 65 – 4321*
    if text.tokens[next].plain.isEmpty, text.tokens[next].text.allSatisfy({ "-‐–−".contains($0) }) { next += 1 }
    // *CMS-1500 (02-12)*: when this edition of a form came out.
    guard next < passage.upperBound, isGroup(next),
      !(text.tokens[next].front == "(" && Self.edition.isIn(text.tokens[next].plain)),
      isAsked && [index, next].allSatisfy({ text.tokens[$0].isDigits && text.tokens[$0].plain.count < 13 })
        || isAreaCode(text.tokens[index]) && text.tokens[next].isDigits
          && (5...9).contains(text.tokens[next].plain.count(where: \.isNumber))
        || isSimple(text.tokens[next]) && (isSimple(text.tokens[index]) || text.tokens[index].text.hasPrefix("+")),
      ["(", nil].contains(text.tokens[next].front), ![.line, .passage].contains(text.tokens[next].gap)
    else { return nil }
    return next
  }

  private func isEnd(_ index: Int) -> Bool {
    let token = text.tokens[index]
    return token.back.map { !")-‐–/".contains($0) || $0 == ")" && token.front != "(" } ?? false
  }

  private func letters(before start: Int, in passage: Range<Int>) -> Int? {
    let index = start - 1
    guard index >= passage.lowerBound, text.tokens[start].gap == .space else { return nil }
    let token = text.tokens[index]
    guard !token.hasDigit, token.isLarge, !token.plain.contains(where: \.isLowercase), token.plain.count < 6,
      token.back == nil, token.front == nil, !labels.isLabelled(index), !LabelWords.joining.contains(token.small)
    else { return nil }
    return index
  }

  private func letters(after end: Int, in passage: Range<Int>) -> Int? {
    guard end < passage.upperBound, text.tokens[end].gap == .space, !isEnd(end - 1) else { return nil }
    let token = text.tokens[end]
    guard token.isInitial, token.back != ".", token.front == nil else { return nil }
    // *6620 1187 3 P Miller*
    let isName =
      end + 1 < passage.upperBound && !token.isEnd && text.tokens[end + 1].isLarge && text.tokens[end + 1].gap == .space
    return isName ? nil : end + 1
  }

  /// An IBAN is as long as its check digits say, whatever stands behind it.
  private func bankNumber(from start: Int, in passage: Range<Int>) -> Number? {
    let first = text.tokens[start].plain
    guard first.count > 3, first.prefix(2).allSatisfy({ $0.isUppercase }),
      first.dropFirst(2).prefix(2).allSatisfy(\.isNumber)
    else { return nil }
    var (letters, best) = ("", Int?.none)
    for index in start..<min(start + 10, passage.upperBound) {
      let token = text.tokens[index]
      guard index == start || token.gap != .passage, !token.plain.isEmpty, !token.plain.contains(where: \.isLowercase)
      else { break }
      letters += token.plain.filter { $0.isLetter || $0.isNumber }
      if (15...34).contains(letters.count), NumberShapes.isIBAN(letters) { best = index + 1 }
      if token.isEnd || letters.count > 34 { break }
    }
    return best.map { Number(tokens: start..<$0, digits: start..<$0, shape: NumberShapes.all[0]) }
  }

  // MARK: What speaks for it

  private func compact(_ range: Range<Int>) -> String {
    text.tokens[range].map(\.plain).joined().filter { $0.isLetter || $0.isNumber }.uppercased()
  }

  private static let dashes: Set<String> = [
    "-", "\u{2010}", "\u{2011}", "\u{2012}", "\u{2013}", "\u{2014}", "\u{2015}", "\u{2212}",
  ]
  private func written(_ range: Range<Int>) -> String {
    // *987 - 65 - 4321* is written without the spaces.
    func isDash(_ index: Int) -> Bool {
      index > range.lowerBound && index < range.upperBound - 1 && Self.dashes.contains(self.text.tokens[index].text)
    }
    var text = ""
    for index in range {
      if index > range.lowerBound, !isDash(index), !isDash(index - 1) { text += " " }
      text += self.text.tokens[index].text
    }
    if !text.utf8.allSatisfy({ $0 < 0x80 }) { text = String(text.map { Self.dashes.contains(String($0)) ? "-" : $0 }) }
    while let last = text.last, ".,;:".contains(last) { text.removeLast() }
    if text.last == ")", text.count(where: { $0 == "(" }) < text.count(where: { $0 == ")" }) { text.removeLast() }
    if text.first == "(", !text.contains(")") { text.removeFirst() }
    // *(07700 900139)*
    if text.first == "(", text.last == ")", text.count(where: { $0 == "(" }) == 1 {
      text = String(text.dropFirst().dropLast())
    }
    return text
  }

  private static func shape(of compact: String, as written: String) -> NumberShapes.Shape? {
    NumberShapes.all.first { shape in
      shape.pattern(shape.isAsWritten ? written : compact) && shape.check?(compact) != false
    }
  }

  /// *1494–1497*: pages, years or parts of a law, from one to the other. *1234-5678* is a number.
  private static func isRange(_ token: Token) -> Bool {
    let parts = token.plain.split(separator: "-")
    guard parts.count == 2, parts[0].count > 2, parts[0].count == parts[1].count, let from = Int(parts[0]),
      let to = Int(parts[1])
    else { return false }
    return from < to && to - from < from / 10
  }

  /// *DC 20410-5000*: where a letter goes, and nobody's number.
  private func isAmericanCode(_ number: Number) -> Bool {
    let last = text.tokens[number.tokens.upperBound - 1]
    guard last.plain.count == 10, AddressWords.americanCode.isIn(last.plain) else { return false }
    let start = number.tokens.upperBound - 1
    let before = text.tokens[max(start - 3, 0)..<start]
    let said = before.map(\.small)
    return before.last.map { WordKinds.states.contains($0.plain) } == true
      || said.suffix(2).contains { ["zip", "code"].contains($0) }
      || said.last.map(AddressWords.stateNames.contains) == true
      || AddressWords.stateNames.contains(said.suffix(2).joined(separator: " "))
  }

  private func sighting(of number: Number, _ asked: [LabelsOnPage.Asking]) -> Sighting? {
    let (compact, written) = (compact(number.tokens), written(number.tokens))
    var digits = compact.count(where: \.isNumber)
    // A row of years, and a year by itself.
    let groups = text.tokens[number.digits].map(\.plain)
    if groups.allSatisfy({ $0.count == 4 && ($0.hasPrefix("19") || $0.hasPrefix("20")) }), digits < 13 { return nil }
    // *3920 3920* is one number, said twice.
    if groups.count > 1, groups[0].count > 3, Set(groups).count == 1 { digits = groups[0].count(where: \.isNumber) }
    if isAmericanCode(number) { return nil }
    // *QX7T4M* is somebody's booking if a label says so.
    let isCode = compact.count > 4 && digits > 0 && isAsked(at: number.tokens.lowerBound)
    guard digits > 2 && compact.count > 3 || isCode else { return nil }

    var reasons: [Reason] = []
    func add(_ source: Reason.Source, _ kind: PrivateKind?, _ weight: Reason.Weight) {
      reasons.append(Reason(source, kind, weight, page: page))
    }
    // A free number is a phone number, whatever stands before it: *Claims: 1-800-155-0100*.
    let isFree = NumberShapes.officePhone.isIn(written)
    if isFree {
      add(.phoneShape, .phone, .certain)
    } else {
      addLabel(asked, digits: digits, at: number.tokens.lowerBound, add)
    }
    if let shape = number.shape {
      let weight: Reason.Weight =
        switch shape.strength {
        case .certain: .certain
        case .strong: .strong
        case .fair: .fair
        }
      add(.shape, shape.kind, weight)
    }
    var isGrouped = false
    let isPhone = (7...15).contains(digits) && !groups.contains { $0.contains(where: \.isLetter) }
    if isPhone, !isFree, number.shape == nil || number.shape?.strength == .fair {
      if let shape = NumberShapes.phones.first(where: { $0.pattern.isIn(written) }) {
        add(.phoneShape, .phone, shape.strength == .certain ? .certain : shape.strength == .strong ? .strong : .fair)
        isGrouped = true
        if shape.strength == .fair, isPhoneForTheMac(written) { add(.recogniser, .phone, .fair) }
      } else if digits > 8, isPhoneForTheMac(written) {
        add(.recogniser, .phone, .fair)
      }
    }
    // Nothing is said about it, and it isn't grouped like a phone number either.
    if !isGrouped, !isFree, digits > 7 || digits > 6 && compact.count > 7 { add(.longNumber, .number, .strong) }
    if !isGrouped,
      isMeasureOrLaw(number) || number.digits.count == 1 && Self.isRange(text.tokens[number.digits.lowerBound])
    {
      add(.notPrivateLabel, nil, .certain)
    }
    guard !reasons.isEmpty else { return nil }
    var sighting = Sighting(
      subject: .number(compact), text: written, page: page, tokens: number.tokens, reasons: reasons)
    if compact.count < 8, let label = asked.first(where: { !$0.tokens.isEmpty && $0.tokens.count < 4 }) {
      sighting.label = text.said(label.tokens)
    }
    return sighting
  }

  private func addLabel(
    _ asked: [LabelsOnPage.Asking], digits: Int, at start: Int,
    _ add: (Reason.Source, PrivateKind?, Reason.Weight) -> Void
  ) {
    // *Patient phone* asks for a phone number, and *Patient* alone for the number they have there.
    for one in asked.filter({ $0.answer != .somebody }) + asked.filter({ $0.answer == .somebody }) {
      switch one.answer {
      case .kind(.phone) where digits > 6: return add(.label, .phone, .certain)
      case .kind(.tax): return add(.label, .tax, .certain)
      case .kind(.number): return add(.label, .number, .certain)
      // *Customer care 020 7946 0100* isn't the number of a customer.
      case .somebody where one.place != .inLine || one.isNumbered || labels.isLabelled(start - 1):
        return add(.label, .number, .certain)
      // Long enough that it leads to one person's papers and no others, or said as in the head of a letter: *Case: 20418*.
      case .reference
      where digits > 6 || digits > 4 && (one.isNumbered || start > 0 && text.tokens[start - 1].back == ":"):
        return add(.label, .number, .strong)
      case .bank where hasAccount: return add(.label, .number, .strong)
      default: continue
      }
    }
    if asked.contains(where: { $0.answer.isNobodys || $0.answer == .reference }) {
      add(.notPrivateLabel, nil, .certain)
    }
  }

  /// *Institute, no. 12345*
  private func isNumbered(_ start: Int) -> Bool {
    guard start > 0, text.tokens[start].gap == .space || text.tokens[start].gap == .broken else { return false }
    let before = text.tokens[start - 1]
    return AskedFor.numberWords.contains(before.small) && !labels.isLabelled(start - 1)
  }

  private func isMeasureOrLaw(_ number: Number) -> Bool {
    let range = number.digits
    let after = range.upperBound < text.tokens.count ? text.tokens[range.upperBound] : nil
    if let after, after.gap == .space, !text.tokens[range.upperBound - 1].isEnd,
      Self.unit.contains(after.small) && !after.isLoud || Self.laws.contains(after.small)
    {
      return true
    }
    guard range.lowerBound > 0, text.tokens[range.lowerBound].gap != .passage else { return false }
    let before = text.tokens[range.lowerBound - 1]
    return before.text.hasSuffix("§") || Self.laws.contains(before.small) && before.isLoud
  }

  private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.phoneNumber.rawValue)
  private func isPhoneForTheMac(_ text: String) -> Bool {
    Self.detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
      .map { $0.range.length * 10 > text.utf16.count * 9 } ?? false
  }
}
