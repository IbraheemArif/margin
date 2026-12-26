import AppKit

/// What somebody does with two fingers, report by report, at times that are always the same.
struct SeenFingers {
  enum Report {
    case magnify(NSEvent.Phase, CGFloat)
    /// Two fingers with Command.
    case slide(NSEvent.Phase, CGFloat)
    /// A press on plus.
    case plus
  }

  let name: String
  /// What the pages have before.
  let start: CGFloat
  /// In milliseconds from when the fingers touch down.
  private(set) var reports: [(at: Double, what: Report)] = []
  /// How large the paper would be if it followed the fingers at once, at the time of each report.
  private(set) var way: [(at: Double, size: CGFloat)] = []

  /// When the last of them came, which is when the fingers were lifted.
  var lifted: Double { reports.last?.at ?? 0 }
  /// When the fingers moved last.
  var rested: Double { way.last?.at ?? 0 }

  /// The size that the fingers mean at a time. Between two reports they go on evenly.
  func size(at time: Double) -> CGFloat {
    guard let next = way.firstIndex(where: { $0.at >= time }) else { return way.last?.size ?? start }
    guard next > 0 else { return start }
    let (a, b) = (way[next - 1], way[next])
    return a.size + (b.size - a.size) * CGFloat((time - a.at) / max(b.at - a.at, 0.001))
  }

  /// Whether the fingers move at a time, and don't only lie there.
  func move(at time: Double) -> Bool {
    guard let next = way.firstIndex(where: { $0.at >= time }), next > 0 else { return false }
    return way[next].size != way[next - 1].size && way[next].at - way[next - 1].at < 35
  }

  // MARK: What there is

  /// The gaps between the reports of real fingers, which come when the trackpad has something to say.
  private static let gaps: [Double] = [8, 17, 11, 25, 9, 14, 21, 8, 12, 19, 16, 10, 23, 13, 8, 18]
  private static let even = 1_000.0 / 60
  /// The trackpad knows nothing of the screen. Its reports come this much after a picture, and the app has the rest of the
  /// time until the next one to do what they say.
  private static let late = 3.0

  static let all: [SeenFingers] = [
    SeenFingers("even", from: 1) { fingers in
      for _ in 0..<60 { fingers.pinch(after: even, by: 0.0116) }
    },
    // Five stretches, each quicker in its middle than at its ends, and between them fingers that stay down and say
    // nothing. Altogether from 100% to 240%.
    SeenFingers("real", from: 1) { fingers in
      for pause in [40, 100, 150, 250, 0] as [Double] {
        fingers.stretch(14, octaves: 0.2526)
        fingers.rest(pause)
      }
    },
    SeenFingers("in, stop, in", from: 1) { fingers in
      for _ in 0..<24 { fingers.pinch(after: even, by: 0.0175) }
      fingers.rest(300)
      for _ in 0..<24 { fingers.pinch(after: even, by: 0.0175) }
    },
    SeenFingers("quick", from: 1) { fingers in fingers.stretch(17, octaves: 1.322) },
    SeenFingers("Command, two fingers", from: 1) { fingers in
      fingers.isSlide = true
      for _ in 0..<35 { fingers.pinch(after: even, by: 2) }
    },
    SeenFingers("plus twice", from: 1) { fingers in
      fingers.reports = [(late, .plus), (250 + late, .plus)]
      fingers.way = [(0, 1), (late, 1.25), (250, 1.25), (250 + late, 1.5)]
    },
    SeenFingers("even, out", from: 2) { fingers in
      for _ in 0..<60 { fingers.pinch(after: even, by: -0.0115) }
    },
  ]

  private var isSlide = false
  private var time = 0.0
  private var size: CGFloat
  /// How many of the gaps were used.
  private var used = 0

  private init(_ name: String, from start: CGFloat, _ make: (inout SeenFingers) -> Void) {
    (self.name, self.start, size) = (name, start, start)
    make(&self)
    guard !isPress else { return }
    reports.insert((0, isSlide ? .slide(.began, 0) : .magnify(.began, 0)), at: 0)
    way.insert((0, start), at: 0)
    // Fingers are lifted a little after they moved last.
    reports.append((time + Self.even, isSlide ? .slide(.ended, 0) : .magnify(.ended, 0)))
    for index in reports.indices { reports[index].at += Self.late }
    for index in way.indices { way[index].at += Self.late }
  }

  private var isPress: Bool {
    if case .plus = reports.first?.what { true } else { false }
  }

  private mutating func pinch(after gap: Double, by amount: CGFloat) {
    time += gap
    size *= isSlide ? exp(amount / 100) : 1 + amount
    reports.append((time, isSlide ? .slide(.changed, -amount) : .magnify(.changed, amount)))
    way.append((time, size))
  }

  /// Slowly, quicker and slowly again. A longer gap has more of the way in it.
  private mutating func stretch(_ count: Int, octaves: Double) {
    let gaps = (0..<count).map { Self.gaps[(used + $0) % Self.gaps.count] }
    used += count
    let shares = gaps.enumerated().map { $1 * (sin(.pi * (Double($0) + 0.5) / Double(count)) + 0.15) }
    let all = shares.reduce(0, +)
    for (gap, share) in zip(gaps, shares) { pinch(after: gap, by: CGFloat(exp2(octaves * share / all) - 1)) }
  }

  private mutating func rest(_ seconds: Double) {
    guard seconds > 0 else { return }
    time += seconds
    way.append((time, size))
  }
}
