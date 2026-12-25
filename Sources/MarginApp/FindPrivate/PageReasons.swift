import Foundation
import MarginCore
import MarginUI
import NaturalLanguage

/// Everything that was seen on one page that may be private, each with its reasons. Nothing is decided here: that needs the
/// whole document.
struct PageReasons: Sendable {
  private(set) var sightings: [Sighting] = []
  /// Dates, amounts and companies, which begin off. A long statement has thousands, so only their places are kept.
  private(set) var plain: [Plain] = []
  private(set) var isAboutMoney = false

  struct Plain: Sendable {
    let kind: PrivateKind
    private let first: Int32
    private let count: Int32
    /// A number with two places after its point, which is only an amount if the document is about money.
    let isBare: Bool
    var tokens: Range<Int> { Int(first)..<Int(first + count) }

    init(_ kind: PrivateKind, _ tokens: Range<Int>, isBare: Bool = false) {
      (self.kind, first, count, self.isBare) = (kind, Int32(tokens.lowerBound), Int32(tokens.count), isBare)
    }
  }

  /// - Parameter height: Up to where words reach on the page.
  init(_ text: PageText, number index: Int, height: CGFloat) throws {
    let sense = WordSense(text.tokens)
    let labels = LabelsOnPage(text, sense)
    var taken = Set<Int>()
    for passage in text.passages {
      try Task.checkCancellation()
      let tokens = text.tokens[passage]
      sightings +=
        Self.mails(in: passage, of: text, page: index) + Self.machineLines(in: passage, of: text, page: index)
      let line = SaidLine(tokens)
      // Also the head of a column, which has no number in it.
      isAboutMoney = isAboutMoney || DateReasons.isAboutMoney(line.text)
      guard tokens.contains(where: \.hasDigit) || tokens.contains(where: { WordKinds.months.contains($0.small) }) else {
        continue
      }
      let dates = DateReasons.dates(in: line)
      for year in DateReasons.birthYears(in: line) where !dates.contains(where: { $0.overlaps(year) }) {
        taken.formUnion(year)
        sightings.append(
          Sighting(
            subject: .words(.birth, text.said(year)), text: text.said(year), page: index, tokens: year,
            reasons: [Reason(.birthWord, .birth, .certain, page: index)]))
      }
      for date in dates {
        taken.formUnion(date)
        guard let birth = DateReasons.birthReason(for: date, labels, page: index) else {
          plain.append(Plain(.date, date))
          continue
        }
        let said = text.said(date)
        sightings.append(
          Sighting(subject: .words(.birth, said), text: said, page: index, tokens: date, reasons: [birth]))
      }
      for (amount, isBare) in DateReasons.amounts(in: line) where taken.isDisjoint(with: amount) {
        taken.formUnion(amount)
        plain.append(Plain(.amount, amount, isBare: isBare))
      }
    }
    for sighting in sightings { taken.formUnion(sighting.tokens) }
    let addresses = AddressReasons(
      text: text, labels: labels, page: index, isTaken: { [taken] in taken.contains($0) }, words: sense)
    let lived = text.passages.flatMap { addresses.sightings(in: $0) }
    let places = Set(lived.flatMap(\.tokens))
    taken.formUnion(places)
    let numbers = NumberReasons(text, labels, page: index) { [taken] in taken.contains($0) }
    let counted = numbers.sightings()
    for number in counted { taken.formUnion(number.tokens) }
    let contacts = Set(
      counted.filter { $0.reasons.weight(for: .phone) >= [Reason].enough }.flatMap(\.tokens)
        + sightings.filter { $0.reasons.weight(for: .email) > 0 }.flatMap(\.tokens))
    try Task.checkCancellation()
    let names = NameReasons(
      text: text, labels: labels, page: index, isTaken: { [taken] in taken.contains($0) }, isAddress: places.contains,
      isContact: contacts.contains,
      recognised: Self.recognised(in: text), words: sense)
    let named = names.sightings()
    plain += named.companies.map { Plain(.company, $0) }
    if isAboutMoney {
      let known = Set(named.companies.joined()).union(named.people.flatMap(\.tokens))
      let amounts = Set(plain.filter { $0.kind == .amount }.flatMap(\.tokens))
      plain += Shops(text: text, labels: labels, words: sense) { [taken] in taken.contains($0) || known.contains($0) }
        .places(besides: amounts).map { Plain(.company, $0) }
    }
    let offices = Offices(
      text, labels, companies: named.companies,
      people: named.people.filter { $0.reasons.weight(for: .name) >= [Reason].enough }.map(\.tokens), height: height)
    sightings += named.people
    sightings += lived.map { sighting in
      var sighting = sighting
      sighting.isOfOffice = offices.haveAddress(sighting)
      return sighting
    }
    sightings += counted.map { sighting in
      var sighting = sighting
      sighting.isOfOffice = offices.have(sighting)
      return sighting
    }
  }

  // MARK: What says by itself what it is

  private static let mail = Finder(#"(?i)[A-Z0-9._%+'\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#)

  private static func mails(in passage: Range<Int>, of text: PageText, page: Int) -> [Sighting] {
    passage.compactMap { index in
      guard text.tokens[index].text.contains("@") else { return nil }
      var tokens = index..<index + 1
      var said = text.tokens[index].text
      // In a narrow column it goes on in the next line, or began in the one before.
      func isBroken(_ index: Int) -> Bool {
        index < passage.upperBound && [.line, .broken].contains(text.tokens[index].gap)
      }
      if said.first == "@", index > passage.lowerBound, isBroken(index) {
        tokens = index - 1..<index + 1
        said = text.tokens[index - 1].text + said
      } else if said.last == "@" || said.last == "." || !mail.isIn(said), isBroken(index + 1) {
        tokens = index..<index + 2
        said += text.tokens[index + 1].text
      }
      guard mail.isIn(said) else { return nil }
      let address = said.withoutLoosePunctuation
      var sighting = Sighting(
        subject: .words(.email, address.lowercased()), text: address, page: page, tokens: tokens,
        reasons: [Reason(.shape, .email, .certain, page: page)])
      sighting.isOfOffice = Offices.isShared(address.lowercased())
      return sighting
    }
  }

  private static func machineLines(in passage: Range<Int>, of text: PageText, page: Int) -> [Sighting] {
    let family = passage.first { text.tokens[$0].field == .family }
    return passage.compactMap { index in
      let token = text.tokens[index]
      func sighting(_ kind: PrivateKind, _ subject: Sighting.Subject) -> Sighting {
        Sighting(
          subject: subject, text: token.text.replacing("-", with: " "), page: page, tokens: index..<index + 1,
          reasons: [Reason(.machineLine, kind, .certain, page: page)])
      }
      switch token.field {
      case .number where token.hasDigit:
        return sighting(.tax, .number(token.plain.filter { $0.isLetter || $0.isNumber }))
      case .birth: return sighting(.birth, .words(.birth, token.plain))
      case .family, .given:
        let given = passage.first { text.tokens[$0].field == .given }
        let name = PersonName(
          given: given.map { text.tokens[$0].text.split(separator: "-").map(String.init) } ?? [],
          family: family.map { text.tokens[$0].text.split(separator: "-").map(String.init) } ?? [])
        return sighting(.name, .person(name))
      default: return nil
      }
    }
  }

  // MARK: What the Mac takes for somebody

  /// Which words it takes for a person's name, and which for a place or a company. It knows other ones from one version of macOS to the next, so that this is
  /// one reason among others.
  private static func recognised(in text: PageText) -> NameReasons.Recognised {
    let tagger = NLTagger(tagSchemes: [.nameType])
    var (all, starts) = ("", [(place: Int, token: Int)]())
    var count = 0
    for passage in text.passages where text.tokens[passage].contains(where: { $0.isLarge && !$0.hasDigit }) {
      // In capitals nothing looks like a name.
      let isLoud = text.tokens[passage].allSatisfy { $0.isLoud || !$0.isLarge }
      for index in passage {
        let word = isLoud ? text.tokens[index].text.capitalized : text.tokens[index].text
        starts.append((count, index))
        all += word + " "
        count += word.utf16.count + 1
      }
      all += "\n"
      count += 1
    }
    var found = NameReasons.Recognised()
    guard !all.isEmpty else { return found }
    tagger.string = all
    var place = 0
    tagger.enumerateTags(
      in: all.startIndex..<all.endIndex, unit: .word, scheme: .nameType,
      options: [.omitWhitespace, .omitPunctuation, .joinNames]
    ) { tag, range in
      guard let tag, [.personalName, .placeName, .organizationName].contains(tag) else { return true }
      let range = NSRange(range, in: all)
      while place < starts.count, starts[place].place < range.location { place += 1 }
      var next = max(place - 1, 0)
      while next < starts.count, starts[next].place < range.upperBound {
        if starts[next].place >= range.location {
          if tag == .personalName {
            found.people.insert(starts[next].token)
          } else {
            found.others.insert(starts[next].token)
          }
        }
        next += 1
      }
      return true
    }
    return found
  }
}
