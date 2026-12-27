import Foundation

/// One number that says how a gesture looked, and what it may be at most or has to be at least.
struct SeenFigure {
  enum Gate: Equatable {
    case most(Double), least(Double)

    func isMet(by value: Double) -> Bool {
      switch self {
      // Not on the last digit of a sum.
      case .most(let limit): value <= limit + 0.005
      case .least(let limit): value >= limit - 0.005
      }
    }

    var said: String {
      switch self {
      case .most(let limit): "<=\(Self.short(limit))"
      case .least(let limit): ">=\(Self.short(limit))"
      }
    }

    private static func short(_ value: Double) -> String { value == value.rounded() ? "\(Int(value))" : "\(value)" }
  }

  let name: String
  /// Nil if it means nothing for this gesture.
  var value: Double?
  var gate: Gate?
  var digits = 0
  /// Two values that differ by less than this are the same to anybody.
  var fine = 1.0

  var isMet: Bool? {
    guard let value, let gate else { return nil }
    return gate.isMet(by: value)
  }

  var said: String { value.map { $0.isFinite ? String(format: "%.\(digits)f", $0) : "never" } ?? "-" }
}

/// What a gesture on a paper came to, in numbers.
@MainActor
struct SeenFigures {
  let paper: String
  let hand: String
  /// What the owner's rules ask for.
  private(set) var gates: [SeenFigure] = []
  /// Everything else that is good to know, by what it is about.
  private(set) var details: [(about: String, figures: [SeenFigure])] = []
  var all: [SeenFigure] { gates + details.flatMap(\.figures) }

  /// - Parameters:
  ///   - alone: While nobody drew the window, for everything but the end.
  ///   - seen: While somebody did, for what the end changed.
  init(_ paper: String, _ fingers: SeenFingers, alone: SeenPlay, seen: SeenPlay?) {
    (self.paper, hand) = (paper, fingers.name)
    let (moments, end) = (alone.moments, seen?.end)
    let down = moments.filter(\.isDown)
    let isPinch = !fingers.isPress
    let isLast = isPinch && !fingers.goesOn
    func gate(_ gate: SeenFigure.Gate, if isMeant: Bool = true) -> SeenFigure.Gate? { isMeant ? gate : nil }

    // Print.
    let has = down.map { Double($0.pixels) * 100 }.sorted()
    let enough = Double(fingers.leastPixels) * 100
    gates.append(
      SeenFigure(
        name: "pictures with enough pixels %", value: Self.part(has.count { $0 >= enough - 0.05 }, of: has.count),
        gate: .least(95)))
    // The main thread, for each picture while the fingers move.
    let way = down.filter { !$0.isSame && fingers.move(at: $0.time) }.map(\.main).sorted()
    gates += [
      SeenFigure(name: "main thread, middle ms", value: Self.at(0.5, of: way), gate: .most(4), digits: 1, fine: 0.3),
      SeenFigure(name: "main thread, 95% ms", value: Self.at(0.95, of: way), gate: .most(7), digits: 1, fine: 0.5),
    ]
    // Notes.
    let levels = down.compactMap(\.level)
    gates.append(
      SeenFigure(
        name: "notes off, worst pt", value: levels.map { Double($0.worst) }.max(), gate: .most(0.5), digits: 2,
        fine: 0.1))
    gates.append(
      SeenFigure(
        name: "laid out, fingers down", value: isPinch ? Double(down.map(\.laidOut).reduce(0, +)) : nil, gate: .most(0),
        fine: 0))
    // After the lift.
    let after = alone.atTheEnd
    let work = SeenWork.all(after, from: alone.liftedAt - 0.1, pace: alone.pace)
    gates += [
      SeenFigure(
        name: "after the lift, all work ms", value: fingers.goesOn ? nil : work,
        gate: gate(.most(60), if: isLast), digits: 1, fine: 2),
      SeenFigure(
        name: "after the lift, longest piece ms", value: fingers.goesOn ? nil : after.map(\.took).max() ?? 0,
        gate: gate(.most(16), if: isLast), digits: 1, fine: 1),
      SeenFigure(
        name: "after the lift, moved pt", value: isLast ? end.map { Double($0.way) } : nil, gate: .most(0.5), digits: 1,
        fine: 0.5),
      SeenFigure(
        name: "after the lift, paler or stronger %", value: isLast ? end.map { Double($0.strength) * 100 } : nil,
        gate: .most(2), fine: 2),
    ]

    let steps = zip(moments, moments.dropFirst())
    let isJudged = { (moment: SeenMoment) in isPinch ? moment.isDown : moment.time <= fingers.lifted + 400 }
    let changes = steps.filter { isJudged($1) }.map { abs(Double($1.pixels - $0.pixels)) * 100 }
    details.append(
      (
        "print",
        [
          SeenFigure(name: "worst 5% have pixels %", value: Self.at(0.05, of: has), fine: 2),
          SeenFigure(name: "pictures under 85% of pixels %", value: Self.part(has.count { $0 < 84.95 }, of: has.count)),
          SeenFigure(name: "pictures under 67% of pixels %", value: Self.part(has.count { $0 < 66.95 }, of: has.count)),
          SeenFigure(name: "largest change of pixels at once %", value: changes.max(), fine: 2),
          SeenFigure(name: "all pixels after ms", value: Self.settled(moments, fingers) { $0.pixels > 0.98 }, fine: 9),
          SeenFigure(
            name: "answers, fewest pixels %",
            value: moments.filter(isJudged).compactMap(\.answers).min().map { Double($0) * 100 }, fine: 2),
          SeenFigure(
            name: "other pages, fewest pixels %",
            value: moments.filter(isJudged).compactMap(\.edges).min().map { Double($0) * 100 }, fine: 2),
          SeenFigure(
            name: "other pages under 67%, pictures %",
            value: Self.part(
              down.count { ($0.edges ?? 1) < 0.67 }, of: down.count { $0.edges != nil })),
        ]
      ))
    let even = Evenness(moments, fingers)
    details.append(
      (
        "following the fingers",
        [
          SeenFigure(name: "unevenness %", value: even?.unevenness, fine: 1),
          SeenFigure(name: "delay ms", value: even?.delay, digits: 1, fine: 1),
          SeenFigure(name: "largest step %", value: even.map(\.largest), digits: 1, fine: 0.2),
          SeenFigure(name: "the fingers' largest step %", value: even.map(\.meant), digits: 1, fine: 0.2),
          SeenFigure(
            name: "the place slid aside pt", value: down.map { abs(Double($0.slid.x)) }.max(), digits: 1, fine: 1),
          SeenFigure(
            name: "the place slid up or down pt", value: down.map { abs(Double($0.slid.y)) }.max(), digits: 1, fine: 0.5
          ),
          SeenFigure(
            name: "nothing new while they move %",
            value: Self.part(
              down.count { $0.isSame && fingers.move(at: $0.time) }, of: down.count { fingers.move(at: $0.time) })),
          SeenFigure(
            name: "goes on after the lift ms", value: fingers.goesOn ? nil : Self.goesOn(moments, fingers), fine: 9),
        ]
      ))
    let held = levels.map { Double($0.middle) }.sorted()
    details.append(
      (
        "notes and work",
        [
          SeenFigure(name: "notes off, middle pt", value: Self.at(0.5, of: held), digits: 2, fine: 0.1),
          SeenFigure(name: "notes missing, most", value: levels.map { Double($0.missing) }.max(), fine: 0),
          SeenFigure(name: "palest note %", value: levels.map { Double($0.palest) * 100 }.min(), fine: 2),
          SeenFigure(
            name: "a note at once, furthest pt", value: moments.map { Double($0.noteWay) }.max(), digits: 1, fine: 0.5),
          SeenFigure(
            name: "margin aside at once pt", value: moments.map { Double($0.marginWay) }.max(), digits: 1, fine: 0.5),
          SeenFigure(name: "longest piece, fingers down ms", value: down.map(\.stop).max(), digits: 1, fine: 1),
          SeenFigure(
            name: "laid out between and after", value: Double(moments.map(\.laidOutAfter).reduce(0, +)), fine: 0),
        ]
      ))
    func share(_ place: String, _ value: (SeenEnd.Difference) -> Double) -> Double? {
      isLast ? end.map { $0.atOnce.first { $0.place == place }.map(value) ?? 0 } : nil
    }
    details.append(
      (
        "after the lift",
        [
          SeenFigure(
            name: "all work with every repeat ms",
            value: fingers.goesOn ? nil : after.map(\.took).reduce(0, +), digits: 1, fine: 2),
          SeenFigure(name: "after the lift, things changed", value: isLast ? end.map { Double($0.things) } : nil),
          SeenFigure(
            name: "margin, squares others at once %", value: share("margin") { $0.squares }, digits: 1, fine: 0.2),
          SeenFigure(
            name: "paper, squares others at once %", value: share("paper") { $0.squares }, digits: 1, fine: 0.2),
          SeenFigure(name: "desk, squares others at once %", value: share("desk") { $0.squares }, digits: 1, fine: 0.2),
          SeenFigure(name: "pictures nobody could look at", value: Double(moments.count(where: \.isBlind)), fine: 1),
        ]
      ))
    let sharp = (seen?.moments ?? []).filter(\.isDown).compactMap(\.sharp)
    if !sharp.isEmpty {
      details[0].figures.append(SeenFigure(name: "least detail of print", value: sharp.min(), digits: 2, fine: 0.02))
    }
  }

  private static func at(_ share: Double, of sorted: [Double]) -> Double? {
    sorted.isEmpty ? nil : sorted[min(Int((Double(sorted.count) * share).rounded(.down)), sorted.count - 1)]
  }

  private static func part(_ count: Int, of all: Int) -> Double? { all == 0 ? nil : Double(count) / Double(all) * 100 }

  /// How long after the end something was so and stayed it.
  private static func settled(
    _ moments: [SeenMoment], _ fingers: SeenFingers, _ isSo: (SeenMoment) -> Bool
  ) -> Double {
    let over = moments.filter { $0.time >= fingers.lifted }
    let first = over.lastIndex { !isSo($0) }.map { over.index(after: $0) } ?? over.startIndex
    return first < over.count ? over[first].time - fingers.lifted : .infinity
  }

  /// How long the paper still changes its size after the fingers were lifted.
  private static func goesOn(_ moments: [SeenMoment], _ fingers: SeenFingers) -> Double {
    let last = moments.indices.dropFirst().last { index in
      abs(moments[index].seen / moments[index - 1].seen - 1) > 0.0005
    }
    return last.map { max(moments[$0].time - fingers.lifted, 0) } ?? 0
  }
}

/// How evenly the size goes on from picture to picture, compared with what the fingers mean.
///
/// A paper that follows them evenly but a little later is even. So first the delay is found with which it fits the
/// fingers best, and then each step is compared with the one that the fingers made that much earlier.
struct Evenness {
  /// How much a step differs from the one that was meant, of the usual step, in per cent.
  let unevenness: Double
  let delay: Double
  /// The largest step of the paper and of the fingers in the time of one picture, in per cent of the size.
  let largest: Double
  let meant: Double

  init?(_ moments: [SeenMoment], _ fingers: SeenFingers) {
    guard !fingers.isPress, moments.count > 10 else { return nil }
    let judged = moments.prefix { $0.time <= fingers.rested + 100 }
    let (times, seen) = (judged.map(\.time), judged.map { log2(Double($0.seen)) })
    func size(_ time: Double) -> Double { log2(Double(fingers.size(at: time))) }
    var best = (delay: 0.0, off: Double.infinity)
    for half in 0...300 {
      let delay = Double(half) / 2
      var off = 0.0
      for (time, seen) in zip(times, seen) {
        let way = seen - size(time - delay)
        off += way * way
      }
      if off < best.off { best = (delay, off) }
    }
    delay = best.delay
    var (squares, sum, count) = (0.0, 0.0, 0)
    var (most, mostMeant) = (0.0, 0.0)
    for index in 1..<times.count {
      let step = seen[index] - seen[index - 1]
      let meant = size(times[index] - best.delay) - size(times[index - 1] - best.delay)
      (most, mostMeant) = (max(most, abs(step)), max(mostMeant, abs(meant)))
      guard abs(step) > 1e-5 || abs(meant) > 1e-5 else { continue }
      squares += pow(step - meant, 2)
      sum += abs(meant)
      count += 1
    }
    guard count > 0, sum > 0 else { return nil }
    unevenness = sqrt(squares / Double(count)) / (sum / Double(count)) * 100
    (largest, self.meant) = ((exp2(most) - 1) * 100, (exp2(mostMeant) - 1) * 100)
  }
}
