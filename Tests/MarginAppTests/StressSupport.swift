import AppKit
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// Large and strange documents, measured. They take minutes and gigabytes, so they only run when
/// somebody asks for them, and the results go into a table in a folder:
///
///     MARGIN_STRESS=small|full MARGIN_STRESS_DIR=<folder> swift test --filter stress
///
/// `small` makes every document a few dozen pages long, to see that the tests work.
enum Stress {
  static let size = ProcessInfo.processInfo.environment["MARGIN_STRESS"]
  static var isAsked: Bool { size != nil }
  static var isFull: Bool { size == "full" }
  /// How long the long documents are, if not as usual: `MARGIN_STRESS_PAGES=1000,5000`.
  static let pages = ProcessInfo.processInfo.environment["MARGIN_STRESS_PAGES"].map {
    $0.split(separator: ",").compactMap { Int($0) }
  }

  /// Where the documents are kept between runs, because the large ones take a while to make.
  static var folder: URL {
    let folder =
      ProcessInfo.processInfo.environment["MARGIN_STRESS_DIR"].map { URL(filePath: $0) }
      ?? URL.temporaryDirectory.appending(path: "margin-stress")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// A document, made once.
  static func file(_ name: String, _ make: () throws -> Data) rethrows -> URL {
    let file = folder.appending(path: "Documents").appending(path: name)
    if !FileManager.default.fileExists(atPath: file.path) {
      try? FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? make().write(to: file)
    }
    return file
  }

  /// Says a row of results, and keeps it in `results.md` in the folder.
  static func note(_ what: String, _ result: String) {
    let row = "| \(what) | \(result) |"
    print("DBG \(row)")
    let file = folder.appending(path: "results.md")
    if !FileManager.default.fileExists(atPath: file.path) {
      FileManager.default.createFile(atPath: file.path, contents: Data("| What | Result |\n| --- | --- |\n".utf8))
    }
    if let handle = try? FileHandle(forWritingTo: file) {
      handle.seekToEndOfFile()
      handle.write(Data((row + "\n").utf8))
      try? handle.close()
    }
  }

  // MARK: Measuring

  /// Works in a window of its own, closes it, and says whether anything of its document is still in
  /// memory a few seconds later. The forms of the samples are known without reading them, so a
  /// made-up form of any other kind needs the app's own reader.
  @MainActor
  static func closing(readsForms: Bool = false, _ work: (Hand) -> Void) -> Bool {
    weak var model: DocumentModel?
    weak var window: DocumentWindowController?
    autoreleasepool {
      var engines = Engines.samples()
      if readsForms { engines.forms = FormFinder() }
      let hand = Hand(engines: engines)
      work(hand)
      (model, window) = (hand.controller.model, hand.controller)
      hand.close()
    }
    for _ in 0..<40 where model != nil || window != nil {
      autoreleasepool { _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1)) }
    }
    return model != nil || window != nil
  }

  /// What Activity Monitor would show, in megabytes. The memory that is free again is meant to be given back before that,
  /// but on macOS 26 the call does nothing, and the number depends on what macOS has taken back by itself.
  static func megabytes() -> Int {
    malloc_zone_pressure_relief(nil, 0)
    return megabytesWithoutRelief()
  }

  /// The same as it is, without giving anything back first.
  static func megabytesWithoutRelief() -> Int {
    var facts = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: facts) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &facts) { facts in
      facts.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Int(facts.phys_footprint / 1_000_000) : -1
  }

  static func milliseconds(_ duration: Duration) -> Double { duration / .milliseconds(1) }

  static func ms(_ value: Double) -> String {
    value >= 10_000
      ? (value / 1_000).formatted(.number.precision(.fractionLength(0))) + " s"
      : value >= 1_000
        ? (value / 1_000).formatted(.number.precision(.fractionLength(1))) + " s"
        : value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0))) + " ms"
  }

  /// How long something takes on the main thread, and how long the main thread was held at most
  /// until `isDone`, in milliseconds. `worked` is how much of that it worked itself.
  @MainActor
  static func measure(
    _ hand: Hand, most: Double = 120, _ work: () -> Void, until isDone: () -> Bool
  ) -> (time: Double, held: Double, worked: Double, isDone: Bool) {
    let watch = MainWatch()
    let start = ContinuousClock.now
    work()
    let done = hand.wait(most, until: isDone)
    let time = milliseconds(ContinuousClock.now - start)
    let held = watch.stop()
    return (time, held, watch.worked, done)
  }

  /// The frames of gliding through a document, as `desk-check measure` counts them: everything the
  /// main thread does between two pictures on the screen.
  @MainActor
  static func glide(
    _ hand: Hand, by distance: CGFloat, frames: Int, at place: CGPoint? = nil, until isEnd: () -> Bool = { false }
  ) -> Frames {
    var times: [Double] = []
    var next = Date()
    var slowest: (time: Double, at: String)?
    for _ in 0..<frames {
      let start = ContinuousClock.now
      var parts: [Double] = []
      autoreleasepool {
        var last = start
        func lap() {
          parts.append(milliseconds(ContinuousClock.now - last))
          last = .now
        }
        hand.scroll(distance, at: place)
        lap()
        for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
        lap()
        hand.window.contentView?.layoutSubtreeIfNeeded()
        lap()
        CATransaction.flush()
        lap()
      }
      let time = milliseconds(ContinuousClock.now - start)
      times.append(time)
      if time > 100, time > slowest?.time ?? 0 {
        let model = hand.model
        let page = model.currentPage.flatMap { model.page($0) }
        slowest = (
          time,
          "page \((model.currentPage.flatMap { model.packet.index(of: $0) } ?? -1) + 1), "
            + "\(Int(page?.size.width ?? 0)) by \(Int(page?.size.height ?? 0)) (scroll, run loop, layout, flush: "
            + parts.map(ms).joined(separator: ", ") + ")"
        )
      }
      next = max(next.addingTimeInterval(1.0 / 120), Date())
      Thread.sleep(until: next)
      if isEnd() { break }
    }
    return Frames(times, slowest: slowest)
  }

  struct Frames: CustomStringConvertible {
    let sorted: [Double]
    let slowest: (time: Double, at: String)?
    init(_ times: [Double], slowest: (time: Double, at: String)? = nil) {
      sorted = times.sorted()
      self.slowest = slowest
    }
    var middle: Double { sorted.isEmpty ? 0 : sorted[sorted.count / 2] }
    var worst: Double { sorted.last ?? 0 }
    var description: String {
      guard !sorted.isEmpty else { return "no frames" }
      let late = sorted.count { $0 > 1000.0 / 120 }
      return
        "\(sorted.count) frames: middle \(ms(middle)), 95% \(ms(sorted[sorted.count * 95 / 100])), worst \(ms(worst))"
        + (slowest.map { " at \($0.at)" } ?? "") + ", \(late) late"
    }
  }
}

/// How long the main thread was busy at a stretch, seen from another thread that asks it to answer
/// every few milliseconds. That is how long a click would have waited.
final class MainWatch: @unchecked Sendable {
  private let lock = NSLock()
  private var worst: Double = 0
  /// How long the main thread worked during that, in milliseconds. If it is much less, it had to wait for its turn on a
  /// busy Mac, or for something that is held by somebody else.
  private(set) var worked: Double = 0
  private var isOn = true
  /// Since when it owes an answer.
  private var asked: ContinuousClock.Instant?

  init() {
    Thread.detachNewThread { [self] in
      while lock.withLock({ isOn }) {
        lock.withLock { asked = .now }
        let answered = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { [self] in
          let now = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000
          lock.withLock { answer(now) }
          answered.signal()
        }
        answered.wait()
        usleep(3_000)
      }
    }
  }

  /// How long the main thread has worked so far, when it answered last.
  private var before: Double?

  private func answer(_ now: Double? = nil) {
    if let asked, case let held = Stress.milliseconds(ContinuousClock.now - asked), held > worst {
      worst = held
      if let now, let before { worked = now - before }
    }
    if let now { before = now }
    asked = nil
  }

  /// The longest wait, in milliseconds. One that isn't over yet counts as well.
  func stop() -> Double {
    lock.withLock {
      isOn = false
      answer()
      return worst
    }
  }
}

extension Hand {
  /// Opens a file and says what came of it: nil if it opened, or why not.
  @MainActor
  func tryOpen(_ file: URL, most: Double = 300) -> String? {
    controller.open(file, asks: false)
    let isDone = wait(most) {
      controller.model != nil || controller.failure != nil || controller.state.phase.isLocked
    }
    if controller.model != nil { return nil }
    if let failure = controller.failure { return "refused: \(failure.why.localizedDescription)" }
    if controller.state.phase.isLocked { return "asks for its password" }
    return isDone ? "nothing happened" : "still opening after \(Int(most)) s"
  }
}

extension WindowState.Phase {
  var isLocked: Bool { if case .locked = self { true } else { false } }
}
