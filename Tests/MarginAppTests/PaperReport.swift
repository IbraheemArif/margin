import Foundation
import MarginUI

/// The numbers of a paper that must not get worse.
struct PaperSums: Codable, Equatable {
  /// What had to be found and can still be read, or a part of it.
  var missed: Int
  /// The same for first names that stand alone.
  var missedFirstNames: Int
  var foundForNothing: Int

  init(_ judged: PaperJudgement) {
    missed = judged.missed.count
    missedFirstNames = judged.missedFirstNames.count
    foundForNothing = judged.forNothing.count
  }

  private init(missed: Int, missedFirstNames: Int, foundForNothing: Int) {
    (self.missed, self.missedFirstNames, self.foundForNothing) = (missed, missedFirstNames, foundForNothing)
  }

  static func + (one: PaperSums, other: PaperSums) -> PaperSums {
    PaperSums(
      missed: one.missed + other.missed, missedFirstNames: one.missedFirstNames + other.missedFirstNames,
      foundForNothing: one.foundForNothing + other.foundForNothing)
  }

  /// What is worse than it was, in words.
  func worse(than before: PaperSums) -> [String] {
    [
      ("missed", missed, before.missed), ("missed first names", missedFirstNames, before.missedFirstNames),
      ("found for nothing", foundForNothing, before.foundForNothing),
    ].filter { $0.1 > $0.2 }.map { "\($0.0): \($0.1) instead of \($0.2)" }
  }
}

/// The sums of every paper for each version of macOS that they were measured on.
///
/// The Mac recognises other names from one version to the next, so no version can be held to the sums of another one.
struct KnownSums: Codable, Equatable {
  static let file = TestPaper.folder.appending(path: "measured/sums.json")
  static let thisMac: String = {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    return "macOS \(version.majorVersion).\(version.minorVersion)"
  }()

  private(set) var byMac: [String: [String: PaperSums]]

  init(byMac: [String: [String: PaperSums]] = [:]) { self.byMac = byMac }

  init(reading file: URL) throws {
    byMac = try JSONDecoder().decode([String: [String: PaperSums]].self, from: Data(contentsOf: file))
  }

  /// Those of other papers and other versions stay as they are.
  mutating func take(_ judged: [PaperJudgement], on mac: String = thisMac) {
    for one in judged { byMac[mac, default: [:]][one.paper] = PaperSums(one) }
  }

  func data() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(byMac) + Data("\n".utf8)
  }

  /// What got worse, in words. On a version that isn't known only the sum of all papers says something, and it may be a
  /// tenth worse than on the others.
  func worse(_ judged: [PaperJudgement], on mac: String = thisMac) -> [String] {
    let papers = judged.map(\.paper)
    if let known = byMac[mac], papers.allSatisfy({ known[$0] != nil }) {
      return judged.flatMap { one in
        known[one.paper].map { before in PaperSums(one).worse(than: before).map { "\(one.paper), \($0)" } } ?? []
      }
    }
    func sum(_ all: [PaperSums]) -> PaperSums? {
      all.dropFirst().reduce(all.first) { sum, next in sum.map { $0 + next } }
    }
    let others = byMac.values.compactMap { known -> PaperSums? in
      let here = papers.compactMap { known[$0] }
      return here.count == papers.count ? sum(here) : nil
    }
    guard let now = sum(judged.map(PaperSums.init)), !others.isEmpty else { return ["there are no sums for \(papers)"] }
    let all = others.map { now.worse(than: $0.withRoom) }
    return all.contains(where: \.isEmpty) ? [] : all[0].map { "all together, \($0)" }
  }
}

extension PaperSums {
  fileprivate var withRoom: PaperSums {
    func room(_ count: Int) -> Int { count + (count + 9) / 10 }
    return PaperSums(
      missed: room(missed), missedFirstNames: room(missedFirstNames), foundForNothing: room(foundForNothing))
  }
}

/// The results as tables, and every single mistake in words.
enum PaperReport {
  static func tables(_ judged: [PaperJudgement]) -> String {
    var rows = [
      [
        "Paper", "Details", "Places", "Missed", "Partly", "Wrong kind", "For nothing", "First names missed", "Lines",
        "ms",
      ]
    ]
    func row(_ name: String, _ some: [PaperJudgement]) -> [String] {
      func sum(_ count: (PaperJudgement) -> Int) -> String { String(some.reduce(0) { $0 + count($1) }) }
      let time = some.reduce(Duration.zero) { $0 + $1.time }
      return [
        name, sum(\.details), sum(\.places.count), sum(\.missed.count), sum { $0.missed.count(where: \.isPartly) },
        sum(\.wrongKind.count), sum(\.forNothing.count),
        "\(sum(\.missedFirstNames.count)) of \(sum(\.firstNames))", sum(\.lines), "\(Int(time / .milliseconds(1)))",
      ]
    }
    rows += judged.map { row($0.paper, [$0]) }
    rows.append(row("All", judged))
    return table(rows) + "\n" + table(kinds(judged))
  }

  /// By the kinds of the answers. What was found for nothing has the kind that the app gave it.
  private static func kinds(_ judged: [PaperJudgement]) -> [[String]] {
    let places = judged.flatMap(\.places)
    let (missed, wrong) = (judged.flatMap(\.missed), judged.flatMap(\.wrongKind))
    var forNothing = Dictionary(grouping: judged.flatMap(\.forNothing), by: \.kind).mapValues(\.count)
    var rows = [["Kind", "Places", "Missed", "Partly", "Wrong kind", "For nothing"]]
    for name in ["tax", "account", "birth", "name", "address", "phone", "email"] {
      let here = missed.filter { $0.place.kind == name }
      rows.append([
        name, String(places.count { $0.kind == name }), String(here.count), String(here.count(where: \.isPartly)),
        String(wrong.count { $0.place.kind == name }),
        String(PaperJudgement.kind(of: name).flatMap { forNothing.removeValue(forKey: $0) } ?? 0),
      ])
    }
    // Kinds that no answer asks for.
    for (kind, count) in forNothing.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
      rows.append([kind.rawValue, "", "", "", "", String(count)])
    }
    return rows
  }

  private static func table(_ rows: [[String]]) -> String {
    let widths = (rows.first ?? []).indices.map { column in rows.map { $0[column].count }.max() ?? 0 }
    var lines = rows.map { row in
      let cells = zip(row, widths).enumerated().map { column, cell in
        let room = String(repeating: " ", count: cell.1 - cell.0.count)
        return column == 0 ? cell.0 + room : room + cell.0
      }
      return "| \(cells.joined(separator: " | ")) |"
    }
    let rule = widths.enumerated().map { column, width in
      column == 0 ? String(repeating: "-", count: width) : String(repeating: "-", count: width - 1) + ":"
    }
    lines.insert("| \(rule.joined(separator: " | ")) |", at: 1)
    return lines.joined(separator: "\n") + "\n"
  }

  /// Every mistake on one paper.
  static func mistakes(_ judged: PaperJudgement) -> String {
    func misses(_ some: [PaperJudgement.Miss]) -> [String] {
      some.map { miss in
        let place = miss.place
        let off = miss.offKinds.map(\.rawValue).sorted().joined(separator: ", ")
        return "- page \(place.page), \(place.kind): \(place.text)"
          + (miss.isPartly ? ". Partly: “\(miss.readable)” can be read" : "")
          + (off.isEmpty ? "" : ". Found as \(off), which begins off")
      }
    }
    let parts: [(String, [String])] = [
      ("Missed", misses(judged.missed)), ("First names missed", misses(judged.missedFirstNames)),
      (
        "Found as another kind",
        judged.wrongKind.map { wrong in
          let kinds = wrong.kinds.map(\.rawValue).sorted().joined(separator: ", ")
          return "- page \(wrong.place.page), \(wrong.place.kind): \(wrong.place.text). Found as \(kinds)"
        }
      ),
      (
        "Found for nothing",
        judged.forNothing.map { found in
          "- page \(found.page), as \(found.kind.rawValue): \(found.text). \(found.why.joined(separator: "; "))"
        }
      ),
    ]
    return "# \(judged.paper)\n\n\(judged.lines) lines in the list for \(judged.details) details.\n"
      + parts.map { title, lines in "\n## \(title), \(lines.count)\n\n\(lines.joined(separator: "\n"))\n" }.joined()
  }
}
