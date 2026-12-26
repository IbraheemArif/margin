import CoreGraphics
import FormReading
import Foundation
import MarginCore
import MarginUI

/// Whose line is whose in a document. Nobody is asked: it follows each time from the lines and the signatures on them, and
/// nothing of it is kept.
///
/// Only what is certain is signed along: the line of the same party on another page, and a line with the name that is kept
/// in *Yours*. Where nothing says who signs, that is one line on each page. Two lines on a page are never signed together
/// unless that name stands at both. Everything else is offered one by one.
///
/// A name that somebody typed at a line only ever holds back: with another name at it, a line isn't signed along.
struct Signers {
  /// A line to sign.
  struct Line {
    var place: BlankPlace
    /// What is said there about who signs. Nil if nothing is.
    var signer: Blank.Signer?
    /// The names that somebody typed there.
    var typed: [String] = []
    var area: CGRect
    var state = State.empty
    /// Nobody can tell that somebody has to sign there.
    var isOptional = false

    enum State {
      case empty
      /// With the signature that is in use.
      case signed
      /// With another one, so by somebody else.
      case signedByAnother
    }
  }

  /// A place for a date and nothing else.
  struct DateLine {
    var place: BlankPlace
    var area: CGRect
  }

  /// The lines to sign all at once, and the dates that belong to them.
  private(set) var own: [BlankPlace] = []
  private(set) var ownDates: [BlankPlace] = []
  /// Every line that can still be the person's, from the first to the last.
  private(set) var waiting: [BlankPlace] = []
  /// Dates beside lines that aren't signed. They are written with the signature and not before.
  private(set) var datesOfWaiting: Set<BlankPlace> = []
  /// Lines and dates of a party that is certainly somebody else. They aren't left to do.
  private(set) var others: Set<BlankPlace> = []
  /// Who signs `own`: `Tenant`. Empty where only one person signs.
  private(set) var names: [String] = []
  /// The same person has signed another line before.
  private(set) var hasBegun = false
  /// Every party that is named at a line.
  private(set) var parties: [String] = []
  /// What stays empty, apart from what is certainly the person's own.
  private(set) var left = Left()
  /// Nothing says that more than one person signs.
  private(set) var isOnePerson = true

  /// The line that each date belongs to.
  private var owners: [BlankPlace: BlankPlace] = [:]
  private var lines: [Line] = []
  private var known: [SignerParty?] = []
  private var printed: [[SignerName]] = []
  /// Every name at a line, printed or typed. Empty everywhere as long as none is typed.
  private var said: [[SignerName]] = []
  /// The parties at whose lines the names of more than one person are typed.
  private var several: Set<SignerParty> = []
  /// The parties that this person signs for.
  private var mine: Set<SignerParty> = []

  /// - Parameters:
  ///   - lines: In the order of reading.
  ///   - names: The names that are kept in *Yours*.
  ///   - isWhole: Every page was looked through. Until then somebody else can still turn up on a later one, so nothing is
  ///     signed all at once.
  init(_ lines: [Line], dates: [DateLine], names: [String], isWhole: Bool = true) {
    guard !lines.isEmpty else { return }
    self.lines = lines
    known = Self.parties(at: lines)
    printed = lines.map { ($0.signer?.allNames ?? []).compactMap(SignerName.init(whole:)) }
    said =
      lines.contains { !$0.typed.isEmpty }
      ? lines.map { (($0.signer?.allNames ?? []) + $0.typed).compactMap(SignerName.init(part:)) }
      : lines.map { _ in [] }
    if said.contains(where: { !$0.isEmpty }) {
      let places = Dictionary(grouping: lines.indices.filter { known[$0] != nil }) { known[$0] }
      several = Set(places.compactMap { party, places in areSeveral(among: places) ? party : nil })
    }
    parties = called(lines.indices.filter { !lines[$0].isOptional || lines[$0].state != .empty })
    waiting = lines.filter { $0.state == .empty && !$0.isOptional }.map(\.place)
    // Where somebody has signed with another signature, more than one person signs after all.
    isOnePerson =
      !lines.contains { $0.state == .signedByAnother } && !areSeveral(among: Array(lines.indices))
      && (lines.count == 1 || isBare && onPages.values.allSatisfy { $0 == 1 } || isOneParty)
    let own =
      isOnePerson
      ? lines.indices.filter { lines[$0].state == .empty && !lines[$0].isOptional }
      : isBare
        ? ownAmongBare()
        : ownAmongOthers(names.compactMap(SignerName.init(whole:)), names.compactMap(SignerName.init(part:)))
    if isWhole { self.own = own.map { lines[$0].place } } else { self.names = [] }
    findDates(dates, besides: own)
    left = left { _ in true }
  }

  /// Several people sign, and which of them this is or which line is theirs has to be said by a click.
  var asksWhose: Bool { !isOnePerson && own.isEmpty && !waiting.isEmpty }
  /// Somebody has signed with the signature that is in use.
  var hasSigned: Bool { lines.contains { $0.state == .signed } }
  /// Nobody has signed anything yet.
  var isUntouched: Bool { lines.allSatisfy { $0.state == .empty } }
  /// A signature or a name has said which party this is.
  var knowsParty: Bool { !mine.isEmpty }

  // MARK: What is certain

  private static func parties(at lines: [Line]) -> [SignerParty?] {
    // A long document says the same few words at every line.
    var byText: [String: SignerParty?] = [:]
    return lines.map { line in
      guard let text = line.signer?.party else { return nil }
      if let known = byText[text] { return known }
      let party = SignerParty(text)
      byText[text] = .some(party)
      return party
    }
  }

  /// Nothing says anywhere who signs.
  private var isBare: Bool { lines.allSatisfy { $0.signer == nil } }
  /// How many lines there are on each page.
  private var onPages: [Page.ID: Int] { Dictionary(lines.map { ($0.place.page, 1) }, uniquingKeysWith: +) }

  /// Two bare lines on a page can be for two people. Whoever has signed one goes on with the other pages, if each of
  /// those has only one.
  private mutating func ownAmongBare() -> [Int] {
    let signed = Set(lines.filter { $0.state == .signed }.map(\.place.page))
    guard !signed.isEmpty, !lines.contains(where: { $0.state == .signedByAnother }) else { return [] }
    var rest = lines.indices.filter { !signed.contains(lines[$0].place.page) && !lines[$0].isOptional }
    if areSeveral(among: Array(lines.indices)) {
      // Two people have typed their names, so only a line with one's own is certain.
      let own = lines.indices.filter { lines[$0].state == .signed }.flatMap { said[$0] }
      rest = rest.filter { index in said[index].contains { name in own.contains { Self.isOne($0, name) } } }
    }
    let count = onPages
    guard rest.allSatisfy({ count[lines[$0].place.page] == 1 }) else { return [] }
    hasBegun = true
    return rest
  }

  private struct Spot: Hashable {
    let page: Page.ID
    let party: SignerParty
  }

  /// The lines of a party that has only one on its page. A second one there can be the flatmate's, or the same person's
  /// once more, and nobody can tell.
  private var alone: Set<Int> {
    var spots: [Spot: [Int]] = [:]
    for index in lines.indices {
      if let party = known[index] {
        spots[Spot(page: lines[index].place.page, party: party), default: []].append(index)
      }
    }
    return Set(spots.values.filter { $0.count == 1 }.joined())
  }

  /// One and the same party at every line, never twice on a page, and nowhere with another name.
  private var isOneParty: Bool {
    guard known.first.flatMap(\.self) != nil, Set(known).count == 1, alone.count == lines.count else { return false }
    let names = printed.joined()
    return names.allSatisfy { name in names.first?.isCertainly(name) == true }
  }

  /// Whether one of some names is printed at a line, or none at all.
  private func isNamed(_ names: [SignerName], at index: Int) -> Bool {
    printed[index].isEmpty || printed[index].contains { name in names.contains { $0.isCertainly(name) } }
  }

  /// Whether two names, of which somebody typed one, are the same. Of a single word that is so if it is the same word.
  private static func isOne(_ a: SignerName, _ b: SignerName) -> Bool {
    a.isCertainly(b) || a.text.caseInsensitiveCompare(b.text) == .orderedSame
  }

  /// Whether names that somebody typed belong to more than one person.
  private func areSeveral(among indices: [Int]) -> Bool {
    let named = indices.lazy.map { said[$0] }.filter { !$0.isEmpty }
    guard let first = named.first else { return false }
    return named.contains { names in !names.contains { name in first.contains { Self.isOne($0, name) } } }
  }

  /// Whether what was typed at a line, or at the others of its party, speaks against signing it along.
  private func holdsBack(_ index: Int, besides signed: [Int], _ kept: [SignerName]) -> Bool {
    let own = signed.flatMap { said[$0] }
    guard !said[index].isEmpty else { return known[index].map(several.contains) ?? false }
    return !said[index].contains { name in (own.isEmpty ? kept : own).contains { Self.isOne($0, name) } }
  }

  private mutating func ownAmongOthers(_ names: [SignerName], _ kept: [SignerName]) -> [Int] {
    let signed = lines.indices.filter { lines[$0].state == .signed }
    let taken = Set(lines.indices.filter { lines[$0].state == .signedByAnother }.compactMap { known[$0] })
    let named = linesNaming(names, besides: signed)
    mine = Set((signed + named).compactMap { known[$0] })
    let (alone, byName) = (alone, Set(named))
    let called = (signed + named).flatMap { printed[$0] }
    let certain = lines.indices.filter { index in
      guard lines[index].state == .empty, !holdsBack(index, besides: signed, kept) else { return false }
      if byName.contains(index) { return !lines[index].isOptional }
      guard let party = known[index] else { return false }
      if !mine.isEmpty, mine.allSatisfy({ $0.isSame(as: party) == .different }) { others.insert(lines[index].place) }
      return !lines[index].isOptional && mine.contains(party) && !taken.contains(party) && alone.contains(index)
        && isNamed(called, at: index)
    }
    // Whoever has signed for two parties can't have two lines signed on one page either.
    let count = Dictionary(certain.map { (lines[$0].place.page, 1) }, uniquingKeysWith: +)
    let own = certain.filter { byName.contains($0) || count[lines[$0].place.page] == 1 }
    waiting.removeAll(where: others.contains)
    self.names = self.called(own)
    if self.names.isEmpty, let first = own.first {
      // Beside the name there can be others, such as the company.
      let isKept = { (text: String) in
        SignerName(whole: text).map { name in names.contains { $0.isCertainly(name) } } == true
      }
      self.names = lines[first].signer?.allNames.first(where: isKept).map { [$0] } ?? []
    }
    let theirs = Set(own.compactMap { known[$0] })
    hasBegun = signed.contains { known[$0].map(theirs.contains) == true || byName.contains($0) }
    return own
  }

  /// The lines at which the name that is kept is printed. None if two people are kept who both sign here, or if the
  /// signature that is in use stands at the line of somebody else, or another one at these: then it isn't theirs.
  private func linesNaming(_ names: [SignerName], besides signed: [Int]) -> [Int] {
    let found = lines.indices.filter { !printed[$0].isEmpty && isNamed(names, at: $0) }
    let people = names.filter { name in found.contains { isNamed([name], at: $0) } }
    guard let first = people.first, people.allSatisfy({ $0.isCertainly(first) }),
      !found.contains(where: { lines[$0].state == .signedByAnother })
    else { return [] }
    let theirs = found.compactMap { known[$0] }
    let isElsewhere = signed.contains { index in
      guard !found.contains(index) else { return false }
      guard let party = known[index], !theirs.isEmpty else { return !printed[index].isEmpty }
      return theirs.allSatisfy { $0.isSame(as: party) == .different }
    }
    return isElsewhere ? [] : found
  }

  // MARK: What is said

  /// The parties at some lines, each once.
  private func called(_ indices: [Int]) -> [String] {
    var heard: Set<SignerParty> = []
    return indices.compactMap { index in
      guard let party = known[index], heard.insert(party).inserted else { return nil }
      return lines[index].signer?.party
    }
  }

  /// Who has signed on some pages, whoever that was.
  func signed(on isMeant: (Page.ID) -> Bool) -> [String] {
    called(lines.indices.filter { lines[$0].state != .empty && isMeant(lines[$0].place.page) })
  }

  /// Lines that stay empty on some pages.
  struct Left: Equatable {
    /// The parties that are certainly somebody else.
    var others: [String] = []
    /// How many more there are for a party that has signed, or of which nobody knows.
    var more: [(party: String?, count: Int)] = []
    var isEmpty: Bool { others.isEmpty && more.isEmpty }

    static func == (a: Self, b: Self) -> Bool {
      a.others == b.others && a.more.elementsEqual(b.more, by: ==)
    }
  }

  /// The same for some of the pages.
  func left(on isMeant: (Page.ID) -> Bool) -> Left {
    let own = Set(own)
    let empty = lines.indices.filter { index in
      lines[index].state == .empty && !lines[index].isOptional && isMeant(lines[index].place.page)
        && !own.contains(lines[index].place)
    }
    var left = Left(others: called(empty.filter { others.contains(lines[$0].place) }))
    let open = Dictionary(grouping: empty.filter { !others.contains(lines[$0].place) }) { known[$0] }
    for party in called(empty) where !left.others.contains(party) {
      if let lines = open[SignerParty(party)] { left.more.append((party, lines.count)) }
    }
    if let unnamed = open[nil] { left.more.append((nil, unnamed.count)) }
    return left
  }

  // MARK: Dates

  /// - Parameter own: The lines that are signed all at once, or would be if every page was read.
  private mutating func findDates(_ dates: [DateLine], besides own: [Int]) {
    owners = Self.owners(of: dates, among: lines)
    let index = Dictionary(lines.indices.map { (lines[$0].place, $0) }, uniquingKeysWith: { first, _ in first })
    let (ownLines, theirs) = (Set(self.own), Set(own.compactMap { known[$0] }))
    for date in dates {
      guard let owner = owners[date.place], let line = index[owner] else { continue }
      if others.contains(owner) { others.insert(date.place) }
      if lines[line].state == .empty { datesOfWaiting.insert(date.place) }
      // The date beside the first signature is still empty when the others are signed. With another name at that line
      // nobody else can say when it was signed.
      let isBesideOwn =
        lines[line].state == .signed && (isOnePerson || isBare || known[line].map(theirs.contains) == true)
        && own.allSatisfy { mayBeNamedAlike(line, $0) }
      if ownLines.contains(owner) || !ownLines.isEmpty && isBesideOwn { ownDates.append(date.place) }
    }
  }

  func line(ofDate date: BlankPlace) -> BlankPlace? { owners[date] }

  /// Whether the names at two lines, printed and typed, can be one person's.
  private func mayBeNamedAlike(_ a: Int, _ b: Int) -> Bool {
    let names = [a, b].map { index in
      ((lines[index].signer?.names ?? []) + lines[index].typed).compactMap(SignerName.init(part:))
    }
    return names.contains(where: \.isEmpty) || names[0].contains { name in names[1].contains { name.mayBe($0) } }
  }

  /// The line that each date belongs to: the one in its row, or else the one right over it, which has none in its own
  /// row. Where that isn't clear it belongs to none, and is asked for like anything else.
  static func owners(of dates: [DateLine], among lines: [Line]) -> [BlankPlace: BlankPlace] {
    let onPages = Dictionary(grouping: lines, by: \.place.page)
    var owners: [BlankPlace: BlankPlace] = [:]
    for (page, dates) in Dictionary(grouping: dates, by: \.place.page) {
      guard let lines = onPages[page] else { continue }
      let found = dates.map { ($0.place, owner(of: $0, dates, lines)) }
      // One line has one date. Which of two it is can't be told.
      let count = Dictionary(grouping: found.compactMap(\.1)) { $0 }.mapValues(\.count)
      for (date, line) in found { owners[date] = line.flatMap { count[$0] == 1 ? $0 : nil } }
    }
    return owners
  }

  private static func isInRow(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minY - b.minY) <= 6 || abs(a.midY - b.midY) <= 6
  }

  private static func owner(of date: DateLine, _ dates: [DateLine], _ lines: [Line]) -> BlankPlace? {
    let row = lines.filter { isInRow($0.area, date.area) }.sorted { $0.area.minX < $1.area.minX }
    let datesInRow = dates.filter { isInRow($0.area, date.area) }.sorted { $0.area.minX < $1.area.minX }
    guard !row.isEmpty else { return lineOver(date, dates, lines) }
    if row.count == 1 {
      let after = datesInRow.first { $0.area.minX > row[0].area.minX } ?? datesInRow.last
      return after?.place == date.place ? row[0].place : nil
    }
    // `Signature, date, signature, date`, or the other way round all along. Anything else can be read in two ways.
    guard row.count == datesInRow.count, let place = datesInRow.firstIndex(where: { $0.place == date.place }) else {
      return nil
    }
    let isDateFirst = datesInRow[0].area.minX < row[0].area.minX
    let isInTurn = row.indices.allSatisfy { index in
      let (line, date) = (row[index].area.minX, datesInRow[index].area.minX)
      let isRight = isDateFirst ? date < line : line < date
      guard index + 1 < row.count else { return isRight }
      return isRight && max(line, date) < min(row[index + 1].area.minX, datesInRow[index + 1].area.minX)
    }
    return isInTurn ? row[place].place : nil
  }

  /// The line right over a date, unless the date is nearer to the one that comes next, as if it stood over that.
  private static func lineOver(_ date: DateLine, _ dates: [DateLine], _ lines: [Line]) -> BlankPlace? {
    func isInColumn(_ area: CGRect) -> Bool {
      min(area.maxX, date.area.maxX) - max(area.minX, date.area.minX) > min(area.width, date.area.width) * 0.5
    }
    let column = lines.filter { isInColumn($0.area) }
    let above = column.filter { (1...90).contains($0.area.minY - date.area.minY) }
      .sorted { $0.area.minY < $1.area.minY }
    guard let line = above.first, above.dropFirst().first.map({ $0.area.minY - line.area.minY > 6 }) != false else {
      return nil
    }
    let gap = line.area.minY - date.area.minY
    let isNearerToNext = column.contains { (0..<gap * 0.75).contains(date.area.minY - $0.area.minY) }
    let isTaken = dates.contains {
      $0.place != date.place && isInColumn($0.area) && $0.area.minY > date.area.minY && $0.area.minY < line.area.minY
    }
    let hasItsOwn = dates.contains { isInRow($0.area, line.area) }
    // A date over the first line stands over all the others as well.
    let isOver = dates.contains { other in
      isInColumn(other.area) && other.area.minY > line.area.minY
        && !column.contains { $0.area.minY > other.area.minY }
    }
    return isNearerToNext || isTaken || hasItsOwn || isOver ? nil : line.place
  }
}
