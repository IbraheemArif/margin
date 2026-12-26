import Foundation

/// One gesture in one line.
@MainActor
struct SeenSummary {
  private static let columns = [
    ("paper and fingers", 34), ("soft while down %", 7), ("under 0.7 %", 7), ("longest soft ms", 9),
    ("sharp after ms", 7), ("least sharp", 7), ("fewest pixels %", 8), ("note jump pt", 8), ("at ms", 7),
    ("margin aside pt", 8), ("changes at the end", 9), ("on the way", 7), ("longest stop ms", 9), ("while down", 7),
    ("laid out while down", 9), ("late pictures %", 10), ("stood still ms", 7), ("largest step %", 9),
    ("fingers' %", 9), ("behind %", 8), ("moves on ms", 7),
  ]

  static var head: String {
    let names = columns.map { $0.0.split(separator: " ").map(String.init) }
    let lines = names.map(\.count).max() ?? 0
    return (0..<lines).map { line in
      zip(names, columns).enumerated().map { number, column in
        let word = column.0.count > line ? column.0[line] : ""
        return number == 0 ? pad(line == 0 ? column.1.0 : "", column.1.1, left: true) : pad(word, column.1.1)
      }.joined()
    }.joined(separator: "\n")
  }

  let row: String

  /// - Parameters:
  ///   - seen: While somebody looked, for how sharp the print was.
  ///   - alone: While nobody did, for everything else.
  init(_ paper: String, _ fingers: SeenFingers, seen: [SeenMoment], alone: [SeenMoment]) {
    let cells = ["\(paper), \(fingers.name)"] + Self.sharpness(seen, fingers) + Self.movement(alone, fingers)
    row = zip(cells, Self.columns).enumerated().map { Self.pad($1.0, $1.1.1, left: $0 == 0) }.joined()
  }

  private static func sharpness(_ moments: [SeenMoment], _ fingers: SeenFingers) -> [String] {
    let judged = moments.filter { $0.isDown && $0.sharp != nil }
    let isSoft = { (moment: SeenMoment) in (moment.sharp ?? 1) < SeenMeasures.soft }
    // From when it was over until the print was sharp and stayed it.
    let over = moments.filter { $0.time >= fingers.lifted }
    let sharpAt = over.lastIndex(where: isSoft).map { over.index(after: $0) } ?? over.startIndex
    let sharpAfter = sharpAt < over.count ? over[sharpAt].time - fingers.lifted : .infinity
    let pixels = moments.filter { $0.sharp != nil }.map(\.pixels).min() ?? 0
    return [
      part(judged.count(where: isSoft), of: judged.count),
      part(judged.count { ($0.sharp ?? 1) < 0.7 }, of: judged.count),
      text(longest(moments, isSoft)), text(sharpAfter), text(moments.compactMap(\.sharp).min() ?? 0, 2),
      text(Double(pixels) * 100),
    ]
  }

  private static func movement(_ moments: [SeenMoment], _ fingers: SeenFingers) -> [String] {
    let down = moments.filter(\.isDown)
    let jump = moments.max { $0.noteWay < $1.noteWay }
    // What comes when the fingers rest or lift, for as long as somebody waits for it.
    let end = moments.filter { $0.time > fingers.rested && $0.time <= fingers.lifted + 300 }
    let way = moments.filter { $0.time <= fingers.rested }
    var (still, step, fingersStep, behind, movesOn): ([SeenMoment], CGFloat, CGFloat, CGFloat, Double) = (
      [], 0, 0, 0, 0
    )
    for (before, moment) in zip(moments, moments.dropFirst()) {
      let changed = abs(moment.seen / before.seen - 1)
      // While the fingers move, a paper that is as large as in the picture before has stopped.
      if fingers.move(at: moment.time), changed < 0.0005 { still.append(moment) }
      if changed > 0.0005 { movesOn = max(moment.time - fingers.lifted, 0) }
      step = max(step, changed)
      fingersStep = max(fingersStep, abs(moment.fingers / before.fingers - 1))
      if moment.isDown { behind = max(behind, abs(moment.seen / moment.fingers - 1)) }
    }
    let stops = Set(still.map(\.time))
    let aside = moments.map(\.marginWay).max() ?? 0
    return [
      text(Double(jump?.noteWay ?? 0), 1), text(jump?.time ?? 0), text(Double(aside), 1),
      "\(end.map(\.changes).max() ?? 0)", "\(way.map(\.changes).max() ?? 0)",
      text(moments.map(\.stop).max() ?? 0, 1), text(down.map(\.stop).max() ?? 0, 1),
      "\(down.map(\.laidOut).reduce(0, +))", part(down.count(where: \.isSame), of: down.count),
      text(longest(moments) { stops.contains($0.time) }), text(Double(step) * 100, 1),
      text(Double(fingersStep) * 100, 1), text(Double(behind) * 100, 1), text(movesOn),
    ]
  }

  /// The longest that something went on, in milliseconds.
  private static func longest(_ moments: [SeenMoment], _ goesOn: (SeenMoment) -> Bool) -> Double {
    let gap = moments.count > 1 ? moments[1].time - moments[0].time : 1
    var (most, now) = (0, 0)
    for moment in moments {
      now = goesOn(moment) ? now + 1 : 0
      most = max(most, now)
    }
    return Double(most) * gap
  }

  private static func part(_ count: Int, of all: Int) -> String {
    all == 0 ? "-" : "\(Int((Double(count) / Double(all) * 100).rounded()))"
  }

  private static func text(_ value: Double, _ digits: Int = 0) -> String {
    value.isFinite ? String(format: "%.\(digits)f", value) : "never"
  }

  private static func pad(_ text: String, _ width: Int, left: Bool = false) -> String {
    let room = String(repeating: " ", count: max(width - text.count, 1))
    return left ? text + room : room + text
  }
}
