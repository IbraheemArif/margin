import CoreGraphics
import Foundation

/// Which phone numbers on a page are those of an office: a free one, one that a line for customers has, and one at the edge
/// of the page beside the name of a company.
struct Offices {
  private let text: PageText
  private let labels: LabelsOnPage
  private let height: CGFloat
  private let people: [CGRect]
  /// Whether a company stands at the head or at the foot of the page.
  private let hasCompany: (head: Bool, foot: Bool)

  init(_ text: PageText, _ labels: LabelsOnPage, companies: [Range<Int>], people: [Range<Int>], height: CGFloat) {
    (self.text, self.labels, self.height) = (text, labels, height)
    let people = people.map { text.tokens[$0.lowerBound].area }
    self.people = people
    // *Praxis am Stadtpark* and *Gemeente Lelystad* say it with one word.
    let single = text.tokens.filter {
      $0.isLarge && WordKinds.isOfCompany($0) && !WordKinds.eitherCompany.contains($0.small)
    }
    let areas = companies.map { text.tokens[$0.lowerBound].area } + single.map(\.area)
    // A letter or a résumé with somebody's own name on top has their number under it.
    let top = text.cells.max { $0.area.midY < $1.area.midY }?.tokens
    let isOfPerson = top.map { top in top.count < 6 && people.contains(text.tokens[top.lowerBound].area) } == true
    hasCompany = (!isOfPerson && areas.contains { Self.isHead($0, height) }, areas.contains { Self.isFoot($0, height) })
  }

  private static func isHead(_ area: CGRect, _ height: CGFloat) -> Bool { area.midY > height * 0.88 }
  private static func isFoot(_ area: CGRect, _ height: CGFloat) -> Bool { area.midY < height * 0.09 }

  private static let lines = [
    "customer service", "customer services", "customer care", "customer support", "client services", "member services",
    "call us",
    "contact us", "telephone us", "ring us", "helpline", "help line", "hotline", "switchboard", "enquiries",
    "our office", "the office", "s office", "front desk", "reception", "for appointments",
    "kundenservice", "servicenummer", "zentrale", "service client", "atencion al cliente",
  ]

  /// Whether a label asks for the phone of a person, beside it or right before it.
  private func isOwn(_ first: Int) -> Bool {
    let start = text.passage(of: first).lowerBound
    if text.tokens[max(start, first - 2)..<first].contains(where: { Self.own.contains($0.small) }) { return true }
    return labels.asking(at: first, reach: 0).contains { $0.place != .inLine && $0.answer == .kind(.phone) }
  }
  private static let own = WordKinds.words("mobile cell handy mobil home portable movil celular cellulare direct")

  /// Somebody else answers there each day.
  private static let rooms = WordKinds.words(
    "office desk reception ward department clinic surgery pharmacy counter hotline buro empfang praxis bureau accueil oficina recepcion ufficio"
  )

  // MARK: Addresses

  private static let institutions = WordKinds.words(
    "department office bureau agency administration ministry commission authority secretariat treasury committee"
      + " ministerium bundesamt landesamt finanzamt amtsgericht behorde bezirksamt ministere prefecture mairie"
      + " ministerio agencia juzgado ayuntamiento ministero comune tribunale gemeente ministerie")

  private static let publicServices = WordKinds.words(
    "revenue health immigration postal social probation prison customs tribunals court courts civil fire weather")

  /// The street of an institution: *Officer, Department of Housing, 451 Seventh Street*. Nothing else comes between: neither
  /// somebody, who works there, nor the end of a sentence, nor a label, as in *Department of Biology. Home: 14 Alder Lane*.
  func haveAddress(_ address: Sighting) -> Bool {
    let first = address.tokens.lowerBound
    let before = max(text.passage(of: first).lowerBound, first - 14)..<first
    let last = before.last { index in
      let token = text.tokens[index]
      // *Internal Revenue Service*
      let isPublic =
        ["service", "services"].contains(token.small) && index > before.lowerBound
        && Self.publicServices.contains(text.tokens[index - 1].small)
      return token.isLarge && (isPublic || Self.institutions.contains(token.small))
    }
    guard let last else { return false }
    let between = text.tokens[last..<first]
    return !between.contains { token in
      token.back.map { ":;".contains($0) } == true || token.back == "." && token.plain.count > 3
        || people.contains(token.area)
    }
  }

  // MARK: Mail

  /// Nobody reads what comes there. *hello@…* and *hr@…* can be one person's.
  private static let nobodys = WordKinds.words(
    "noreply no-reply donotreply do-not-reply postmaster webmaster abuse spam phishing mailer-daemon")

  private static let authority = Finder(
    #"(?i)[@.](?:(?:gov|mil|gob|gouv|govt)(?:\.[a-z]{2})?|gc\.ca|bund\.de|gv\.at|admin\.ch|overheid\.nl|europa\.eu)$"#)
  /// What a mailbox of an authority is called. None of them is anybody's name.
  private static let desks = WordKinds.words(
    "info information contact office mail email help helpdesk support service services customer customers care admin"
      + " administration enquiries inquiries enquiry inquiry reception press media news newsletter privacy foia legal complaints"
      + " feedback comments comment public affairs forms form publications records registry licensing permits taxes tax payments"
      + " accounts billing benefits claims appeals jobs careers recruitment hr team hotline general questions web site"
      + " kontakt poststelle auskunft buergerservice burgerservice presse datenschutz accueil renseignements courrier"
      + " contacto informacion atencion ciudadano informatie")

  /// *no-reply@…* anywhere, and *info@…* of an authority. Whoever works there has a mailbox too, *nora.ellis@…* or
  /// *nellis@…*, so everything else is somebody's: a tick too many is one press, and a name too few can't be taken back.
  static func isShared(_ mail: String) -> Bool {
    let name = mail.prefix { $0 != "@" }.lowercased()
    if nobodys.contains(name) { return true }
    guard authority.isIn(mail) else { return false }
    let words = name.split(whereSeparator: { !$0.isLetter }).map(String.init)
    return !words.isEmpty && words.allSatisfy { desks.contains($0) || nobodys.contains($0) }
  }

  // MARK: Phones

  func have(_ number: Sighting) -> Bool {
    guard number.reasons.contains(where: { $0.kind == .phone }) else { return false }
    if NumberShapes.officePhone.isIn(number.text) { return true }
    let first = number.tokens.lowerBound
    // *Patient phone* and *Mobile* are somebody's own.
    if isOwn(first) { return false }
    let area = text.tokens[first].area
    // *You can reach me at …* is a sentence, and no letterhead.
    let isSentence = text.tokens[text.cells[text.cellOfToken[first]].tokens].count { $0.hasLetter && !$0.isLarge } > 4
    let before = text.tokens[max(text.passage(of: first).lowerBound, first - 7)..<first].map(\.small).joined(
      separator: " ")
    let near = text.tokens[max(text.passage(of: first).lowerBound, first - 3)..<first]
    if Self.lines.contains(where: before.contains) || near.contains(where: { Self.rooms.contains($0.small) }) {
      return true
    }
    // On a line with somebody, or right under them, it is theirs, also at the head of a page.
    let isBesidePerson = people.contains { person in
      abs(person.midY - area.midY) < area.height * 0.4
        || person.midY > area.midY && person.midY - area.midY < area.height * 1.8 && abs(person.minX - area.minX) < 40
    }
    if isBesidePerson { return false }
    return !isSentence
      && (hasCompany.head && Self.isHead(area, height) || hasCompany.foot && Self.isFoot(area, height))
  }
}
