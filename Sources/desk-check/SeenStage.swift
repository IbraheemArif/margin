import AppKit
import DeskKit
import MarginApp
import MarginCore

/// Plays the fingers in a window and looks at every picture of the screen meanwhile.
///
/// The main thread is left to the app as it is in a window on the screen: a report is given to it when it comes, and in
/// between the run loop goes on by itself. When a picture is due the window is read as it is then. If the app is busy at
/// that moment, the screen shows what it had handed over last. The pictures come in step with the real screen, because
/// what moves by itself in the app goes along with that.
@MainActor
struct SeenStage {
  let hand: Hand
  let layers: SeenLayers
  let notes: SeenNotes
  /// The page under the fingers, counted from 0.
  let index: Int
  /// Where the fingers are, in points from the top left of the window.
  let place: CGPoint
  let pace: Double
  /// How many pixels there are across a page, if it is only a picture.
  let most: CGFloat?
  /// How much of the window is looked at for sharp print, in pixels, with the fingers in its middle.
  private static let sight = CGSize(width: 960, height: 600)
  /// A picture that comes this much late, in milliseconds, would still be the one that is due.
  fileprivate static let grace = 1.5

  fileprivate var scale: CGFloat { SeenMeasures.scale }
  fileprivate var page: Page { hand.model.packet.pages[index] }
  fileprivate var fingersInPixels: CGPoint { CGPoint(x: place.x * scale, y: place.y * scale) }

  /// What of a sheet is looked at.
  fileprivate func area(on frame: CGRect) -> CGRect {
    CGRect(
      x: fingersInPixels.x - Self.sight.width / 2, y: fingersInPixels.y - Self.sight.height / 2,
      width: Self.sight.width, height: Self.sight.height
    ).intersection(frame.insetBy(dx: 8, dy: 8)).integral
  }

  /// Which number the measure of detail gives to print that was drawn for another size.
  func whatSoftMeans() -> String? {
    guard let sheet = layers.read().sheet(at: fingersInPixels) else { return nil }
    let (frame, washes) = (sheet.frame.rounded, layers.washes(at: fingersInPixels))
    let parts: [CGFloat] = [0.98, 0.95, 0.9, 0.8, 0.67, 0.5, 0.4]
    let said = parts.map { part in
      String(
        format: "%.0f%%: %.2f", part * 100,
        SeenDetail.soft(page, washes, frame: frame, area: area(on: frame), drawnFor: part))
    }
    let all = said.joined(separator: ", ")
    return "how much detail print has that was drawn for a part of the size it is seen at: \(all)"
  }

  /// How long the main thread is busy in 300 ms in which nothing happens.
  static func stillness(pace: Double) -> Double {
    let (watch, alarm) = (MainWatch(), Alarm())
    watch.begin()
    defer {
      watch.end()
      alarm.end()
    }
    let start = ContinuousClock.now
    for picture in 1...Int(0.3 * pace) { alarm.sleep(until: start + .microseconds(Int(Double(picture) / pace * 1e6))) }
    return SeenWork.all(watch.pieces(since: start), from: 0, pace: pace)
  }

  /// - Parameters:
  ///   - looks: Draws the window as the window server does, for what the end of the gesture changes in it. The compositor
  ///     has to take the layers of the window for that, which costs the main thread some milliseconds whenever something is
  ///     laid out. Without it the app is left alone, and what it needs is only its own.
  ///   - isDetailed: Draws it for every picture, and says how much detail the print has.
  ///   - times: When to keep the whole picture.
  func play(_ fingers: SeenFingers, looks: Bool, isDetailed: Bool = false, keeps times: [Double] = []) throws
    -> SeenPlay
  {
    let compositor = looks ? try Compositor(hand.window, scale: scale) : nil
    defer { compositor?.giveBack() }
    // The first pictures take longer, because everything is new to the graphics card.
    for _ in 0..<(looks ? 5 : 0) {
      compositor?.draw(showing: CGRect(x: 0, y: 0, width: 8, height: 8)) { _ in }
      compositor?.finish()
      hand.settle(0.05)
    }
    let washes = isDetailed ? layers.washes(at: fingersInPixels) : []
    // Nobody sees the window, and macOS lets the timers of such an app wait. Those of one that is worked with don't.
    let awake = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiated, .latencyCritical], reason: "Somebody changes the size of the pages.")
    defer { ProcessInfo.processInfo.endActivity(awake) }
    let (watch, alarm) = (MainWatch(), Alarm())
    defer { alarm.end() }
    let start = nextBeat(1_000 / pace)
    let uptime = ProcessInfo.processInfo.systemUptime + (start - .now) / .seconds(1)
    let screen = Screen(self, fingers, watch, start, compositor, isDetailed: isDetailed, times: times)
    watch.onRest = { [weak screen] in screen?.handedOver() }
    watch.begin()
    defer { watch.end() }
    var next = 0
    // An app that is behind still has reports to work through when the fingers are up.
    var last = Int.max
    while screen.shown.count <= last {
      screen.pass()
      guard screen.shown.count <= last else { break }
      if screen.due <= screen.now {
        screen.look()
        screen.show()
        continue
      }
      let reportAt = next < fingers.reports.count ? fingers.reports[next].at : .infinity
      guard screen.now >= reportAt else {
        alarm.sleep(until: start + .microseconds(Int(min(screen.due, reportAt) * 1_000)))
        screen.count()
        continue
      }
      // The next picture may be due before the app is done with this one, and shows what came of the last one.
      if screen.isBehind { screen.look() }
      let report = fingers.reports[next]
      next += 1
      if next == fingers.reports.count {
        last = Int((max(report.at, screen.now) + SeenMeasures.after) * pace / 1_000)
      }
      if let takes = report.what.takes { screen.fingersAreDown = takes }
      if report.at == fingers.lifted { screen.liftedAt = screen.now }
      watch.open()
      give(report.what, at: uptime + report.made / 1_000)
      screen.count()
      CFRunLoopRunInMode(.defaultMode, 0, true)
      watch.open()
      hand.window.contentView?.layoutSubtreeIfNeeded()
      CATransaction.flush()
      watch.close()
      screen.handedOver(isSure: true)
    }
    compositor?.finish()
    var play = screen.play()
    if isDetailed {
      var frames: [Int: (frame: CGRect, area: CGRect)] = [:]
      for (number, frame) in screen.judged { frames[number] = (frame, area(on: frame)) }
      let best = best(for: frames, washes)
      for index in play.moments.indices {
        let look = play.moments[index].look
        if let energy = screen.found.energy(look), let best = best[look], best > 0 {
          play.moments[index].sharp = energy / best
        }
      }
    }
    return play
  }

  /// Shortly before the screen says that it shows another picture. What the app then does to go along is seen in the next.
  private func nextBeat(_ gap: Double) -> ContinuousClock.Instant {
    let beat = Beat()
    let link = (hand.window.screen ?? .main)?.displayLink(target: beat, selector: #selector(Beat.fire))
    link?.add(to: .main, forMode: .common)
    RunLoop.main.run(until: Date().addingTimeInterval(0.12))
    link?.invalidate()
    var next = (beat.times.last ?? .now) - .microseconds(500)
    while next < .now + .milliseconds(20) { next += .microseconds(Int(gap * 1_000)) }
    return next
  }

  private func give(_ report: SeenFingers.Report, at time: TimeInterval) {
    switch report {
    case .magnify(let phase, let amount): hand.magnify(phase, by: amount, at: place, time: time)
    case .slide(let phase, let distance): hand.slide(phase, by: distance, flags: .command, at: place, time: time)
    case .scroll(let phase, let distance): hand.slide(phase, by: distance, at: place, time: time)
    case .plus: hand.desk.show(.larger)
    }
  }

  /// The detail that each picture could have had, from the page drawn directly at the size and the place it was seen at.
  private func best(
    for frames: [Int: (frame: CGRect, area: CGRect)], _ washes: [SeenDetail.Wash]
  ) -> [Int: Double] {
    struct Key: Hashable {
      var frame: [Int]
      init(_ frame: CGRect, _ area: CGRect) {
        self.frame = [frame, area].flatMap { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0) } }
      }
    }
    var keys: [Key: (frame: CGRect, area: CGRect)] = [:]
    for (frame, area) in frames.values where area.width > 200 && area.height > 100 {
      keys[Key(frame, area)] = (frame, area)
    }
    let (all, page) = (Array(keys), page)
    let found = Found()
    // Three at once, as many as there are copies of the file to draw from.
    DispatchQueue.concurrentPerform(iterations: 3) { part in
      for index in stride(from: part, to: all.count, by: 3) {
        autoreleasepool {
          found.take(SeenDetail.best(page, washes, frame: all[index].value.frame, area: all[index].value.area), index)
        }
      }
    }
    var best: [Key: Double] = [:]
    for index in all.indices { best[all[index].key] = found.energy(index) }
    return frames.mapValues { best[Key($0.frame, $0.area)] ?? 0 }
  }
}

// MARK: - What the screen shows

/// The pictures of the screen one after another, and what the app had handed over when each of them was due.
@MainActor
private final class Screen {
  private struct Look {
    var number: Int
    var window: SeenWindow
  }

  private(set) var shown: [SeenMoment] = []
  /// The sheet under the fingers in each look, for whoever wants to know how much detail it could have.
  private(set) var judged: [Int: CGRect] = [:]
  let found = Found()
  var fingersAreDown = false
  var liftedAt: Double?

  private let stage: SeenStage
  private let fingers: SeenFingers
  private let watch: MainWatch
  private let start: ContinuousClock.Instant
  private let compositor: Compositor?
  private let isDetailed: Bool
  private let times: [Double]
  private let gap: Double
  /// All that was looked at, for when there is time to think about it.
  private var looks: [SeenWindow]
  /// The number of the look that no picture has shown yet.
  private var waiting: Int?
  /// The app has handed something over since the last look.
  private(set) var isBehind = false
  /// The picture that the last look was meant for.
  private var lookedFor = -1
  private var isLooking = false
  private var layout: DeskLayout
  private var laidOut = (down: 0, up: 0)
  private var measured = 0.0
  private var kept: [SeenFrames.Kept] = []
  private var end: SeenEnd?

  init(
    _ stage: SeenStage, _ fingers: SeenFingers, _ watch: MainWatch, _ start: ContinuousClock.Instant,
    _ compositor: Compositor?, isDetailed: Bool, times: [Double]
  ) {
    (self.stage, self.fingers, self.watch, self.start, self.compositor) = (stage, fingers, watch, start, compositor)
    (self.isDetailed, self.times) = (isDetailed, times)
    gap = 1_000 / stage.pace
    layout = stage.hand.desk.currentLayout
    looks = [stage.layers.read()]
    if compositor != nil, !fingers.goesOn { end = SeenEnd(stage.layers, stage.notes) }
  }

  var now: Double { (ContinuousClock.now - start) / .milliseconds(1) }
  /// When the next picture is.
  var due: Double { Double(shown.count) * gap }

  /// Notices when the desk is laid out.
  func count() {
    let now = stage.hand.desk.currentLayout
    if now.zoom != layout.zoom || now.sheets.first?.frame != layout.sheets.first?.frame {
      if fingersAreDown { laidOut.down += 1 } else { laidOut.up += 1 }
      if liftedAt != nil { end?.isLaidOut = true }
    }
    layout = now
  }

  /// The main thread rests for a moment, and everything that it did is with the window server.
  ///
  /// An app that has much to do does it in pieces, and hands each of them over. So a picture that was due meanwhile shows
  /// what was there before the last piece, which is looked at here: soon before a picture is due, and once for each in any
  /// case. That costs some time, so it isn't done after every piece.
  func handedOver(isSure: Bool = false) {
    guard !isLooking else { return }
    count()
    pass()
    guard isSure || watch.last > 0.05 else { return }
    isBehind = true
    guard compositor == nil else { return }
    if due - now < 2 || lookedFor != shown.count { look() }
  }

  /// The pictures that were due while the app was busy.
  func pass() {
    while due < now - SeenStage.grace { show(isBlind: isBehind) }
  }

  func look() {
    guard !isLooking else { return }
    isLooking = true
    defer { isLooking = false }
    watch.open()
    stage.hand.window.contentView?.layoutSubtreeIfNeeded()
    CATransaction.flush()
    watch.close()
    count()
    let began = ContinuousClock.now
    let window = stage.layers.read()
    looks.append(window)
    (waiting, isBehind, lookedFor) = (looks.count - 1, false, shown.count)
    draw(window, looks.count - 1)
    measured += (ContinuousClock.now - began) / .milliseconds(1)
  }

  private func draw(_ window: SeenWindow, _ number: Int) {
    guard let compositor else { return }
    let (fingers, all) = (stage.fingersInPixels, CGRect(x: 0, y: 0, width: 20_000, height: 20_000))
    if kept.count < times.count, due >= times[kept.count] {
      kept.append(SeenFrames.Kept(time: due, look: number, fingers: fingers, margin: window.marginLeft))
      compositor.draw(showing: all) { [found] in found.keep($0.picture(), number) }
    }
    if isDetailed, let sheet = window.sheet(at: fingers) {
      judged[number] = sheet.frame.rounded
      compositor.draw(showing: stage.area(on: sheet.frame.rounded)) { [found] in
        found.take(SeenDetail.energy($0), number)
      }
    }
    // From a little before the fingers are lifted.
    guard due > self.fingers.lifted - 30, let end else { return }
    end.look(at: due - (liftedAt ?? due), window, compositor)
  }

  /// One picture of the screen: what was looked at last.
  ///
  /// - Parameter isBlind: Something newer was handed over in time, and nobody looked at it.
  func show(isBlind: Bool = false) {
    var moment = SeenMoment(time: due)
    (moment.isSame, moment.isBlind) = (waiting == nil, isBlind)
    moment.look = waiting ?? shown.last?.look ?? 0
    moment.isDown = fingers.isDown(at: moment.time)
    moment.fingers = fingers.size(at: moment.time)
    let busy = watch.take()
    (moment.main, moment.stop) = busy
    (moment.laidOut, moment.laidOutAfter, moment.measured) = (laidOut.down, laidOut.up, measured)
    (laidOut, measured, waiting) = ((0, 0), 0, nil)
    shown.append(moment)
  }

  /// Everything that the pictures say, now that there is time to work it out.
  func play() -> SeenPlay {
    let (scale, size) = (stage.scale, stage.page.size)
    let (place, first) = (stage.fingersInPixels, looks[0].sheet(at: stage.fingersInPixels)?.frame ?? .zero)
    // The place on the paper that is under the fingers when they touch down, as a share of the page.
    let held = CGPoint(
      x: (place.x - first.minX) / max(first.width, 1), y: (place.y - first.minY) / max(first.height, 1))
    let levels = looks.map(stage.notes.level)
    var before = 0
    for index in shown.indices {
      let look = shown[index].look
      let window = looks[look]
      shown[index].read(window, page: stage.index, under: place, most: stage.most)
      shown[index].level = levels[look]
      if let frame = window.sheets.first(where: { $0.page == stage.index })?.frame {
        shown[index].seen = frame.width / size.width / scale
        shown[index].slid = CGPoint(
          x: (frame.minX + held.x * frame.width - place.x) / scale,
          y: (frame.minY + held.y * frame.height - place.y) / scale)
      } else if index > 0 {
        (shown[index].seen, shown[index].slid) = (shown[index - 1].seen, shown[index - 1].slid)
      }
      shown[index].compare(window, with: looks[before], scale: scale)
      before = look
    }
    return SeenPlay(
      moments: shown, pieces: watch.pieces(since: start), pace: stage.pace, liftedAt: liftedAt ?? fingers.lifted,
      end: end?.said(),
      kept: kept.map { kept in
        var kept = kept
        kept.picture = found.picture(kept.look)
        return kept
      })
  }
}

extension CGRect {
  var rounded: CGRect {
    let (left, top) = (minX.rounded(), minY.rounded())
    return CGRect(x: left, y: top, width: maxX.rounded() - left, height: maxY.rounded() - top)
  }
}

/// What the graphics card has brought, by the number of the look.
private final class Found: @unchecked Sendable {
  private let lock = NSLock()
  private var energies: [Int: Double] = [:]
  private var pictures: [Int: CGImage] = [:]

  func take(_ energy: Double, _ number: Int) { lock.withLock { energies[number] = energy } }
  func keep(_ picture: CGImage?, _ number: Int) { lock.withLock { pictures[number] = picture } }
  func energy(_ number: Int) -> Double? { lock.withLock { energies[number] } }
  func picture(_ number: Int) -> CGImage? { lock.withLock { pictures[number] } }
}

private final class Beat: NSObject {
  private(set) var times: [ContinuousClock.Instant] = []
  @objc func fire() { times.append(.now) }
}

// MARK: - Waiting

/// Wakes the main thread when something is due, and leaves it to the run loop until then.
///
/// A sleep of its own would end some milliseconds late in a tool that has to stand back behind the other apps of this
/// Mac, and asking the run loop again and again keeps it busy with nothing but being asked. So a thread that macOS wakes
/// on time does it.
private final class Alarm: @unchecked Sendable {
  private let main: CFRunLoop = CFRunLoopGetMain()
  private let start = DispatchSemaphore(value: 0)
  private let lock = NSLock()
  private var time: UInt64?
  private var isOver = false
  /// What is left is waited for awake, in ticks.
  private let early: UInt64
  private let ticks: Double

  init() {
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(base.denom) / Double(base.numer)
    (self.ticks, early) = (ticks, UInt64(150_000 * ticks))
    let thread = Thread { self.ring() }
    thread.qualityOfService = .userInteractive
    thread.start()
  }

  private func ring() {
    var policy = thread_time_constraint_policy_data_t(
      period: 0, computation: UInt32(100_000 * ticks), constraint: UInt32(500_000 * ticks), preemptible: 1)
    let count = mach_msg_type_number_t(
      MemoryLayout<thread_time_constraint_policy_data_t>.size / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &policy) { policy in
      policy.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        thread_policy_set(mach_thread_self(), thread_policy_flavor_t(THREAD_TIME_CONSTRAINT_POLICY), $0, count)
      }
    }
    while true {
      start.wait()
      let goal: UInt64? = lock.withLock { isOver ? nil : time }
      guard let goal else { return }
      mach_wait_until(goal)
      CFRunLoopStop(main)
    }
  }

  @MainActor
  func sleep(until end: ContinuousClock.Instant) {
    let left: Double = (end - ContinuousClock.now) / Duration.nanoseconds(1)
    let goal = mach_absolute_time() + UInt64(max(left, 0) * ticks)
    if goal > mach_absolute_time() + 2 * early {
      lock.withLock { time = goal - early }
      start.signal()
      // It ends when the alarm rings.
      CFRunLoopRunInMode(.defaultMode, 1, false)
    } else {
      CFRunLoopRunInMode(.defaultMode, 0, true)
    }
    var now = mach_absolute_time()
    while now < goal, goal - now <= early { now = mach_absolute_time() }
  }

  func end() {
    lock.withLock { isOver = true }
    start.signal()
  }
}

// MARK: - What the main thread does

/// How long the main thread is at something without a rest: from when the run loop wakes until it waits again, and all
/// of what a report of the fingers brings with it.
@MainActor
private final class MainWatch {
  private var openedAt: ContinuousClock.Instant?
  private var observers: [CFRunLoopObserver] = []
  /// Those since it was asked last.
  private var recent: [Double] = []
  private var pieces: [(at: ContinuousClock.Instant, took: Double)] = []
  /// How long it was at the last piece.
  private(set) var last = 0.0
  /// Everything is handed over, and the main thread has a moment.
  var onRest: () -> Void = {}
  /// Looking whether there is anything to do isn't doing it.
  private static let least = 0.05

  func open() { if openedAt == nil { openedAt = .now } }

  func close() {
    guard let start = openedAt else { return }
    openedAt = nil
    last = (ContinuousClock.now - start) / .milliseconds(1)
    guard last > Self.least else { return }
    recent.append(last)
    pieces.append((start, last))
  }

  /// Everything since it was asked last.
  func take() -> (all: Double, longest: Double) {
    defer { recent = [] }
    return (SeenWork.worth(recent), recent.max() ?? 0)
  }

  func pieces(since start: ContinuousClock.Instant) -> [(at: Double, took: Double)] {
    pieces.map { (($0.at - start) / .milliseconds(1), $0.took) }
  }

  func begin() {
    func observe(_ when: CFRunLoopActivity, _ order: Int, _ work: @escaping @MainActor () -> Void) {
      let observer = CFRunLoopObserverCreateWithHandler(nil, when.rawValue, true, order) { _, _ in
        MainActor.assumeIsolated(work)
      }
      guard let observer else { return }
      CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
      observers.append(observer)
    }
    observe([.entry, .afterWaiting], .min) { [weak self] in self?.open() }
    observe([.beforeWaiting, .exit], .max) { [weak self] in
      guard let self, openedAt != nil else { return }
      close()
      onRest()
    }
  }

  func end() {
    for observer in observers { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
    observers = []
  }
}
