import Foundation

// Who signs, in words: what is left of *Signature of tenant* without the signature, and whether two such names can be the
// same person. Signing for somebody else can make a paper worthless, so whatever isn't certain is `unclear`.

extension Blank {
  /// Who signs at a place, as far as the page says it.
  ///
  /// With neither a role nor a name the page does say whose place it is, but in a way that can be read as two people.
  public struct Signer: Sendable, Hashable, Codable {
    /// `Tenant 1` or `Parent or guardian`, as it is printed, without the words that only ask for a signature.
    public var role: String?
    /// The name that is printed there: `Nora Ellis`.
    public var name: String?
    /// Places with the same number are signed together on their page: one beside or below the other, with nothing to
    /// read in between. Nobody signs twice there.
    public var group: Int

    public init(role: String? = nil, name: String? = nil, group: Int = 0) {
      (self.role, self.name, self.group) = (role, name, group)
    }
  }

  /// Whether two people are one.
  public enum Sameness: Sendable {
    case same, different, unclear
  }
}

/// What someone is, for comparing: `Tenant`, `Tenant's signature` and `TENANT:` are the same.
public struct SignerRole: Hashable, Sendable {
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
    let pieces = Signatory.pieces(of: text)
    let ways = pieces.split { $0.isChoice }.compactMap { Way($0.map(\.plain)) }
    guard !ways.isEmpty else { return nil }
    self.ways = Set(ways)
  }

  /// The roles that are counted from one, as in `Tenant 1`. A bare `Tenant` beside those can be any of them.
  public static func counted(among roles: some Sequence<SignerRole>) -> Set<[String]> {
    Set(roles.flatMap(\.ways).filter { $0.number == 1 }.map(\.words))
  }

  public func isSame(as other: SignerRole, counted: Set<[String]>) -> Blank.Sameness {
    func isAnyOfThem(_ way: Way) -> Bool { way.number == nil && counted.contains(way.words) }
    if ways == other.ways { return ways.contains(where: isAnyOfThem) ? .unclear : .same }
    if !ways.isDisjoint(with: other.ways) { return .unclear }
    let isMaybe = ways.contains { way in
      other.ways.contains { $0.words == way.words && (isAnyOfThem($0) || isAnyOfThem(way)) }
    }
    return isMaybe ? .unclear : .different
  }
}

extension SignerRole.Way {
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
}

/// A name of somebody, for comparing.
public struct SignerName: Hashable, Sendable {
  private let words: [String]

  public init?(_ text: String) {
    words = Asking.plain(text).split { !$0.isLetter && !"'’-".contains($0) }.map(String.init)
    guard words.count > 1 else { return nil }
  }

  /// `Nora Ellis` and `Nora May Ellis` are taken for one, `John Smith` and `John Smith Jr.` are not. `N. Ellis` can be
  /// anybody of that family.
  public func isSame(as other: SignerName) -> Blank.Sameness {
    if words == other.words || Set(words) == Set(other.words) { return .same }
    guard let first = words.first, let last = words.last, let otherFirst = other.words.first,
      last == other.words.last
    else { return .different }
    guard first == otherFirst else {
      return first.count == 1 && otherFirst.hasPrefix(first) || otherFirst.count == 1 && first.hasPrefix(otherFirst)
        ? .unclear : .different
    }
    let middles = zip(words.dropFirst().dropLast(), other.words.dropFirst().dropLast())
    return middles.allSatisfy { $0.hasPrefix($1) || $1.hasPrefix($0) } ? .same : .different
  }
}

extension Signatory {
  /// One word of a role, as it is printed and for comparing.
  struct Piece {
    var printed: String
    var plain: String
    /// Between two things that somebody can be: `Parent or guardian`.
    var isChoice: Bool { Signatory.links.contains(plain) }
  }

  /// Where words stand that may say who signs.
  enum Beside {
    /// They name the place itself. Whatever stands there beside *Signature* says whose it is, also if nobody ever put it
    /// on a list.
    case label
    /// Right under the line.
    case caption
    /// Over it, or further to the left. Only what names nothing but somebody counts there.
    case heading
  }

  /// Who is meant by some words at a place to sign. Nil if they don't say.
  static func whoSigns(_ text: String, _ beside: Beside) -> (role: String?, name: String?)? {
    var (role, name, isCounted): (String?, String?, Bool) = (nil, nil, false)
    let text = text.replacingOccurrences(of: " - ", with: ",")
    for part in text.split(whereSeparator: { ":;,()[]–—|".contains($0) }).map(String.init) {
      let pieces = pieces(of: part)
      guard !pieces.isEmpty, pieces.count <= 8 else { continue }
      if pieces.count == 1, let number = numbering(pieces[0].plain, after: [""]) {
        // `Tenant (2)`. Of `Signature 2` one only knows that it isn't everybody's.
        if let known = role { role = "\(known) \(number)" } else { isCounted = true }
        continue
      }
      let said = said(pieces)
      if isParty(pieces) || isFirm(said) || isRole(said, beside) {
        role = role ?? said
      } else if isPerson(said) {
        name = name ?? self.name(said)
      }
    }
    return role == nil && name == nil && !isCounted ? nil : (role, name)
  }

  private static func isRole(_ said: String, _ beside: Beside) -> Bool {
    switch beside {
    case .label: isRole(said) || !isPerson(said) && Blank.Purpose(label: said) == nil
    case .caption: isRole(said)
    case .heading: false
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
    // `Authorised signature` names nobody, and `Authorised representative` does.
    return pieces.allSatisfy { $0.plain.hasPrefix("authori") } ? [] : pieces
  }

  private static func said(_ pieces: [Piece]) -> String {
    let text = pieces.map(\.printed).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    let isLoud = text.count > 3 && text == text.uppercased() && !isPerson(text) && !isFirm(text)
    let quiet = isLoud ? text.lowercased() : text
    return quiet.prefix(1).uppercased() + quiet.dropFirst()
  }

  private static func name(_ said: String) -> String {
    let name = bare(said)
    return name == name.uppercased() ? name.capitalized : name
  }

  /// Whether some words name nothing but somebody: `Tenant 2`, `Co-applicant`, `Parent or legal guardian`, and not
  /// `Agreement between landlord and tenant`.
  private static func isParty(_ pieces: [Piece]) -> Bool {
    let words = pieces.flatMap { $0.plain.split(separator: "-").map(String.init) }
    func isSomebody(_ word: String) -> Bool { roles.contains(singular(word)) || parties.contains(singular(word)) }
    return words.contains(where: isSomebody)
      && words.enumerated().allSatisfy { place, word in
        isSomebody(word) || qualifiers.contains(word) || links.contains(word) || articles.contains(word)
          || numbering(word, after: Array(words[..<place])) != nil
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
    guard !roles.contains(word), !parties.contains(word) else { return word }
    for ending in ["s", "es", "n", "en"] where word.hasSuffix(ending) {
      let stem = String(word.dropLast(ending.count))
      if roles.contains(stem) || parties.contains(stem) { return stem }
    }
    return word
  }

  static let ordinals: [String: Int] = [
    "first": 1, "1st": 1, "one": 1, "second": 2, "2nd": 2, "two": 2, "third": 3, "3rd": 3, "three": 3, "fourth": 4,
    "4th": 4, "four": 4, "fifth": 5, "5th": 5, "five": 5, "erster": 1, "zweiter": 2, "premier": 1, "deuxieme": 2,
  ]
  static let articles = list("the der die das den des le la les el il lo de het het l")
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
    day time place and or x s no nr number page if applicable any der die das des dem den fur von vom im du de des le la
    les pour par del della dello do da dos das el il lo por para per van voor het ink blue black mandatory
    """)
  /// What can stand beside a role and belongs to it.
  private static let qualifiers = list(
    """
    co joint primary secondary main other additional legal authorised authorized registered lead senior junior new outgoing
    incoming named disclosing receiving personal public property independent sub responsible treating attending
    """)
  /// People who sign, and who aren't among the roles that a place to sign is recognised by.
  private static let parties = list(
    """
    spouse husband wife guarantor cosigner signer taxpayer beneficiary assignor assignee resident occupant renter grantor
    grantee affiant declarant homeowner subscriber consumer interviewer translator interpreter company child staff nurse
    clinician surgeon provider investigator researcher volunteer candidate licensor licensee franchisor franchisee insurer
    holder cardholder passenger traveller traveler adopter breeder organiser organizer artist author publisher producer
    photographer model consultant freelancer subcontractor developer architect surveyor broker realtor coborrower
    coapplicant cotenant subtenant sublandlord caregiver relative ehepartner ehegatte burge arzt mutter vater hauptmieter
    untermieter eigentumer patientin medecin garant paciente medico padre madre tutor fiador
    """)

  private static func list(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
