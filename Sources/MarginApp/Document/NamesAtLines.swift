import CoreGraphics
import FormReading
import Foundation
import MarginCore

// Whose name stands at a line to sign, also if it was typed there and not printed.

/// A name for comparing, however it is written: `Nora Ellis`, `Ms N. Ellis` and `ELLIS, Nora` can be one person.
struct NameSaid: Hashable, Sendable {
  /// As somebody reads it.
  let text: String
  /// Without titles, companies and single letters, which two people can have in common.
  private let words: Set<String>

  /// Nil if there is nobody in it: a company, a title, a number.
  init?(_ text: String) {
    let parts = text.split { ",;/()\n".contains($0) }.map(Self.words)
    let words = Set(parts.filter { $0.isDisjoint(with: Self.companies) }.joined()).subtracting(Self.titles)
    guard !words.isEmpty else { return nil }
    self.text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    self.words = words
  }

  /// Whether both have a word in common. That is enough to let somebody sign without a question.
  func canBe(_ other: NameSaid) -> Bool { !words.isDisjoint(with: other.words) }

  /// Whether they are the same as far as `Signers` goes, which signs for somebody without another click. Of a single word
  /// there is no more to compare.
  func isSurely(_ other: NameSaid) -> Bool {
    guard let one = SignerName(text), let another = SignerName(other.text) else { return canBe(other) }
    return one.isSame(as: another)
  }

  /// Whether a text on the page can only be a name: `Lena Novak`, and not `see page 2`.
  static func isAlone(_ text: String) -> Bool {
    let words = text.split(whereSeparator: \.isWhitespace)
    return (2...4).contains(words.count) && NameSaid(text) != nil
      && words.allSatisfy { word in
        (word.first?.isUppercase == true || particles.contains(word.lowercased()))
          && word.allSatisfy { $0.isLetter || ".'’-".contains($0) }
      }
  }

  private static func words(of text: Substring) -> Set<String> {
    Set(
      text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        .filter { !"'’".contains($0) }.split { !$0.isLetter }.map(String.init).filter { $0.count > 1 })
  }

  private static func list(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }

  private static let particles = list("de del della der den di da dos du la le van von zu ten ter bin al el af av")
  private static let titles = particles.union(
    list(
      """
      dr mr mrs ms mx miss sir madam prof professor rev herr frau mme mlle monsieur madame sr sra srta sig dott dipl ing
      fdo gez jr jnr junior snr senior phd md esq and und et
      """))
  private static let companies = list(
    """
    ltd limited inc llc llp lp corp corporation company co plc gmbh ag kg ohg ug ev sarl sas srl spa bv nv oy ab aps
    group holdings homes properties property estates lettings realty rentals management services agency insurance
    club society association museum school college university church library bank council trust hospital
    verein gesellschaft verband schule universitat kirche bibliothek amt hausverwaltung societe ecole mairie musee
    """)
}

/// Which names that somebody typed belong to which line to sign.
enum NamesAtLines {
  struct Place: Equatable {
    let id: String
    let area: CGRect
  }

  /// How far a name can be over or under a line and still belong to it. Another blank such as the date fits between.
  private static let reach: CGFloat = 80
  /// The same for a name in front of a line or behind it.
  private static let reachInRow: CGFloat = 260

  /// The line that each name belongs to: the one in its row, or else the nearest right over or under it. Where names stand
  /// between two lines, those that can only be read in one way say how it is with the others.
  static func owners(of names: [Place], among lines: [Place]) -> [String: String] {
    var owners: [String: String] = [:]
    var open: [(name: Place, over: Place, under: Place)] = []
    var (above, below) = (0, 0)
    for name in names {
      let row = lines.filter { isInRow($0.area, name.area) && gap(across: $0.area, name.area) <= reachInRow }
      if let line = row.min(by: { gap(across: $0.area, name.area) < gap(across: $1.area, name.area) }) {
        owners[name.id] = line.id
        continue
      }
      let column = lines.filter { isInColumn($0.area, name.area) && abs(gap(up: $0.area, name.area)) <= reach }
      let over = column.filter { gap(up: $0.area, name.area) > 0 }.min { $0.area.minY < $1.area.minY }
      let under = column.filter { gap(up: $0.area, name.area) <= 0 }.max { $0.area.minY < $1.area.minY }
      switch (over, under) {
      case (let line?, nil): (owners[name.id], below) = (line.id, below + 1)
      case (nil, let line?): (owners[name.id], above) = (line.id, above + 1)
      case (let over?, let under?): open.append((name, over, under))
      case (nil, nil): break
      }
    }
    for (name, over, under) in open {
      let (toOver, toUnder) = (gap(up: over.area, name.area), -gap(up: under.area, name.area))
      let isUnderItsLine = toOver < toUnder * 0.75 || toUnder >= toOver * 0.75 && below >= above
      owners[name.id] = isUnderItsLine ? over.id : under.id
    }
    return owners
  }

  private static func isInRow(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minY - b.minY) <= 8 || abs(a.midY - b.midY) <= 6
  }
  private static func gap(across a: CGRect, _ b: CGRect) -> CGFloat { max(a.minX - b.maxX, b.minX - a.maxX, 0) }
  /// Positive if the line is over the name.
  private static func gap(up line: CGRect, _ name: CGRect) -> CGFloat { line.minY - name.minY }
  private static func isInColumn(_ a: CGRect, _ b: CGRect) -> Bool {
    min(a.maxX, b.maxX) - max(a.minX, b.minX) > min(a.width, b.width) * 0.5
  }
}

extension DocumentModel {
  /// The names that somebody typed at the lines to sign of a page: in a blank for a name right beside, under or over one,
  /// or as a text of its own.
  func namesTyped(on page: Page, among blanks: [FormBlank]) -> [FormBlank.ID: [String]] {
    let lines = blanks.filter { $0.kind == .signature }
    guard !lines.isEmpty else { return [:] }
    let known = Dictionary(blanks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    var typed: [(place: NamesAtLines.Place, text: String, asks: FormBlank?)] = []
    for mark in page.marks {
      let (text, asks): (String, FormBlank?)
      switch mark.kind {
      case .answer(let answer):
        let blank = answer.blank.flatMap { known[$0] }
        guard blank.map({ Self.asksForName($0) || $0.id.hasPrefix("added") && NameSaid.isAlone(answer.value) }) == true
        else { continue }
        (text, asks) = (answer.value, blank)
      case .text(let note) where NameSaid.isAlone(note.text): (text, asks) = (note.text, nil)
      default: continue
      }
      guard NameSaid(text) != nil else { continue }
      let area = asks?.area ?? mark.frame
      typed.append((NamesAtLines.Place(id: mark.id.uuidString, area: page.turn.upright(area)), text, asks))
    }
    guard !typed.isEmpty else { return [:] }
    let owners = NamesAtLines.owners(
      of: typed.map(\.place), among: lines.map { NamesAtLines.Place(id: $0.id, area: page.turn.upright($0.area)) })
    var names: [FormBlank.ID: [String]] = [:]
    var parts: [FormBlank.ID: [DetailKind: String]] = [:]
    for (place, text, asks) in typed {
      guard let line = owners[place.id] else { continue }
      // *Name of the landlord* over the line of the tenant is about somebody else.
      if let asks, let party = known[line]?.signer?.party.flatMap(SignerParty.init), asks.detail == nil,
        let named = SignerParty(asks.name), named.isSame(as: party) == .different
      {
        continue
      }
      if let part = asks?.detail, part != .name {
        parts[line, default: [:]][part] = text
      } else {
        names[line, default: []].append(text)
      }
    }
    // A first and a last name in two blanks are one name.
    for (line, part) in parts {
      names[line, default: []].append([part[.givenName], part[.familyName]].compactMap(\.self).joined(separator: " "))
    }
    return names
  }

  /// Whether a blank asks for the name of whoever signs beside it: one that the person's own fits in, or *Landlord’s name*.
  private static func asksForName(_ blank: FormBlank) -> Bool {
    if let detail = blank.detail { return [.name, .givenName, .familyName].contains(detail) }
    guard blank.kind == .line || blank.kind == .comb, blank.date == nil else { return false }
    let words = Set(blank.name.lowercased().split { !$0.isLetter }.map(String.init))
    return !words.isDisjoint(with: ["name", "nom", "nome", "naam", "nombre"])
      && words.isDisjoint(with: [
        "contact", "emergency", "employer", "company", "business", "bank", "school", "doctor", "street", "pet", "child",
        "mother", "father", "previous", "former", "account", "user", "file", "product",
      ])
  }
}
