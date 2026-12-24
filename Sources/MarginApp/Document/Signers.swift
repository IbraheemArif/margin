import CoreGraphics
import FormReading
import Foundation
import MarginCore
import MarginUI

/// Whose line is whose in a document. Nobody is asked: the first signature says who somebody is, or the name at a line that
/// is also kept in *Yours*. It is worked out from the lines and the signatures on them, and nothing of it is kept.
struct Signers {
  /// A line to sign.
  struct Line {
    var place: BlankPlace
    /// Who is named there. Nil if nobody is.
    var signer: Blank.Signer?
    var area: CGRect
    var isSigned = false
    /// Nobody can tell that somebody has to sign there.
    var isOptional = false
  }

  /// A place for a date and nothing else.
  struct DateLine {
    var place: BlankPlace
    var area: CGRect
  }

  /// The lines to sign all at once, and the dates that belong to them. Empty as long as nobody knows whose they are.
  private(set) var own: [BlankPlace] = []
  private(set) var ownDates: [BlankPlace] = []
  /// Every line that still waits, from the first to the last.
  private(set) var waiting: [BlankPlace] = []
  /// Dates beside lines that aren't signed. They are written with the signature and not before.
  private(set) var datesOfWaiting: Set<BlankPlace> = []
  /// Lines and dates that are somebody else's. They aren't left to do.
  private(set) var others: Set<BlankPlace> = []
  /// `Tenant`. Nil if there is only one person to sign, or nobody knows who it is.
  private(set) var name: String?
  /// Something is signed as that person already.
  private(set) var hasBegun = false
  /// Everybody who signs, if there are several.
  private(set) var everybody: [String] = []
  /// Those who leave their lines empty, as they are called: *Landlord*, or *another Tenant*.
  private(set) var leavingEmpty: [String] = []
  /// The same person is meant at every line, or nobody is named at any.
  private(set) var isOnePerson = true

  private var lines: [Line] = []
  private var people: [Somebody] = []
  private var mine: [Somebody] = []
  private var rules = Rules()
  /// The one of them whose lines are to be signed now.
  private var current: Somebody?

  /// - Parameters:
  ///   - lines: In the order of reading.
  ///   - names: The names that are kept in *Yours*.
  ///   - isWhole: Every page was looked through. Until then somebody else can still turn up on a later one, so nothing is
  ///     signed all at once.
  init(_ lines: [Line], dates: [DateLine], names: [String], isWhole: Bool = true) {
    guard !lines.isEmpty else { return }
    self.lines = lines
    (people, rules) = Self.people(at: lines)
    waiting = lines.filter { !$0.isSigned && !$0.isOptional }.map(\.place)
    let owners = Self.owners(of: dates, among: lines)
    isOnePerson = lines.count == 1 || !people.contains(where: \.isNamed) || areAllOne
    if isOnePerson {
      own = waiting
    } else {
      mine = known(names.compactMap(SignerName.init))
      let seen = lines.indices.filter { !lines[$0].isOptional || lines[$0].isSigned }
      let roles = self.names(of: seen, countsTwo: false)
      // Where only tenants sign, it is good to know that there are two.
      everybody = roles.count > 1 ? roles : self.names(of: seen)
      findOwn()
      leavingEmpty = leavingEmpty(on: { _ in true })
    }
    if !isWhole { (own, name) = ([], nil) }
    let signed = Set(lines.filter(\.isSigned).map(\.place))
    // The date beside the first signature is still empty when the others are signed.
    let dated = own.isEmpty ? [] : Set(own).union(lines.indices.filter(isOfCurrent).map { lines[$0].place })
    for date in dates {
      guard let owner = owners[date.place] else { continue }
      if others.contains(owner) { others.insert(date.place) }
      if !signed.contains(owner) { datesOfWaiting.insert(date.place) }
      if dated.contains(owner) { ownDates.append(date.place) }
    }
  }

  /// Several people sign, and nobody knows yet which of them this one is.
  var asksWhose: Bool { !isOnePerson && mine.isEmpty && !waiting.isEmpty }

  /// The same for some of the pages.
  func leavingEmpty(on isMeant: (Page.ID) -> Bool) -> [String] {
    let empty = lines.indices.filter {
      others.contains(lines[$0].place) && !lines[$0].isOptional && isMeant(lines[$0].place.page)
    }
    guard !empty.isEmpty else { return [] }
    let own = lines.indices.filter { index in mine.contains { Self.sameness($0, people[index], rules) == .same } }
    return names(of: empty, besides: own + lines.indices.filter { lines[$0].isSigned })
  }

  /// Who has signed on some pages, as they are called.
  func signed(on pages: Set<Page.ID>) -> [String] {
    names(of: lines.indices.filter { lines[$0].isSigned && pages.contains(lines[$0].place.page) })
  }

  // MARK: Who is who

  /// Who is meant at a line, with everything the other lines tell about them.
  private struct Somebody {
    var role: SignerRole?
    var name: SignerName?
    var isNamed: Bool
    var spot: Spot
  }

  /// Where some lines are signed together. Nobody signs twice there.
  private struct Spot: Hashable {
    var page: Page.ID
    var group: Int
  }

  private struct Rules {
    /// The roles that are counted from one.
    var counted: Set<[String]> = []
    /// Two people have this role, so a line that only names the role can be either's.
    var shared: Set<SignerRole> = []
  }

  private static func people(at lines: [Line]) -> ([Somebody], Rules) {
    // A long document says the same few words at every line.
    var rolesByText: [String: SignerRole?] = [:]
    var people = lines.map { line in
      let role = line.signer?.role.flatMap { text in
        if let known = rolesByText[text] { return known }
        let role = SignerRole(text)
        rolesByText[text] = .some(role)
        return role
      }
      return Somebody(
        role: role, name: line.signer?.name.flatMap(SignerName.init),
        isNamed: line.signer != nil, spot: Spot(page: line.place.page, group: line.signer?.group ?? 0))
    }
    // `Nora Ellis` at one line and `Nora Ellis, Tenant` at another.
    var roles: [SignerName: Set<SignerRole>] = [:]
    for one in people { if let name = one.name, let role = one.role { roles[name, default: []].insert(role) } }
    for index in people.indices where people[index].role == nil {
      if let name = people[index].name, let known = roles[name], known.count == 1 { people[index].role = known.first }
    }
    var names: [SignerRole: Set<SignerName>] = [:]
    var spots: [SignerRole: [Spot: [SignerName?]]] = [:]
    for one in people {
      guard let role = one.role else { continue }
      if let name = one.name { names[role, default: []].insert(name) }
      spots[role, default: [:]][one.spot, default: []].append(one.name)
    }
    var rules = Rules(counted: SignerRole.counted(among: spots.keys))
    for (role, spots) in spots {
      let isTwice = spots.values.contains { $0.count > 1 && $0.contains(nil) }
      let all = names[role] ?? []
      let isTwo = all.first.map { first in !all.allSatisfy { $0.isSame(as: first) == .same } } ?? false
      if isTwice || isTwo { rules.shared.insert(role) }
    }
    // One name for a role is the name at every line of it.
    for index in people.indices where people[index].name == nil {
      if let role = people[index].role, !rules.shared.contains(role) { people[index].name = names[role]?.first }
    }
    return (people, rules)
  }

  private static func sameness(_ a: Somebody, _ b: Somebody, _ rules: Rules) -> Blank.Sameness {
    if let name = a.name, let other = b.name { return name.isSame(as: other) }
    guard let role = a.role, let other = b.role else { return .unclear }
    let sameness = role.isSame(as: other, counted: rules.counted)
    guard sameness == .same, rules.shared.contains(role) else { return sameness }
    return a.spot == b.spot ? .different : .unclear
  }

  private var areAllOne: Bool {
    guard let first = people.first, first.isNamed else { return false }
    return people.dropFirst().allSatisfy { Self.sameness(first, $0, rules) == .same }
  }

  /// Whether two people are the same to every rule, so that one of them speaks for both.
  private func isAlike(_ a: Somebody, _ b: Somebody) -> Bool {
    a.role == b.role && a.name == b.name && (a.spot == b.spot || a.role.map(rules.shared.contains) != true)
  }

  /// The people that this one is: those the signatures tell, or else the one whose name is kept.
  private func known(_ names: [SignerName]) -> [Somebody] {
    var signed: [Somebody] = []
    for index in lines.indices where lines[index].isSigned {
      let one = people[index]
      guard one.role != nil || one.name != nil else { continue }
      if !signed.contains(where: { isAlike($0, one) }) { signed.append(one) }
    }
    guard signed.isEmpty else { return signed }
    let kept = people.filter { one in
      one.name.map { name in names.contains { $0.isSame(as: name) == .same } } == true
    }
    // Two of the names that are kept sign here, and only the person knows which of them it is.
    guard let first = kept.first, kept.allSatisfy({ Self.sameness(first, $0, rules) == .same }) else { return [] }
    var each: [Somebody] = []
    for one in kept where !each.contains(where: { $0.role == one.role }) { each.append(one) }
    return each
  }

  // MARK: What is whose

  private mutating func findOwn() {
    guard !mine.isEmpty else { return }
    var ownLines: [Int] = []
    for index in lines.indices where !lines[index].isSigned {
      let all = mine.map { Self.sameness($0, people[index], rules) }
      if all.contains(.same) {
        if !lines[index].isOptional { ownLines.append(index) }
      } else if all.allSatisfy({ $0 == .different }) {
        others.insert(lines[index].place)
      }
    }
    waiting.removeAll(where: others.contains)
    // Somebody may have signed for two. Then it goes on with one of them after the other, each by their name.
    guard let first = ownLines.first else { return }
    current = people[first]
    own = ownLines.filter(isOfCurrent).map { lines[$0].place }
    name = called(first)
    hasBegun = lines.indices.contains { lines[$0].isSigned && isOfCurrent($0) }
  }

  private func isOfCurrent(_ index: Int) -> Bool {
    guard let current else { return isOnePerson }
    return people[index].role == current.role && Self.sameness(current, people[index], rules) == .same
  }

  // MARK: What they are called

  /// What stands at a line, or the name alone where two people have the same role.
  private func called(_ index: Int) -> String? {
    guard let signer = lines[index].signer else { return nil }
    if let role = people[index].role, rules.shared.contains(role), let name = signer.name { return name }
    return signer.role ?? signer.name
  }

  /// The people at some lines, each once.
  ///
  /// - Parameters:
  ///   - known: Lines of people who were named before. Somebody else with the same role is *another* one.
  ///   - countsTwo: Whether a second one with the same role is named as well.
  private func names(of indices: [Int], besides known: [Int] = [], countsTwo: Bool = true) -> [String] {
    var heard: [String: [Somebody]] = [:]
    for index in known {
      guard let key = called(index)?.lowercased() else { continue }
      if heard[key]?.contains(where: { isAlike($0, people[index]) }) != true {
        heard[key, default: []].append(people[index])
      }
    }
    var found: [String] = []
    var others: Set<String> = []
    for index in indices {
      guard let name = called(index) else { continue }
      let key = name.lowercased()
      let all = heard[key, default: []].map { Self.sameness($0, people[index], rules) }
      if all.isEmpty {
        heard[key] = [people[index]]
        found.append(name)
      } else if countsTwo, !all.contains(.same), all.contains(.different), others.insert(key).inserted {
        found.append(Words.current.margin.anotherSigner(name))
      }
    }
    return found
  }
}

// MARK: - Dates

extension Signers {
  /// The line that each date belongs to: the one it stands beside, or right under. Where that isn't clear it belongs to
  /// none, and is asked for like anything else.
  static func owners(of dates: [DateLine], among lines: [Line]) -> [BlankPlace: BlankPlace] {
    let onPages = Dictionary(grouping: lines, by: \.place.page)
    var owners: [BlankPlace: BlankPlace] = [:]
    for (page, dates) in Dictionary(grouping: dates, by: \.place.page) {
      guard let lines = onPages[page] else { continue }
      for date in dates { owners[date.place] = owner(of: date, dates, lines) }
    }
    return owners
  }

  private static func owner(of date: DateLine, _ dates: [DateLine], _ lines: [Line]) -> BlankPlace? {
    func isInRow(_ area: CGRect) -> Bool {
      abs(area.minY - date.area.minY) <= 6 || abs(area.midY - date.area.midY) <= 6
    }
    let row = lines.filter { isInRow($0.area) }.sorted { $0.area.minX < $1.area.minX }
    let datesInRow = dates.filter { isInRow($0.area) }.sorted { $0.area.minX < $1.area.minX }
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
    // A date over the first line stands over all the others as well.
    let isOver = dates.contains { other in
      isInColumn(other.area) && other.area.minY > line.area.minY
        && !column.contains { $0.area.minY > other.area.minY }
    }
    return isNearerToNext || isTaken || isOver ? nil : line.place
  }
}
