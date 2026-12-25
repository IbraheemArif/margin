import Foundation
import MarginCore
import MarginUI

/// What is private in a document, from everything that was seen on its pages: what belongs together, of which kind it is, and
/// whether there is reason enough to show it. It only knows the reasons, and never looks at a page.
struct Judgement: Sendable {
  /// One detail before all of its places are known.
  struct Verdict: Sendable {
    let kind: PrivateKind
    /// How it is written best.
    let text: String
    /// What stands before it, if it says nothing without that.
    var label: String?
    let reasons: [Reason]
    /// The number of an office begins off.
    let beginsOn: Bool
    /// Where it was seen, by the number of the sighting.
    let sightings: [Int]
    /// What has to be looked for on every page because of it.
    let sought: [Hidden.Word]
    /// What somebody is called who can only be told by the words around: *Rose* and *Mark*.
    var everydayNames: Set<String> = []
  }

  let verdicts: [Verdict]

  /// - Parameter isCommon: Whether a word, in small letters, is one that everybody uses.
  init(_ sightings: [Sighting], isCommon: (String) -> Bool) {
    var numbers: [Int] = []
    var people: [Int] = []
    var addresses: [Int] = []
    var others: [Int] = []
    for (index, sighting) in sightings.enumerated() {
      switch sighting.subject {
      case .number: numbers.append(index)
      case .person: people.append(index)
      case .address: addresses.append(index)
      case .words: others.append(index)
      }
    }
    verdicts =
      Self.numbers(numbers, in: sightings) + Self.people(people, in: sightings, isCommon)
      + Self.addresses(addresses, in: sightings) + Self.others(others, in: sightings)
  }

  /// Which kind it is: the one that most speaks for. If two are equal, the one that does more harm in other hands.
  ///
  /// - Parameter isShort: It has so few digits that it can be the number of many things. What is called a form or a section
  ///   in one place is one everywhere: *Form 1040*.
  static func kind(for reasons: [Reason], isShort: Bool = false) -> PrivateKind? {
    var reasons = reasons
    // A label that says whose it is counts more than one elsewhere that says nothing.
    if !isShort, reasons.contains(where: { $0.source == .label }) {
      reasons.removeAll { $0.source == .notPrivateLabel }
    }
    let all = PrivateKind.allCases.map { (kind: $0, weight: reasons.weight(for: $0)) }
    guard let best = all.map(\.weight).max(), best >= [Reason].enough else { return nil }
    // Of two that are equal the one that a label says, because a shape can be a coincidence.
    let equal = all.filter { $0.weight == best }.map(\.kind)
    return equal.first { kind in reasons.contains { $0.source == .label && $0.kind == kind } } ?? equal.first
  }

  /// Each source once, the strongest of it.
  private static func strongest(_ reasons: some Sequence<Reason>) -> [Reason] {
    var best: [[Int]: Reason] = [:]
    for reason in reasons {
      let key = [Int(reason.source.rawValue), PrivateKind.allCases.firstIndex { $0 == reason.kind } ?? -1]
      if best[key].map({ $0.weight.rawValue < reason.weight.rawValue }) ?? true { best[key] = reason }
    }
    return best.values.sorted { ($1.weight.rawValue, $0.source.rawValue) < ($0.weight.rawValue, $1.source.rawValue) }
  }

  // MARK: Numbers

  private static func numbers(_ all: [Int], in sightings: [Sighting]) -> [Verdict] {
    var groups = Groups(all)
    var byNumber: [String: Int] = [:]
    /// By their last digits, because *+44 7700 900318* and *07700 900318* are the same, and so are *AB 12345678* and *12345678*.
    var byEnd: [Substring: [(digits: Substring, index: Int)]] = [:]
    for index in all {
      guard case .number(let compact) = sightings[index].subject else { continue }
      if let same = byNumber[compact] {
        groups.join(same, index)
        continue
      }
      byNumber[compact] = index
      let digits = compact.filter(\.isNumber).drop { $0 == "0" }
      guard digits.count > 5 else { continue }
      for other in byEnd[digits.suffix(6)] ?? [] where other.digits.hasSuffix(digits) || digits.hasSuffix(other.digits)
      {
        groups.join(other.index, index)
      }
      byEnd[digits.suffix(6), default: []].append((digits, index))
    }
    return groups.all.compactMap { group in
      let reasons = strongest(group.flatMap { sightings[$0].reasons })
      let isShort = group.allSatisfy { index in
        if case .number(let compact) = sightings[index].subject { compact.count(where: \.isNumber) < 6 } else { false }
      }
      guard let kind = kind(for: reasons, isShort: isShort),
        let best = group.max(by: { better(sightings[$1], than: sightings[$0]) })
      else { return nil }
      let ways = Set(
        group.compactMap { index -> String? in
          guard case .number(let compact) = sightings[index].subject else { return nil }
          // *0073* is in every other number.
          let digits = compact.filter(\.isNumber)
          return compact.count > 4 ? (digits.count > 8 && kind == .phone ? String(digits.suffix(9)) : compact) : nil
        })
      // In an office everybody answers the phone.
      let isOfOffice =
        kind == .phone && group.contains { sightings[$0].isOfOffice }
        && !group.contains { index in
          sightings[index].reasons.contains { $0.source == .label && $0.kind == .phone } && !sightings[index].isOfOffice
        }
      return Verdict(
        kind: kind, text: sightings[best].text,
        label: [.tax, .number].contains(kind)
          ? sightings[best].label ?? group.compactMap { sightings[$0].label }.first : nil,
        reasons: reasons, beginsOn: kind.isUsuallyPrivate && !isOfOffice,
        sightings: group,
        sought: ways.isEmpty ? [] : [Hidden.Word(sightings[best].text, ways: ways.sorted())])
    }
  }

  /// Written longer, and before it. People read *1234 5678 90* more easily than *1234567890*.
  private static func better(_ one: Sighting, than other: Sighting) -> Bool {
    (one.text.count, -one.page) > (other.text.count, -other.page)
  }

  // MARK: People

  private static func people(_ all: [Int], in sightings: [Sighting], _ isCommon: (String) -> Bool) -> [Verdict] {
    func name(_ index: Int) -> PersonName {
      if case .person(let name) = sightings[index].subject { name } else { PersonName([]) }
    }
    struct Person {
      var name: PersonName
      var sightings: [Int]
    }
    var people: [Person] = []
    /// Who has a word in their name.
    var byWord: [String: [Int]] = [:]
    // Whoever is written with all of their names comes first, and the others are looked for among them.
    let order = all.map { (index: $0, name: name($0)) }.sorted {
      ($1.name.length, $0.index) < ($0.name.length, $1.index)
    }
    for (index, name) in order {
      let words = name.saying.filter { !$0.isInitial }.map(\.letters)
      let near = Set(words.flatMap { byWord[$0] ?? [] }).sorted()
      let fitting = near.filter { name.fits(into: people[$0].name) }
      if fitting.isEmpty {
        for word in Set(words) { byWord[word, default: []].append(people.count) }
        people.append(Person(name: name, sightings: [index]))
      } else {
        // The family name alone goes with each of the family.
        for person in name.isWhole ? Array(fitting.prefix(1)) : fitting { people[person].sightings.append(index) }
      }
    }
    func pooled(_ person: Person) -> [Reason] {
      person.sightings.map { sightings[$0].reasons }.filter { $0.weight(for: .name) > 0 }.flatMap {
        $0.filter { $0.kind != nil }
      }
    }
    return people.compactMap { person in
      // What speaks against somebody in one place says nothing about the others: *Miller & Daughter* and *Anna Miller*.
      let reasons = strongest(pooled(person))
      let sure = person.sightings.filter { sightings[$0].reasons.weight(for: .name) > 0 }
      guard reasons.weight(for: .name) >= [Reason].enough,
        let best = person.sightings.max(by: { better(sightings[$1], than: sightings[$0]) })
      else { return nil }
      return Verdict(
        kind: .name, text: sightings[best].text, reasons: reasons, beginsOn: true, sightings: sure,
        sought: sought(person.name, isCommon), everydayNames: everyday(person.name, isCommon))
    }
  }

  private static func isRare(_ part: PersonName.Part, _ isCommon: (String) -> Bool) -> Bool {
    part.letters.count > 2 && !isCommon(part.letters)
  }

  /// All parts of a name together, and an initial with a family that is a word as well: *M. Wood*.
  private static func sought(_ name: PersonName, _ isCommon: (String) -> Bool) -> [Hidden.Word] {
    let parts = name.parts.map { part in
      Hidden.Word.Part(part.written, part.isBetween ? .between : isRare(part, isCommon) ? .alone : .paired)
    }
    let whole = Hidden.Word(name: name.parts.map(\.written).joined(separator: " "), parts)
    guard let family = name.family else { return [whole] }
    // A machine writes *DELAPENA* and *ALFARSI*.
    let joined = name.parts[family...].map(\.letters).joined()
    let one =
      name.parts[family...].contains(where: \.isBetween) && joined.count > 5
      ? [Hidden.Word(name: joined, [.init(joined, .alone)])] : []
    let given = name.parts[..<family].filter { !$0.isBetween }
    let last = name.parts[family...].filter { !$0.isBetween && $0.letters.count > 1 }
    guard let first = given.first, let end = last.last, !last.contains(where: { isRare($0, isCommon) }),
      let initial = first.letters.first
    else {
      return [whole] + one
    }
    let letter = String(initial).uppercased()
    return [whole] + one + [
      Hidden.Word(name: letter + " " + end.written, [.init(letter, .paired), .init(end.written, .paired)])
    ]
  }

  private static func everyday(_ name: PersonName, _ isCommon: (String) -> Bool) -> Set<String> {
    Set(name.parts.filter { !$0.isBetween && $0.letters.count > 2 && !isRare($0, isCommon) }.map(\.letters))
  }

  // MARK: Addresses, and what is written the same way everywhere

  private static func addresses(_ all: [Int], in sightings: [Sighting]) -> [Verdict] {
    var groups = Groups(all)
    var byKey: [String: Int] = [:]
    for index in all {
      guard case .address(let keys, _) = sightings[index].subject else { continue }
      for key in keys {
        if let same = byKey[key] { groups.join(same, index) } else { byKey[key] = index }
      }
    }
    return groups.all.compactMap { group in
      let reasons = strongest(group.flatMap { sightings[$0].reasons })
      guard reasons.weight(for: .address) >= [Reason].enough,
        let best = group.max(by: { better(sightings[$1], than: sightings[$0]) })
      else { return nil }
      let parts = Set(
        group.flatMap { index -> [String] in
          if case .address(_, let parts) = sightings[index].subject { parts } else { [] }
        })
      let text = sightings[best].text
      return Verdict(
        kind: .address, text: text, reasons: reasons, beginsOn: !group.allSatisfy { sightings[$0].isOfOffice },
        sightings: group,
        sought: [Hidden.Word(text, ways: [text] + parts.sorted())])
    }
  }

  private static func others(_ all: [Int], in sightings: [Sighting]) -> [Verdict] {
    let groups = Dictionary(grouping: all) { index -> String in
      if case .words(let kind, let text) = sightings[index].subject {
        kind.rawValue + " " + Token.small(text)
      } else {
        ""
      }
    }
    return groups.values.sorted { $0[0] < $1[0] }.compactMap { group in
      guard case .words(let kind, _) = sightings[group[0]].subject,
        let best = group.max(by: { better(sightings[$1], than: sightings[$0]) })
      else { return nil }
      let text = sightings[best].text
      // *9 June 1994* is *09/06/1994* as well.
      let dates =
        kind == .birth
        ? SaidDate.places(in: text.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)).map(\.word) : []
      // The year alone stands everywhere, and says who somebody is only beside *born*.
      let isSought = kind == .email || kind == .birth && !(text.count == 4 && text.allSatisfy(\.isNumber))
      return Verdict(
        kind: kind, text: text, reasons: strongest(group.flatMap { sightings[$0].reasons }),
        beginsOn: kind.isUsuallyPrivate && !group.contains { sightings[$0].isOfOffice },
        sightings: group, sought: isSought ? (dates.isEmpty ? [Hidden.Word(text)] : dates) : [])
    }
  }
}

/// Some things of which more and more turn out to be the same.
private struct Groups {
  private var parent: [Int: Int]
  private let order: [Int]

  init(_ all: [Int]) {
    order = all
    parent = Dictionary(uniqueKeysWithValues: all.map { ($0, $0) })
  }

  private mutating func top(_ index: Int) -> Int {
    var index = index
    while let next = parent[index], next != index {
      parent[index] = parent[next] ?? next
      index = next
    }
    return index
  }

  mutating func join(_ one: Int, _ other: Int) {
    let (first, second) = (top(one), top(other))
    parent[max(first, second)] = min(first, second)
  }

  /// In the order of their first members.
  var all: [[Int]] {
    var copy = self
    var groups: [Int: [Int]] = [:]
    for index in order { groups[copy.top(index), default: []].append(index) }
    return groups.sorted { $0.key < $1.key }.map(\.value)
  }
}
