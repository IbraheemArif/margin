import Foundation

/// The numbers of many gestures as tables, for people and for files.
@MainActor
enum SeenSummary {
  private static let first = 34

  /// One line for each gesture, and whether each of the gates is met.
  static func gates(_ all: [SeenFigures]) -> String {
    guard let one = all.first else { return "" }
    let limits = one.gates.map { $0.gate?.said ?? "" }
    let names = zip(one.gates, limits).map { "\($0.name) \($1)" }
    let rows = all.map { figures in
      (
        "\(figures.paper), \(figures.hand)",
        figures.gates.map { $0.said + ($0.isMet.map { $0 ? " yes" : " NO" } ?? "    ") }
      )
    }
    return table(names, rows)
  }

  /// The rest, in a table for each thing that it is about.
  static func details(_ all: [SeenFigures]) -> String {
    guard let one = all.max(by: { $0.all.count < $1.all.count }) else { return "" }
    return one.details.indices.map { number in
      let rows = all.map { ("\($0.paper), \($0.hand)", $0.details[number].figures.map(\.said)) }
      return "\(one.details[number].about)\n" + table(one.details[number].figures.map(\.name), rows)
    }.joined(separator: "\n\n")
  }

  /// Which gates are met everywhere, and where the others aren't.
  static func verdict(_ all: [SeenFigures]) -> String {
    guard let one = all.first else { return "" }
    return one.gates.indices.map { number in
      let judged = all.filter { $0.gates[number].isMet != nil }
      let not = judged.filter { $0.gates[number].isMet == false }
      let name = "\(one.gates[number].name) \(judged.first?.gates[number].gate?.said ?? "")"
      let said = "met by \(judged.count - not.count) of \(judged.count)"
      return "  \(not.isEmpty ? "met    " : "NOT MET") \(pad(name, 46, left: true)) \(said)"
    }.joined(separator: "\n")
  }

  // MARK: Files

  /// One line for each number, with what it belongs to, so that two versions can be laid beside each other.
  static func file(_ all: [SeenFigures], _ window: String) -> String {
    var lines = ["window\tpaper\tfingers\tfigure\tvalue\tgate\tmet\tfine"]
    for figures in all {
      for one in figures.all {
        guard let value = one.value else { continue }
        lines.append(
          [
            window, figures.paper, figures.hand, one.name, String(format: "%.3f", value), one.gate?.said ?? "",
            one.isMet.map { $0 ? "yes" : "no" } ?? "", "\(one.fine)",
          ].joined(separator: "\t"))
      }
    }
    return lines.joined(separator: "\n") + "\n"
  }

  private struct Line {
    var value: Double
    var fine: Double
    var gate: String
    var met: String
  }

  private static func read(_ file: URL) throws -> (order: [String], lines: [String: Line]) {
    var (order, lines): ([String], [String: Line]) = ([], [:])
    for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n").dropFirst() {
      let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
      guard parts.count == 8, let value = Double(parts[4]), let fine = Double(parts[7]) else { continue }
      let name = parts[..<4].joined(separator: "\t")
      if lines[name] == nil { order.append(name) }
      lines[name] = Line(value: value, fine: fine, gate: parts[5], met: parts[6])
    }
    return (order, lines)
  }

  /// Two files beside each other. A number is another one if it differs by more than a tenth, and by enough for somebody
  /// to notice.
  static func compare(_ before: URL, _ after: URL, onlyOthers: Bool) throws -> String {
    let (a, b) = (try read(before), try read(after))
    var rows: [(String, [String])] = []
    var (same, other) = (0, 0)
    var often: [String: Int] = [:]
    for name in a.order {
      guard let first = a.lines[name], let second = b.lines[name] else { continue }
      let step = abs(first.value - second.value)
      let isBoth = first.value.isFinite && second.value.isFinite
      let isOther =
        isBoth
        ? step > max(abs(first.value), abs(second.value)) / 10 && step > first.fine : first.value != second.value
      if isOther { other += 1 } else { same += 1 }
      let parts = name.split(separator: "\t").map(String.init)
      if isOther { often[parts[3], default: 0] += 1 }
      guard isOther || !onlyOthers else { continue }
      let met = first.met.isEmpty ? "" : first.met == second.met ? first.met : "\(first.met) -> \(second.met)"
      rows.append(
        (
          "\(parts[0]) \(parts[1]), \(parts[2]): \(parts[3])",
          [short(first.value), short(second.value), first.gate, met, isOther ? "*" : ""]
        ))
    }
    let most = often.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { "\($0.key) (\($0.value))" }
    return table(["before", "after", "gate", "met", "differs"], rows, first: 92)
      + "\n\n\(same) numbers are the same within a tenth, or by less than anybody notices, and \(other) aren't."
      + (most.isEmpty ? "" : "\nThose that differ: " + most.joined(separator: ", "))
  }

  private static func short(_ value: Double) -> String { value.isFinite ? String(format: "%.2f", value) : "never" }

  // MARK: Tables

  private static func table(_ names: [String], _ rows: [(String, [String])], first: Int = first) -> String {
    let words = names.map { $0.split(separator: " ").map(String.init) }
    let widths = names.indices.map { index in
      max(
        words[index].map(\.count).max() ?? 0,
        rows.map { $0.1.indices.contains(index) ? $0.1[index].count : 0 }.max() ?? 0) + 2
    }
    let lines = words.map(\.count).max() ?? 0
    let head = (0..<lines).map { line in
      pad("", first, left: true)
        + zip(words, widths).map { pad($0.count > line ? $0[line] : "", $1) }.joined()
    }
    let body = rows.map { name, values in
      pad(name, first, left: true) + zip(values, widths).map { pad($0, $1) }.joined()
    }
    return (head + body).joined(separator: "\n")
  }

  private static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
    let room = String(repeating: " ", count: max(width - text.count, 1))
    return left ? text + room : room + text
  }
}
