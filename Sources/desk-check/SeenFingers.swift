import AppKit

/// What somebody does with two fingers, report by report, at times that are always the same.
struct SeenFingers {
  enum Report {
    case magnify(NSEvent.Phase, CGFloat)
    /// Two fingers with Command.
    case slide(NSEvent.Phase, CGFloat)
    /// Two fingers without it.
    case scroll(NSEvent.Phase, CGFloat)
    /// A press on plus.
    case plus

    /// Whether the size is in the fingers from here on, or no longer. Nil if it says nothing about that.
    var takes: Bool? {
      switch self {
      case .magnify(let phase, _), .slide(let phase, _):
        phase == .began ? true : phase == .ended || phase == .cancelled ? false : nil
      case .scroll, .plus: nil
      }
    }
  }

  /// One report of the trackpad, in milliseconds from when the gesture begins.
  struct One {
    /// When it reaches the app.
    var at: Double
    /// When the trackpad made it, as it says itself.
    var made: Double
    var what: Report
  }

  let name: String
  /// What the pages have before.
  let start: CGFloat
  /// Whether it is one of those that all versions were measured with first. They report with every second picture, which
  /// no trackpad does, and all of them equally late.
  let isOld: Bool
  /// How much of its pixels the print has to have. Less is asked for when the size doubles in a third of a second.
  let leastPixels: CGFloat
  private(set) var reports: [One] = []
  /// How large the paper would be if it followed the fingers at once, at the time that each report says.
  private(set) var way: [(at: Double, size: CGFloat)] = []

  /// When the fingers were lifted for the last time from a pinch, or plus was pressed last.
  private(set) var lifted = 0.0
  /// Whether something else moves the paper after that, so nobody can say that nothing may.
  private(set) var goesOn = false
  /// When the fingers moved the size last.
  var rested: Double { way.last?.at ?? 0 }

  var isPress: Bool { reports.contains { if case .plus = $0.what { true } else { false } } }

  /// The size that the fingers mean at a time. Between two reports they go on evenly.
  func size(at time: Double) -> CGFloat {
    // The first one that is later.
    var (low, high) = (0, way.count)
    while low < high {
      let middle = (low + high) / 2
      if way[middle].at >= time { high = middle } else { low = middle + 1 }
    }
    guard low < way.count else { return way.last?.size ?? start }
    guard low > 0 else { return start }
    let (a, b) = (way[low - 1], way[low])
    return a.size * pow(b.size / a.size, CGFloat((time - a.at) / max(b.at - a.at, 0.001)))
  }

  /// Whether the fingers move at a time, and don't only lie there.
  func move(at time: Double) -> Bool {
    guard let next = way.firstIndex(where: { $0.at >= time }), next > 0 else { return false }
    return way[next].size != way[next - 1].size && way[next].at - way[next - 1].at < 35
  }

  /// Whether the size is in the fingers at a time.
  func isDown(at time: Double) -> Bool {
    reports.last { $0.at < time && $0.what.takes != nil }?.what.takes ?? false
  }

  // MARK: As a trackpad reports it

  /// How much later than it was made each report comes, in milliseconds.
  private static let lateness: [Double] = [
    0.4, 2.9, 1.1, 3.8, 0.2, 1.7, 3.1, 0.9, 2.2, 0.1, 3.5, 1.4, 2.6, 0.6, 4.0, 1.9, 0.3, 3.3, 2.4, 0.8, 1.2, 3.7, 0.5,
    2.0, 2.8, 0.0, 1.6, 3.9, 1.0, 2.1, 3.4, 0.7,
  ]
  /// The built-in trackpad and one with a cable, and one without.
  private static let (wired, wireless) = (8.0, 11.0)
  /// Fingers that hardly move say nothing until it is this much.
  private static let least = 0.0006

  /// Those that are like real ones.
  private static let real: [SeenFingers] = [
    SeenFingers("8 ms even") { $0.go(1_000, octaves: 1, isEven: true) },
    SeenFingers("8 ms real") { $0.hesitate() },
    SeenFingers("8 ms quick", leastPixels: 0.7) { $0.go(350, octaves: 1) },
    SeenFingers("8 ms out", from: 2) { $0.go(900, octaves: -1) },
    SeenFingers("11 ms real") { fingers in
      fingers.gap = wireless
      fingers.hesitate()
    },
    SeenFingers("turning round") { fingers in
      for octaves in [0.8, -0.8, 0.6] { fingers.go(320, octaves: octaves) }
    },
    SeenFingers("three pinches") { fingers in
      for number in 0..<3 {
        if number > 0 {
          fingers.time += 120
          fingers.report(.magnify(.began, 0))
        }
        fingers.go(220, octaves: 0.42)
        if number < 2 { fingers.report(.magnify(.ended, 0), after: fingers.gap) }
      }
    },
    SeenFingers("pinch, then scroll") { fingers in
      fingers.go(350, octaves: 0.7)
      fingers.lift()
      fingers.time += 50
      fingers.report(.scroll(.began, 0))
      for number in 0..<30 { fingers.report(.scroll(.changed, 10 * sin(.pi * (CGFloat(number) + 0.5) / 30)), after: 8) }
      fingers.report(.scroll(.ended, 0), after: 8)
    },
    // macOS first takes two fingers for a scroll, and calls that off when they turn out to pinch.
    SeenFingers("scroll called off") { fingers in
      fingers.go(300, octaves: 0.4)
      fingers.report(.scroll(.mayBegin, 0), after: 2)
      fingers.go(200, octaves: 0.3)
      fingers.report(.scroll(.cancelled, 0), after: 2)
      fingers.go(300, octaves: 0.4)
    },
    SeenFingers("8 ms Command") { fingers in
      fingers.isSlide = true
      fingers.go(700, octaves: 1)
    },
    SeenFingers("plus twice", presses: [0, 250], to: [1.25, 1.5]),
  ]

  static let all = real + old

  private var gap = SeenFingers.wired
  private var isSlide = false
  private var time = 0.0
  private var size: CGFloat
  /// How many reports were made.
  private var made = 0
  private var isLifted = false

  /// - Parameter make: What the fingers do between when they touch down and when they are lifted.
  private init(
    _ name: String, from start: CGFloat = 1, leastPixels: CGFloat = 0.85, _ make: (inout SeenFingers) -> Void
  ) {
    (self.name, self.start, self.leastPixels, size, isOld) = (name, start, leastPixels, start, false)
    way = [(0, start)]
    // What it is reported as is known once it is made, so the beginning is put in front.
    make(&self)
    let began = Report.magnify(.began, 0)
    reports.insert(One(at: 0.4, made: 0, what: isSlide ? .slide(.began, 0) : began), at: 0)
    lift()
    // The trackpad knows nothing of the screen.
    shift(by: 2.6)
  }

  /// Presses on plus.
  private init(_ name: String, presses: [Double], to sizes: [CGFloat]) {
    (self.name, start, leastPixels, size, isOld) = (name, 1, 0.85, 1, false)
    way = [(0, 1)]
    for (time, size) in zip(presses, sizes) {
      reports.append(One(at: time, made: time, what: .plus))
      way += [(time, way.last?.size ?? 1), (time, size)]
    }
    lifted = presses.last ?? 0
    shift(by: Self.late)
  }

  private mutating func shift(by milliseconds: Double) {
    for index in reports.indices {
      reports[index].at += milliseconds
      reports[index].made += milliseconds
    }
    for index in way.indices { way[index].at += milliseconds }
    lifted += milliseconds
  }

  private mutating func report(_ what: Report, after gap: Double = 0) {
    time += gap
    let late = Self.lateness[made % Self.lateness.count]
    made += 1
    reports.append(One(at: max(time + late, reports.last?.at ?? 0), made: time, what: what))
  }

  /// The fingers lie still for a moment before they are lifted, as they do.
  private mutating func lift() {
    guard !isLifted else { return goesOn = true }
    isLifted = true
    report(isSlide ? .slide(.ended, 0) : .magnify(.ended, 0), after: gap * 2)
    lifted = reports.last?.at ?? time
  }

  /// The size goes on by some octaves: slowly first, quickest in the middle, and slowly to its end.
  private mutating func go(_ milliseconds: Double, octaves: Double, isEven: Bool = false) {
    let count = Int((milliseconds / gap).rounded())
    var told = 0.0
    let begun = time
    for number in 1...count {
      let part = Double(number) / Double(count)
      let there = octaves * (isEven ? part : part * part * part * (10 - 15 * part + 6 * part * part))
      guard abs(there - told) >= Self.least || number == count else { continue }
      time = begun + Double(number) * gap
      move(by: exp2(there - told))
      told = there
    }
  }

  private mutating func move(by factor: Double) {
    size *= CGFloat(factor)
    report(isSlide ? .slide(.changed, -100 * log(CGFloat(factor))) : .magnify(.changed, CGFloat(factor) - 1))
    way.append((time, size))
  }

  /// The fingers stay down and hardly move. Some trackpads say so all the time, and others nothing.
  private mutating func rest(_ milliseconds: Double, says: Bool) {
    if says {
      for _ in 1..<Int(milliseconds / gap) { report(.magnify(.changed, 0), after: gap) }
      time += gap
    } else {
      time += milliseconds
    }
    way.append((time, size))
  }

  /// Fingers that look where they are going: in, a little back, and in again, with pauses.
  private mutating func hesitate() {
    go(420, octaves: 0.45)
    rest(40, says: false)
    go(300, octaves: 0.3)
    rest(100, says: true)
    go(260, octaves: -0.2)
    rest(150, says: false)
    go(380, octaves: 0.4)
    rest(250, says: true)
    go(280, octaves: 0.15)
    rest(120, says: false)
    go(300, octaves: 0.15)
  }

  // MARK: Those from before

  private static let gaps: [Double] = [8, 17, 11, 25, 9, 14, 21, 8, 12, 19, 16, 10, 23, 13, 8, 18]
  private static let even = 1_000.0 / 60
  /// Their reports come this much after a picture.
  private static let late = 3.0

  private static let old: [SeenFingers] = [
    SeenFingers(old: "even", from: 1) { fingers in
      for _ in 0..<60 { fingers.pinch(after: even, by: 0.0116) }
    },
    // Five stretches, each quicker in its middle than at its ends, and between them fingers that stay down and say
    // nothing. Altogether from 100% to 240%.
    SeenFingers(old: "real", from: 1) { fingers in
      for pause in [40, 100, 150, 250, 0] as [Double] {
        fingers.stretch(14, octaves: 0.2526)
        fingers.pause(pause)
      }
    },
    SeenFingers(old: "in, stop, in", from: 1) { fingers in
      for _ in 0..<24 { fingers.pinch(after: even, by: 0.0175) }
      fingers.pause(300)
      for _ in 0..<24 { fingers.pinch(after: even, by: 0.0175) }
    },
    SeenFingers(old: "quick", from: 1) { fingers in fingers.stretch(17, octaves: 1.322) },
    SeenFingers(old: "Command, two fingers", from: 1) { fingers in
      fingers.isSlide = true
      for _ in 0..<35 { fingers.pinch(after: even, by: 2) }
    },
    SeenFingers(old: "even, out", from: 2) { fingers in
      for _ in 0..<60 { fingers.pinch(after: even, by: -0.0115) }
    },
  ]

  private init(old name: String, from start: CGFloat, _ make: (inout SeenFingers) -> Void) {
    (self.name, self.start, leastPixels, size, isOld) = (name, start, 0.85, start, true)
    way = [(0, start)]
    make(&self)
    reports.insert(One(at: 0, made: 0, what: isSlide ? .slide(.began, 0) : .magnify(.began, 0)), at: 0)
    lifted = time + Self.even
    reports.append(One(at: lifted, made: lifted, what: isSlide ? .slide(.ended, 0) : .magnify(.ended, 0)))
    shift(by: Self.late)
  }

  private mutating func pinch(after gap: Double, by amount: CGFloat) {
    time += gap
    size *= isSlide ? exp(amount / 100) : 1 + amount
    reports.append(One(at: time, made: time, what: isSlide ? .slide(.changed, -amount) : .magnify(.changed, amount)))
    way.append((time, size))
  }

  /// Slowly, quicker and slowly again. A longer gap has more of the way in it.
  private mutating func stretch(_ count: Int, octaves: Double) {
    let gaps = (0..<count).map { Self.gaps[(made + $0) % Self.gaps.count] }
    made += count
    let shares = gaps.enumerated().map { $1 * (sin(.pi * (Double($0) + 0.5) / Double(count)) + 0.15) }
    let all = shares.reduce(0, +)
    for (gap, share) in zip(gaps, shares) { pinch(after: gap, by: CGFloat(exp2(octaves * share / all) - 1)) }
  }

  private mutating func pause(_ milliseconds: Double) {
    guard milliseconds > 0 else { return }
    time += milliseconds
    way.append((time, size))
  }
}
