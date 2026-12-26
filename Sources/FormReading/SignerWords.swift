import Foundation

// Who signs, in words. Signing for somebody else can make a paper worthless, so only words that are known to name a party
// say whose line it is. Everything else that may say it only keeps the line from being signed along.

extension Blank {
  /// What the page says about who signs at a place. With no party in it, something stands there that may say it and that
  /// nobody can be sure of: a heading in capitals, the name of a company, `Director`.
  public struct Signer: Sendable, Hashable, Codable {
    /// `Tenant 2` or `Parent or guardian`, as it is printed, without the words that only ask for a signature.
    public var party: String?
    /// What may be the names of people there: `Nora Ellis`. Whether it is one says only a name that is known.
    public var names: [String]

    public init(party: String? = nil, names: [String] = []) { (self.party, self.names) = (party, names) }
  }

  /// Whether two parties are one.
  public enum Sameness: Sendable {
    case same, different, unclear
  }
}

/// A party, for comparing: `Tenant`, `Tenant's signature` and `TENANT:` are the same.
public struct SignerParty: Hashable, Sendable {
  /// `Parent or guardian` can be one or the other.
  let ways: Set<Way>

  struct Way: Hashable, Sendable {
    /// Without a number, an article and the s of the plural.
    var words: [String]
    /// `Tenant 2` and `Second tenant` are number two.
    var number: Int?
  }

  /// Nil if there is nothing in it to compare.
  public init?(_ text: String) {
    let ways = Signatory.pieces(of: text).split { $0.isChoice }.compactMap { Way($0.map(\.plain)) }
    guard !ways.isEmpty else { return nil }
    self.ways = Set(ways)
  }

  /// `Tenant` and `Tenant 2`, or `Guardian` and `Legal guardian`, can be one person or two.
  public func isSame(as other: SignerParty) -> Blank.Sameness {
    if ways == other.ways { return .same }
    let isMaybe = ways.contains { way in other.ways.contains { way.canBe($0) } }
    return isMaybe ? .unclear : .different
  }
}

extension SignerParty.Way {
  fileprivate init?(_ all: [String]) {
    var (words, number): ([String], Int?) = ([], nil)
    for word in all.flatMap({ $0.split(separator: "-").map(String.init) }) {
      if number == nil, let count = Signatory.numbering(word, after: words) {
        number = count
      } else if !Signatory.articles.contains(word) {
        words.append(Signatory.singular(word))
      }
    }
    guard !words.isEmpty else { return nil }
    (self.words, self.number) = (words, number)
  }

  fileprivate func canBe(_ other: Self) -> Bool {
    if let number, let another = other.number, number != another { return false }
    // `Co-applicant` and `Applicant's parent` are somebody else than the applicant. `New` or `legal` don't say so.
    let more = Set(words).symmetricDifference(other.words)
    return more.allSatisfy { !Signatory.isAnother.contains($0) && !Signatory.parties.contains($0) }
      && !Set(words).isDisjoint(with: other.words)
  }
}

/// A name of somebody, for comparing.
public struct SignerName: Hashable, Sendable {
  private let words: [String]

  public init?(_ text: String) {
    words = Asking.plain(text).split { !$0.isLetter && !"'’-".contains($0) }.map(String.init)
    guard words.count > 1 else { return nil }
  }

  /// `Nora Ellis` and `Nora May Ellis` are taken for one. `N. Ellis` can be anybody of that family, and `John Smith Jr.`
  /// is somebody else than `John Smith`.
  public func isSame(as other: SignerName) -> Bool {
    if words.sorted() == other.words.sorted() { return true }
    guard words.first == other.words.first, words.last == other.words.last else { return false }
    let middles = zip(words.dropFirst().dropLast(), other.words.dropFirst().dropLast())
    return middles.allSatisfy { $0.hasPrefix($1) || $1.hasPrefix($0) }
  }
}

extension Signatory {
  /// One word, as it is printed and for comparing.
  struct Piece {
    var printed: String
    var plain: String
    /// Between two things that somebody can be: `Parent or guardian`.
    var isChoice: Bool { Signatory.links.contains(plain) }
  }

  /// Where words stand that may say who signs.
  enum Beside {
    /// They name the place itself, so everything there beside *Signature* may say whose it is.
    case label
    /// Right under the line.
    case caption
    /// Further to the left in the same row.
    case row
    /// Over it.
    case heading
  }

  /// What some words at a place to sign say about who does. Nil if they say nothing.
  static func whoSigns(_ text: String, _ beside: Beside) -> Blank.Signer? {
    var (parties, names, isGuess): ([String], [String], Bool) = ([], [], false)
    let text = text.replacingOccurrences(of: " - ", with: ",")
    for part in text.split(whereSeparator: { ":;,()[]–—|".contains($0) }).map(String.init) {
      let pieces = pieces(of: part)
      guard !pieces.isEmpty else { continue }
      if pieces.count == 1, let number = numbering(pieces[0].plain, after: [""]) {
        // `Tenant (2)`. Of `Signature 2` one only knows that it isn't everybody's.
        if let last = parties.indices.last { parties[last] += " \(number)" } else { isGuess = true }
        continue
      }
      let said = said(pieces)
      if isParty(pieces) {
        parties.append(said)
      } else {
        if isPerson(said) { names.append(bare(said)) }
        isGuess = isGuess || maySay(part, said, beside)
      }
    }
    // `Lessee (Tenant)` is both of them.
    let party = parties.isEmpty ? nil : parties.joined(separator: " or ")
    return party == nil && names.isEmpty && !isGuess ? nil : Blank.Signer(party: party, names: names)
  }

  /// Whether a text names a party and says nothing else: `Tenant`, `Witness (if required)`, but not `Tenant’s name`.
  static func isOnlyParty(_ text: String) -> Bool {
    let parts = text.split { ":;,()[]–—|".contains($0) }.map { pieces(of: String($0)) }.filter { !$0.isEmpty }
    return !parts.isEmpty && parts.allSatisfy(isParty)
      && Asking.plain(text).split { !$0.isLetter }.allSatisfy { !["name", "signature"].contains($0) }
  }

  /// Whether words that name no party may still say who signs: a company, a post, or in a heading whatever is set in
  /// capitals.
  private static func maySay(_ part: String, _ said: String, _ beside: Beside) -> Bool {
    if isPerson(said) || isFirm(said) || isRole(said) { return true }
    return switch beside {
    case .label: Blank.Purpose(label: said) == nil
    case .heading:
      part == part.uppercased() && part.count(where: \.isLetter) > 2 && !isPaper(part)
        && Blank.Purpose(label: part) == nil
    case .caption, .row: false
    }
  }

  /// The words without those that only ask for a signature: `tenant` of *Signature of the tenant*.
  static func pieces(of text: String) -> [Piece] {
    var pieces = text.replacingOccurrences(of: "/", with: " / ").split(whereSeparator: \.isWhitespace)
      .compactMap { word -> Piece? in
        if word == "/" { return Piece(printed: "or", plain: "or") }
        if word == "&" { return Piece(printed: "and", plain: "and") }
        let printed = withoutPossessive(String(word))
        let plain = Asking.plain(printed).trimmingCharacters(in: .punctuationCharacters)
        return plain.isEmpty || signing.contains(plain) ? nil : Piece(printed: printed, plain: plain)
      }
    func isIdle(_ piece: Piece) -> Bool { piece.isChoice || fillers.contains(piece.plain) }
    while let last = pieces.last, isIdle(last) { pieces.removeLast() }
    while let first = pieces.first, isIdle(first) { pieces.removeFirst() }
    // `Authorised signature` names nobody.
    return pieces.allSatisfy { $0.plain.hasPrefix("authori") } ? [] : pieces
  }

  private static func said(_ pieces: [Piece]) -> String {
    let text = pieces.map(\.printed).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    let isLoud = text.count > 3 && text == text.uppercased() && !isPerson(text)
    let quiet = isLoud ? text.lowercased() : text
    return quiet.prefix(1).uppercased() + quiet.dropFirst()
  }

  /// Whether some words name nothing but parties: `Tenant 2`, `Co-applicant`, `Parent or legal guardian`, and not
  /// `Agreement between landlord and tenant`.
  private static func isParty(_ pieces: [Piece]) -> Bool {
    let words = pieces.flatMap { $0.plain.split(separator: "-").map(String.init) }
    return words.count <= 8 && words.contains { parties.contains(singular($0)) }
      && words.enumerated().allSatisfy { place, word in
        parties.contains(singular(word)) || qualifiers.contains(word) || isAnother.contains(word)
          || links.contains(word) || articles.contains(word) || numbering(word, after: Array(words[..<place])) != nil
      }
  }

  /// `2`, `Second`, and the `B` of *Tenant B*.
  static func numbering(_ word: String, after words: [String]) -> Int? {
    if let number = ordinals[word] ?? Int(word), (1..<100).contains(number) { return number }
    return words.isEmpty ? nil : ["a": 1, "b": 2, "c": 3, "d": 4][word]
  }

  /// `tenant` of *Tenant’s*, and `acheteur` of *l’acheteur*. Also without the full stop or colon behind it.
  private static func withoutPossessive(_ word: String) -> String {
    var word = word.replacingOccurrences(of: "’", with: "'")
      .trimmingCharacters(in: CharacterSet(charactersIn: "'\"“”„,:;*#_()[]►▶➤"))
    let low = word.lowercased()
    if low.hasSuffix("'s") { word.removeLast(2) }
    if ["l'", "d'"].contains(where: low.hasPrefix) { word.removeFirst(2) }
    return word
  }

  /// The s of *Tenants* and of *Mieters*. `Mieterin` is somebody else than `Mieter`.
  static func singular(_ word: String) -> String {
    guard !parties.contains(word) else { return word }
    for ending in ["s", "es", "n", "en"] where word.hasSuffix(ending) {
      let stem = String(word.dropLast(ending.count))
      if parties.contains(stem) { return stem }
    }
    return word
  }

  static let ordinals: [String: Int] = [
    "first": 1, "1st": 1, "one": 1, "second": 2, "2nd": 2, "two": 2, "third": 3, "3rd": 3, "three": 3, "fourth": 4,
    "4th": 4, "four": 4, "fifth": 5, "5th": 5, "five": 5, "erster": 1, "zweiter": 2, "premier": 1, "deuxieme": 2,
  ]
  static let articles = list("the der die das den des le la les el il lo de het l")
  fileprivate static let links = list("or and oder und ou et y e o of")
  private static let signing = list(
    """
    signature signatures signed sign signing esignature e-signature unterschrift unterschriften firma firmas assinatura
    handtekening podpis underskrift signatur imza initial initials initialled
    """)
  /// They stand at the ends and say nothing about who it is.
  private static let fillers = list(
    """
    the of by for from to on in at behalf your my our please print printed name full legal required optional original
    handwritten electronic digital only here below above inside within border box line date dated
    ort datum lieu fecha lugar luogo data plaats dato sted day time place and or x s no nr number page if applicable any
    der die das des dem den fur von vom im du de des le la les pour par del della dello do da dos das el il lo por para
    per van voor het ink blue black mandatory
    """)
  /// What can stand beside a party without making it somebody else for certain.
  private static let qualifiers = list(
    """
    primary main legal authorised authorized registered lead senior junior new outgoing incoming named personal
    responsible first
    """)
  /// What makes somebody else of a party.
  fileprivate static let isAnother = list("co joint sub secondary other additional alternate second")
  /// The words that are known to name a party. What somebody is in a firm or a club, such as `Director`, isn't one: it
  /// can stand under the lines of both sides.
  fileprivate static let parties = list(
    """
    tenant landlord landlady lessor lessee owner buyer seller purchaser vendor lender borrower employer employee
    contractor subcontractor client customer supplier witness guest host member parent guardian carer caregiver student
    pupil apprentice trainee intern applicant participant patient driver sender recipient receiver donor claimant insured
    insurer mother father child spouse husband wife guarantor cosigner coapplicant coborrower cotenant beneficiary
    assignor assignee resident occupant renter lodger hirer grantor grantee affiant declarant homeowner subscriber
    consumer volunteer candidate licensor licensee franchisor franchisee cardholder passenger adopter breeder debtor
    creditor subtenant sublandlord mortgagor mortgagee pledgor
    mieter mieterin vermieter vermieterin hauptmieter untermieter kaufer verkaufer arbeitgeber arbeitnehmer
    arbeitnehmerin auftraggeber auftragnehmer zeuge zeugin vollmachtgeber bevollmachtigte darlehensgeber darlehensnehmer
    kunde kundin erziehungsberechtigte eltern mutter vater teilnehmer teilnehmerin antragsteller antragstellerin patientin
    ehepartner eigentumer burge
    bailleur locataire vendeur acheteur employeur salarie preteur emprunteur temoin proprietaire mandant mandataire garant
    propietario arrendador arrendatario vendedor comprador trabajador empleador testigo cliente prestamista prestatario
    paciente padre madre tutor fiador
    proprietario locatore conduttore venditore acquirente compratore lavoratore testimone
    huurder verhuurder koper verkoper werkgever werknemer getuige opdrachtgever
    najemca wynajmujacy sprzedajacy kupujacy pracodawca pracownik swiadek inquilino senhorio testemunha
    hyresvard hyresgast udlejer lejer
    """)

  private static func list(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
