import Foundation

// Who signs, in words. Signing for somebody else can make a paper worthless, so only words that are known to name a party
// say whose line it is. Everything else that may say it only keeps the line from being signed along.

extension Blank {
  /// What the page says about who signs at a place. With no party in it, something stands there that may say it and that
  /// nobody can be sure of: a heading in capitals, the name of a company, `Director`.
  public struct Signer: Sendable, Hashable, Codable {
    /// `Tenant 2` or `Parent or guardian`, as it is printed, without the words that only ask for a signature.
    public var party: String?
    /// The names of people that stand there by themselves: `Nora Ellis`.
    public var names: [String]
    /// What may be a name as well: a heading over the line, such as `House Rules`, and what is left of `Signature of Nora
    /// Ellis`. Whether it is one says only a name that is known.
    public var guesses: [String]
    /// `Physician`, `Landlord or Agent` or `Your signature`: who signs in the words at the line, if they name no party that
    /// is known. That tells two lines apart for whoever clicks one of them, and is too little for anything else.
    public var words: String?
    /// Something there keeps the line from being signed along. `words` alone don't.
    public var holdsBack: Bool
    /// Lines of one party that stand together on a page, such as three tenants under each other, have the same number.
    /// Nil if it stands by itself, or if something else is signed with each: a heading or a sentence of its own.
    public var group: Int?

    public init(
      party: String? = nil, names: [String] = [], guesses: [String] = [], words: String? = nil, holdsBack: Bool = true,
      group: Int? = nil
    ) {
      (self.party, self.names, self.guesses) = (party, names, guesses)
      (self.words, self.holdsBack, self.group) = (words, holdsBack, group)
    }

    // It is kept with a line that somebody made themselves, and there was less of it once.
    public init(from decoder: any Decoder) throws {
      let kept = try decoder.container(keyedBy: CodingKeys.self)
      self.init(
        party: try kept.decodeIfPresent(String.self, forKey: .party),
        names: try kept.decodeIfPresent([String].self, forKey: .names) ?? [],
        guesses: try kept.decodeIfPresent([String].self, forKey: .guesses) ?? [],
        words: try kept.decodeIfPresent(String.self, forKey: .words),
        holdsBack: try kept.decodeIfPresent(Bool.self, forKey: .holdsBack) ?? true,
        group: try kept.decodeIfPresent(Int.self, forKey: .group))
    }

    /// Whatever may be a name. A line is signed along only if none of them speaks against it.
    public var allNames: [String] { names + guesses }
    /// Those among `guesses` that can hardly be anything but a name.
    public var likelyNames: [String] { guesses.filter(Signatory.isName) }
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

/// Who signs in the words at a line, for comparing: `Physician`, `Company Representative`, `Your signature`, and any party.
///
/// Only for whoever has clicked a line. Such words can say much that nobody has thought of, so nothing is signed along
/// because of them.
public struct SignerCaption: Hashable, Sendable {
  private struct Way: Hashable {
    let words: Set<String>
    let number: Int?
    /// `Card holder` and `Cardholder` are the same.
    let joined: String

    func canBe(_ other: Way) -> Bool {
      if let number, let another = other.number, number != another { return false }
      if joined == other.joined { return true }
      // `Vehicle owner` and `Owner` can be one person. `Patient` and `Patient’s representative` are two.
      return !words.isDisjoint(with: other.words)
        && !words.symmetricDifference(other.words).contains(where: Signatory.isSomebody)
    }
  }

  /// `Parent or guardian` can be one or the other. None if it only says *you*: that is whoever has the paper before them,
  /// and `Spouse’s signature` beside it is for somebody else.
  private let ways: Set<Way>
  public var isYou: Bool { ways.isEmpty }

  /// Nil if nothing in it says who signs: `Signature`, `Authorised signature`, `Signature of the undersigned`.
  public init?(_ text: String) {
    if Signatory.speaksToYou(text) {
      ways = []
      return
    }
    ways = Set(
      Signatory.pieces(of: text).split { $0.isChoice && $0.plain != "of" }.compactMap { pieces in
        var (words, number): ([String], Int?) = ([], nil)
        for word in pieces.flatMap({ $0.plain.split { !$0.isLetter && !$0.isNumber }.map(String.init) }) {
          if number == nil, let count = Signatory.numbering(word, after: words) {
            number = count
          } else if !Signatory.anybody.contains(word), !Signatory.articles.contains(word) {
            words.append(Signatory.stem(word))
          }
        }
        return words.isEmpty && number == nil ? nil : Way(words: Set(words), number: number, joined: words.joined())
      })
    if ways.isEmpty { return nil }
  }

  /// `Owner` and `Vehicle owner` can be one person or two.
  public func isSame(as other: SignerCaption) -> Blank.Sameness {
    if ways == other.ways { return .same }
    return ways.contains { way in other.ways.contains { way.canBe($0) } } ? .unclear : .different
  }
}

/// A name of somebody, for comparing.
///
/// There are two questions about two names, and they have different answers. `isCertainly` is for whatever is signed or
/// offered without anybody being asked. `mayBe` is for not asking somebody who has clicked a line themselves.
public struct SignerName: Hashable, Sendable {
  /// As it is printed or typed.
  public let text: String
  /// Every word of it, for `isCertainly`.
  private let words: [String]
  /// The same taken apart, for `mayBe`. Nil if nobody is in it: a company, a title, a number.
  private let person: Person?

  /// Nil if it has fewer than two words, which is too little to be certain of anybody.
  public init?(whole text: String) {
    self.init(anyPartOf: text)
    guard words.count > 1 else { return nil }
  }

  /// Also a single word, such as *Ellis* or *Mrs Ellis*. Nil if no part of a name is in it.
  public init?(part text: String) {
    self.init(anyPartOf: text)
    guard person != nil else { return nil }
  }

  private init(anyPartOf text: String) {
    self.text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    words = Asking.plain(text).split { !$0.isLetter && !"'’-".contains($0) }.map(String.init)
    person = Person(text)
  }

  /// Whether it is the same person for certain: the same first and last name. `Nora Ellis` and `Nora May Ellis` are taken
  /// for one. `N. Ellis` can be anybody of that family, and `John Smith Jr.` is somebody else than `John Smith`.
  public func isCertainly(_ other: SignerName) -> Bool {
    guard words.count > 1, other.words.count > 1 else { return false }
    if words.sorted() == other.words.sorted() { return true }
    guard words.first == other.words.first, words.last == other.words.last else { return false }
    let middles = zip(words.dropFirst().dropLast(), other.words.dropFirst().dropLast())
    return middles.allSatisfy { $0.hasPrefix($1) || $1.hasPrefix($0) }
  }

  /// Whether it can be the same person: the last names agree, and the first names don't contradict each other. `Nora Ellis`
  /// may be `N. Ellis`, `Ellis, Nora` and `Mrs Ellis`, and is neither `Tom Ellis` nor `Nora Novak`.
  public func mayBe(_ other: SignerName) -> Bool {
    if isCertainly(other) { return true }
    guard let person, let another = other.person else { return false }
    return person.mayBe(another)
  }
}

extension SignerName {
  /// First and last names, whatever stands beside them.
  fileprivate struct Person: Hashable, Sendable {
    private enum Title: Hashable { case man, woman }

    private var first: [String] = []
    /// The parts of it, if it has a hyphen.
    private var last: [String] = []
    private var title: Title?
    /// `Jr.` and `III` tell a son from his father.
    private var generation: String?
    /// It has a single word, which can be either name.
    private var isOneWord: Bool { first.isEmpty }
    /// `Ellis Nora` can be written that way round. With a comma it is certain which is which.
    private var isInOrder = false

    init?(_ text: String) {
      let parts = text.split { ",;/()\n".contains($0) }.map(Self.plain)
      // `Lena Novak, Quill Homes Ltd` is signed by her.
      let people = parts.filter { !$0.isEmpty && $0.allSatisfy { !SignerName.companies.contains($0) } }
      var names: [[String]] = []
      for part in people {
        var words: [String] = []
        for (place, word) in part.enumerated() {
          if place > 0 || people.count > 1, let which = SignerName.generations[word] {
            generation = which
          } else if SignerName.men.contains(word) {
            title = .man
          } else if SignerName.women.contains(word) {
            title = .woman
          } else if !SignerName.titles.contains(word) {
            words.append(word)
          }
        }
        if !words.isEmpty { names.append(words) }
      }
      guard let one = names.first else { return nil }
      if names.count > 1, one.count(where: { !SignerName.particles.contains($0) }) == 1 {
        // `Ellis, Nora` and `van Dyk, Anna`, but not `Nora Ellis, lawyer`.
        (last, first) = (Self.parts(one.suffix(1)), Self.parts(names[1]))
        isInOrder = true
      } else {
        // `Ellis N.` ends with a first name.
        var words = one
        if words.count > 1, words[words.count - 1].count == 1, let place = words.firstIndex(where: { $0.count > 1 }) {
          words.append(words.remove(at: place))
          isInOrder = true
        }
        words = words.prefix(1) + words.dropFirst().filter { !SignerName.particles.contains($0) }
        (last, first) = (Self.parts(words.suffix(1)), Self.parts(words.dropLast()))
      }
      guard last.contains(where: { $0.count > 1 }) else { return nil }
    }

    func mayBe(_ other: Person) -> Bool {
      if let title, let another = other.title, title != another { return false }
      guard generation == other.generation else { return false }
      if isOneWord || other.isOneWord {
        // Whichever name it is, it has to be there. Of a first name alone nobody knows more.
        let (one, all) = isOneWord ? (last, other.last + other.first) : (other.last, last + first)
        return !Set(one).isDisjoint(with: all)
      }
      if !Set(last).isDisjoint(with: other.last) { return Self.agree(first, other.first) }
      // The other way round only counts if all of it is written out.
      return turned.map { $0.isSame(as: other) } == true || other.turned.map { $0.isSame(as: self) } == true
    }

    /// `Ellis Nora` read as `Nora Ellis`.
    private var turned: Person? {
      guard !isInOrder, let word = first.first, first.allSatisfy({ $0.count > 1 }) else { return nil }
      var other = self
      (other.last, other.first) = ([word], Array(first.dropFirst()) + last)
      return other
    }

    private func isSame(as other: Person) -> Bool {
      last == other.last && first.first == other.first.first && Self.agree(first, other.first)
    }

    /// One after the other, as far as both have them. An initial fits every name that begins with it.
    private static func agree(_ one: [String], _ other: [String]) -> Bool {
      zip(one, other).allSatisfy { a, b in a == b || (a.count == 1 || b.count == 1) && a.first == b.first }
    }

    private static func parts(_ words: some Sequence<String>) -> [String] {
      words.flatMap { $0.split(separator: "-").map(String.init) }
    }

    private static func plain(_ text: Substring) -> [String] {
      Asking.plain(String(text)).split { !$0.isLetter && !"'’-".contains($0) }.map { word in
        word.filter { !"'’".contains($0) }.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
      }.filter { !$0.isEmpty }
    }
  }

  private static func list(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }

  fileprivate static let men = list("mr sir herr monsieur")
  fileprivate static let women = list("mrs ms miss madam frau mme mlle madame sra srta")
  fileprivate static let titles = list(
    "dr mx prof professor rev dott dipl ing fdo gez sig phd md esq and und et sr")
  fileprivate static let generations = [
    "jr": "jr", "jnr": "jr", "junior": "jr", "sr": "sr", "snr": "sr", "senior": "sr", "ii": "2", "iii": "3",
  ]
  fileprivate static let particles = list("de del della der den di da dos du la le van von zu ten ter bin el af av")
  fileprivate static let companies = list(
    """
    ltd limited inc llc llp lp corp corporation company plc gmbh ag kg ohg ug sarl sas srl spa bv nv oy aps
    group holdings homes properties property estates lettings realty rentals management services agency insurance
    club society association museum school college university church library bank council trust hospital
    verein gesellschaft verband schule universitat kirche bibliothek amt hausverwaltung societe ecole mairie musee
    """)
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
    var signer = Blank.Signer(holdsBack: false)
    var parties: [String] = []
    let text = text.replacingOccurrences(of: " - ", with: ",")
    for part in text.split(whereSeparator: { ":;,()[]–—|".contains($0) }).map(String.init) {
      let whole = part.trimmingCharacters(in: .whitespaces)
      if beside != .heading, signer.words == nil, speaksToYou(whole) { signer.words = whole }
      let pieces = pieces(of: part)
      guard !pieces.isEmpty else { continue }
      if pieces.count == 1, let number = numbering(pieces[0].plain, after: [""]) {
        // `Tenant (2)`. Of `Signature 2` one only knows that it isn't everybody's.
        if let last = parties.indices.last { parties[last] += " \(number)" } else { signer.holdsBack = true }
        continue
      }
      let said = said(pieces)
      if isParty(pieces) {
        parties.append(said)
        continue
      }
      // What stands over a line is mostly a title, and what is left of `Account Holder Signature` is no name either.
      if beside != .heading, isName(whole) {
        signer.names.append(bare(whole))
        signer.holdsBack = true
        continue
      }
      if isPerson(said) { signer.guesses.append(bare(said)) }
      let isGuess = maySay(part, said, beside)
      signer.holdsBack = signer.holdsBack || isGuess
      if signer.words == nil, beside != .heading || isGuess { signer.words = words(whole, pieces, beside) }
    }
    if !parties.isEmpty {
      // `Lessee (Tenant)` is both of them.
      (signer.party, signer.words, signer.holdsBack) = (parties.joined(separator: " or "), nil, true)
    }
    return signer.holdsBack || signer.words != nil ? signer : nil
  }

  /// Words that say who signs, though they name no known party: `Physician`, `Beekeeper’s signature` and `For the band`. `Final
  /// signature`, `Signature for swimming` and `Applicant declaration` don't.
  private static func words(_ part: String, _ pieces: [Piece], _ beside: Beside) -> String? {
    var (who, all) = (pieces, words(of: part))
    // `Approved by head of department` is about whoever stands behind the `by`.
    let by = ["by", "par", "por", "door"]
    if let place = who.prefix(3).firstIndex(where: { by.contains($0.plain) }) { who.removeFirst(place + 1) }
    // `School signature and stamp`.
    if let place = who.firstIndex(where: { ["and", "und", "et", "y"].contains($0.plain) }),
      who[place...].dropFirst().allSatisfy({ isOfForms($0.plain) })
    {
      who.removeSubrange(place...)
    }
    while let first = who.first?.plain, articles.contains(first) || ["a", "an"].contains(first) { who.removeFirst() }

    let text = Self.said(who)
    let said = who.flatMap { $0.plain.split { !$0.isLetter }.map(String.init) }
    // What it is stands last in English, and in front of an `of`.
    let end = said.firstIndex(where: behind.contains) ?? said.count
    guard said.count <= 8, let head = said[..<end].last, !isName(text) else { return nil }
    let asksToSign = all.contains(where: signing.contains)
    let isOneSide = beside != .heading && isOneSide(part)
    if said.count == 1, isOrganisation(head) { return asksToSign || isOneSide ? text : nil }
    guard !isOfForms(head) else { return nil }
    if !asksToSign {
      if let place = all.prefix(3).firstIndex(where: by.contains) { all.removeFirst(place + 1) }
      // `Staff no.` asks for a number.
      let asksForMore = all.contains { !said.contains($0) && (isOfForms($0) || ["no", "nr", "page"].contains($0)) }
      guard !asksForMore, said.count <= 4 else { return nil }
      return isSomebody(head) || isOneSide ? text : nil
    }
    if said.contains(where: isSomebody) { return text }
    guard !said.contains(where: isOfForms) else { return nil }
    // Nobody could list all who sign. `Beekeeper’s signature` and `Signature of the beekeeper` can only be theirs.
    let isWhose =
      part.contains(/\p{L}['’]s?\s/)
      || zip(all, all.dropFirst()).contains { signing.contains($0) && ["of", "by", "des", "der", "du"].contains($1) }
    return isWhose ? text : nil
  }

  /// What more is said about somebody begins with one of these.
  private static let behind = list(
    "of for to if with in on by at from as du de del della di des der von vom van zum zur")

  /// `Your signature`, which says nothing about who that is.
  static func speaksToYou(_ text: String) -> Bool {
    let all = words(of: text)
    return all.contains(where: isYou) && all.contains(where: signing.contains)
      && pieces(of: text).allSatisfy { isYou($0.plain) }
  }

  /// A word without the s of the plural.
  static func stem(_ word: String) -> String {
    let one = singular(word)
    return one == word && word.count > 4 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : one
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
  /// They can be anybody who signs, so they tell nobody apart.
  static let anybody = list(
    """
    signatory signer signee undersigned person persons individual party parties authorised authorized authorising
    authorizing u s us of a an
    """)
  /// What makes somebody else of a party.
  static let isAnother = list("co joint sub secondary other additional alternate second")
  /// The words that are known to name a party. What somebody is in a firm or a club, such as `Director`, isn't one: it
  /// can stand under the lines of both sides.
  static let parties = list(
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
