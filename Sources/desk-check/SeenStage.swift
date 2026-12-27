import AppKit
import DeskKit
import MarginApp
import MarginCore

/// Plays the fingers in a window and looks at every picture of the screen meanwhile.
///
/// The main thread is left to the app as it is in a window on the screen: a report is given to it when it comes, and in
/// between the run loop goes on by itself. When a picture is due the window is drawn as it is then. If the app is busy at
/// that moment, the picture before stays, as it does on the screen. The pictures come in step with the real screen, because
/// what moves by itself in the app goes along with that.
@MainActor
struct SeenStage {
  let hand: Hand
  let layers: SeenLayers
  /// The page under the fingers, counted from 0.
  let index: Int
  /// Where the fingers are, in points from the top left of the window.
  let place: CGPoint
  let pace: Double
  /// How much of the window is looked at for sharp print, in pixels, with the fingers in its middle.
  private static let sight = CGSize(width: 960, height: 600)
  /// A picture that comes this much late, in milliseconds, would still be the one that is due.
  private static let grace = 1.5
  private static let awake = 3.5

  private var scale: CGFloat { SeenMeasures.scale }
  private var page: Page { hand.model.packet.pages[index] }
  private var fingersInPixels: CGPoint { CGPoint(x: place.x * scale, y: place.y * scale) }

  /// What of a sheet is looked at.
  private func area(on frame: CGRect) -> CGRect {
    CGRect(
      x: fingersInPixels.x - Self.sight.width / 2, y: fingersInPixels.y - Self.sight.height / 2,
      width: Self.sight.width, height: Self.sight.height
    ).intersection(frame.insetBy(dx: 8, dy: 8)).integral
  }

  private var washes: [SeenDetail.Wash] { layers.sheet(at: fingersInPixels).map(layers.washes) ?? [] }

  /// Which number the measure gives to print that was drawn for another size.
  func whatSoftMeans() -> String? {
    guard let sheet = layers.sheet(at: fingersInPixels) else { return nil }
    let frame = layers.frame(of: sheet).rounded
    let washes = washes
    let parts: [CGFloat] = [0.98, 0.95, 0.9, 0.8, 0.67, 0.5, 0.4]
    let said = parts.map { part in
      String(
        format: "%.0f%%: %.2f", part * 100,
        SeenDetail.soft(page, washes, frame: frame, area: area(on: frame), drawnFor: part))
    }
    let all = said.joined(separator: ", ")
    return "how sharp print is called that was drawn for a part of the size it is seen at: \(all)"
  }

  /// - Parameters:
  ///   - looks: Draws the window for every picture and says how sharp it is. The compositor has to take the layers of the
  ///     window for that, which costs the main thread some milliseconds whenever something is laid out. Without it the app
  ///     is left alone, and what it needs is only its own.
  ///   - times: When to keep the whole picture.
  func play(_ fingers: SeenFingers, looks: Bool, keeps times: [Double] = []) throws -> SeenPlay {
    let compositor = looks ? try Compositor(hand.window, scale: scale) : nil
    defer { compositor?.giveBack() }
    // The first pictures take longer, because everything is new to the graphics card.
    for _ in 0..<(looks ? 5 : 0) {
      compositor?.draw(showing: CGRect(x: 0, y: 0, width: 8, height: 8)) { _ in }
      compositor?.finish()
      hand.settle(0.05)
    }
    let washes = washes
    // Nobody sees the window, and macOS lets the timers of such an app wait. Those of one that is worked with don't.
    let awake = ProcessInfo.processInfo.beginActivity(
      options: [.userInitiated, .latencyCritical], reason: "Somebody changes the size of the pages.")
    defer { ProcessInfo.processInfo.endActivity(awake) }
    let (desk, watch, found) = (hand.desk, MainWatch(), Found())
    watch.begin()
    defer { watch.end() }
    let gap = 1_000 / pace
    let first = layers.sheet(at: fingersInPixels).map(layers.frame) ?? .zero
    var eye = Eye(
      stage: self, compositor: compositor, found: found, times: times,
      // The place on the paper that is under the fingers when they touch down, as a share of the page.
      held: CGPoint(
        x: (fingersInPixels.x - first.minX) / max(first.width, 1),
        y: (fingersInPixels.y - first.minY) / max(first.height, 1)))
    var nothing = SeenMoment(time: 0)
    nothing.seen = first.width / page.size.width / scale
    var moments: [SeenMoment] = []
    var (next, laidOut) = (0, 0)
    var layout = desk.currentLayout
    let start = nextBeat(gap)
    func clock() -> Double { (ContinuousClock.now - start) / .milliseconds(1) }
    func count() {
      let now = desk.currentLayout
      if now.zoom != layout.zoom || now.sheets.first?.frame != layout.sheets.first?.frame { laidOut += 1 }
      layout = now
    }
    func due() -> Double { Double(moments.count) * gap }
    func show(_ moment: SeenMoment) {
      var moment = moment
      moment.time = due()
      (moment.isDown, moment.fingers) = (isDown(fingers, moment.time), fingers.size(at: moment.time))
      moments.append(moment)
    }
    func look() -> SeenMoment {
      watch.open()
      hand.window.contentView?.layoutSubtreeIfNeeded()
      CATransaction.flush()
      watch.close()
      count()
      defer { laidOut = 0 }
      return eye.look(at: due(), watch.take(), laidOut: laidOut)
    }
    // What the last report has led to, if no picture has shown it yet, and whether nobody has looked at it either.
    var early: SeenMoment?
    var isNew = false
    // An app that is behind still has reports to work through when the fingers are up.
    var last = Int.max
    while moments.count <= last {
      // Busy until after a picture was due: the screen has shown what there was before that.
      var isLate = false
      while moments.count <= last, due() < clock() - Self.grace {
        if let seen = early {
          eye.show()
          show(seen)
        } else {
          show((moments.last ?? nothing).again)
        }
        (early, isLate) = (nil, true)
      }
      if isLate { continue }
      if due() <= clock() {
        let seen = look()
        eye.show()
        show(seen)
        (early, isNew) = (nil, false)
        continue
      }
      let reportAt = next < fingers.reports.count ? fingers.reports[next].at : .infinity
      guard clock() >= reportAt else {
        // The last moments before something is due are waited for awake. A sleep ends some 2.5 ms late in a tool that has
        // to stand back behind the other apps of this Mac.
        let left = min(due(), reportAt) - clock()
        CFRunLoopRunInMode(.defaultMode, max(left - Self.awake, 0) / 1_000, false)
        count()
        continue
      }
      // This one waits already, so the next picture may be due before it is done, and shows what came of the last one.
      if isNew { early = look() }
      watch.open()
      // It says when the trackpad made it, also if the app was busy and hears of it later.
      let made = ProcessInfo.processInfo.systemUptime - (clock() - reportAt) / 1_000
      give(fingers.reports[next].what, at: made)
      next += 1
      if next == fingers.reports.count { last = Int((max(fingers.lifted, clock()) + SeenMeasures.after) / gap) }
      count()
      CFRunLoopRunInMode(.defaultMode, 0, true)
      hand.window.contentView?.layoutSubtreeIfNeeded()
      CATransaction.flush()
      watch.close()
      count()
      isNew = true
      // Something else may take long before the next picture, too. Looking costs nothing as long as nothing is drawn.
      if !looks, due() >= clock() - Self.grace { (early, isNew) = (look(), false) }
    }
    compositor?.finish()
    let best = best(for: eye.frames, washes)
    for index in moments.indices {
      let look = moments[index].look
      if let energy = found.energy(look), let best = best[look], best > 0 { moments[index].sharp = energy / best }
    }
    return SeenPlay(
      moments: moments,
      kept: eye.kept.map { kept in
        var kept = kept
        kept.picture = found.picture(kept.look)
        return kept
      })
  }

  /// Looks at the window, and remembers what was shown last.
  @MainActor
  private struct Eye {
    let stage: SeenStage
    let compositor: Compositor?
    let found: Found
    let times: [Double]
    let held: CGPoint
    private(set) var frames: [Int: (frame: CGRect, area: CGRect)] = [:]
    private(set) var kept: [SeenFrames.Kept] = []
    private var looks = 0
    private var keeping: SeenFrames.Kept?
    /// What lay beside the paper and on it, in the last picture that was shown and in the last one that was looked at.
    private var shown: (beside: [ObjectIdentifier: SeenLayers.Thing], drawn: Set<ObjectIdentifier>)
    private var seen: (beside: [ObjectIdentifier: SeenLayers.Thing], drawn: Set<ObjectIdentifier>)
    private var work = (all: 0.0, longest: 0.0, laidOut: 0)

    init(stage: SeenStage, compositor: Compositor?, found: Found, times: [Double], held: CGPoint) {
      (self.stage, self.compositor, self.found, self.times, self.held) = (stage, compositor, found, times, held)
      let layers = stage.layers
      shown = (layers.beside(), layers.sheet(at: stage.fingersInPixels).map(layers.drawn) ?? [])
      seen = shown
    }

    /// What was looked at last is on the screen.
    mutating func show() {
      (shown, work) = (seen, (0, 0, 0))
      if let keeping { kept.append(keeping) }
      keeping = nil
    }

    /// - Parameters:
    ///   - time: When the picture is due that this would be.
    ///   - busy: What the main thread did since the last look.
    mutating func look(at time: Double, _ busy: (all: Double, longest: Double), laidOut: Int) -> SeenMoment {
      let (began, layers, fingers, scale) = (ContinuousClock.now, stage.layers, stage.fingersInPixels, stage.scale)
      work = (work.all + busy.all, max(work.longest, busy.longest), work.laidOut + laidOut)
      looks += 1
      let number = looks
      var moment = SeenMoment(time: time)
      moment.look = number
      (moment.main, moment.stop, moment.laidOut) = work
      if let sheet = layers.sheet(at: fingers) {
        let frame = layers.frame(of: sheet)
        moment.seen = frame.width / stage.page.size.width / scale
        moment.slid = CGPoint(
          x: (frame.minX + held.x * frame.width - fingers.x) / scale,
          y: (frame.minY + held.y * frame.height - fingers.y) / scale)
        moment.pixels = layers.pixels(of: sheet, at: fingers) ?? 0
        seen.drawn = layers.drawn(on: sheet)
        moment.redrawn = seen.drawn.subtracting(shown.drawn).count
        let area = stage.area(on: frame.rounded)
        if compositor != nil, area.width > 200, area.height > 100 { frames[number] = (frame.rounded, area) }
      }
      seen.beside = layers.beside()
      moment.compare(seen.beside, with: shown.beside, scale: scale)
      keeping = nil
      if let compositor {
        if kept.count < times.count, time >= times[kept.count] {
          keeping = SeenFrames.Kept(time: time, look: number, fingers: fingers, margin: layers.marginLeft)
          compositor.draw(showing: CGRect(x: 0, y: 0, width: 20_000, height: 20_000)) { [found] in
            found.keep($0.picture(), number)
          }
        }
        if let area = frames[number]?.area {
          compositor.draw(showing: area) { [found] in found.take(SeenDetail.energy($0), number) }
        } else if keeping == nil {
          compositor.draw(showing: CGRect(x: 0, y: 0, width: 8, height: 8)) { _ in }
        }
      }
      moment.measured = (ContinuousClock.now - began) / .milliseconds(1)
      return moment
    }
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

  private func isDown(_ fingers: SeenFingers, _ time: Double) -> Bool { time > 0 && time < fingers.lifted }

  private func give(_ report: SeenFingers.Report, at time: TimeInterval) {
    switch report {
    case .magnify(let phase, let amount): hand.magnify(phase, by: amount, at: place, time: time)
    case .slide(let phase, let distance): hand.slide(phase, by: distance, flags: .command, at: place, time: time)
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
    for (frame, area) in frames.values { keys[Key(frame, area)] = (frame, area) }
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

extension SeenMoment {
  /// What is beside the paper now, and what was there in the picture before.
  ///
  /// All of the margin goes sideways with the edge of the paper. That is told apart from a note that goes up or down.
  mutating func compare(
    _ now: [ObjectIdentifier: SeenLayers.Thing], with before: [ObjectIdentifier: SeenLayers.Thing], scale: CGFloat
  ) {
    var (moved, faded): ([CGFloat], [CGFloat]) = ([], [])
    for (id, thing) in now {
      // SwiftUI makes a few more notes than fit the window, and nobody sees those.
      guard let old = before[id], thing.isInView || old.isInView else { continue }
      // It also takes a layer that is over for another text. That didn't come from there.
      guard old.picture == thing.picture || old.frame.size == thing.frame.size else { continue }
      let way = abs(thing.frame.minY - old.frame.minY) / scale
      if way >= 0.5 { moved.append(thing.frame.midY / scale) }
      if thing.isInView, old.isInView {
        noteWay = max(noteWay, way)
      }
      marginWay = max(marginWay, abs(thing.frame.minX - old.frame.minX) / scale)
      if abs(thing.strength - old.strength) > 0.08 { faded.append(thing.frame.midY / scale) }
    }
    (notesMoved, notesFaded) = (Self.notes(at: moved), Self.notes(at: faded))
    // Of the one in the middle. The head of the margin has its own.
    let strengths = now.values.map(\.strength).sorted()
    strength = strengths.isEmpty ? 0 : strengths[strengths.count / 2]
  }

  /// How many notes these pieces belong to. What a note says stands closer together than one note and the next.
  private static func notes(at heights: [CGFloat]) -> Int {
    let sorted = heights.sorted()
    return zip(sorted, sorted.dropFirst()).count { $1 - $0 > 19 } + (sorted.isEmpty ? 0 : 1)
  }
}

extension CGRect {
  fileprivate var rounded: CGRect {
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

/// How long the main thread is at something without a rest: from when the run loop wakes until it waits again, and all
/// of what a report of the fingers brings with it.
@MainActor
private final class MainWatch {
  private var openedAt: ContinuousClock.Instant?
  private var observers: [CFRunLoopObserver] = []
  private var (all, longest) = (0.0, 0.0)

  func open() { if openedAt == nil { openedAt = .now } }

  func close() {
    guard let start = openedAt else { return }
    openedAt = nil
    let took = (ContinuousClock.now - start) / .milliseconds(1)
    // Looking whether there is anything to do isn't doing it.
    if took > 0.1 { all += took }
    longest = max(longest, took)
  }

  /// Everything since it was asked last.
  func take() -> (all: Double, longest: Double) {
    defer { (all, longest) = (0, 0) }
    return (all, longest)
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
    observe([.beforeWaiting, .exit], .max) { [weak self] in self?.close() }
  }

  func end() {
    for observer in observers { CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes) }
    observers = []
  }
}
