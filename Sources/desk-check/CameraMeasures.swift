import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// What coming close to one blank after another costs, while somebody types. Build it with `-c release`.
///
///     swift run -c release desk-check measure camera
///
/// A frame is the work of the main thread between two pictures of the screen, as everywhere in `Measures`. At 60
/// frames a second there are 16.7 ms for it.
@MainActor
struct CameraMeasures {
  private let frame = 1.0 / 60

  func run() throws {
    // It moves, whatever this Mac is set to.
    ReduceMotion.said = false
    try measure("A form of 12 pages with 300 blanks", first: 0, among: nil)
    try measure("The same form inside 1,000 pages", first: 494, among: 1_000)
    try measure("A form of 80 pages inside 1,000 pages", of: 80, first: 460, among: 1_000)
  }

  private func measure(_ name: String, of count: Int = 12, first: Int, among all: Int?) throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let file = try files.add(Papers.denseForm(count, from: first, among: all), named: "Application.pdf")
    let hand = Hand(engines: .dense(DenseForm(count, from: first)))
    defer { hand.close() }
    guard hand.open(file) else { return print("\(name): it didn't open") }
    let model = hand.model
    let pages = model.packet.pages
    hand.desk.reveal(pages[first].id, nil, isGentle: false)
    model.choose(.fill)
    hand.wait(120) { pages[first..<first + count].allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    hand.waitUntilSharp()
    hand.settle(0.5)
    print("\(name), \(pages.reduce(0) { $0 + model.blanks(on: $1.id).count }) blanks")
    let far = megabytes()

    // What going to the next blank costs by itself, with Tab, which never brings the paper close.
    var plain: [Double] = []
    for _ in 0..<10 {
      plain.append(time { send("\t", code: 48, hand) })
      hand.settle(0.5)
    }
    send("\u{1B}", code: 53, hand)
    hand.desk.reveal(pages[first].id, nil, isGentle: false)
    hand.waitUntilSharp()
    hand.settle(0.3)

    var presses: [Double] = []
    var sharp: [Double] = []
    var letters: [Double] = []
    var held = 0.0
    // The frames from a press until the paper has come to rest, without those in which a letter was typed: they are
    // counted by themselves. It goes on until the page is sharp and the letters are typed.
    func fly(_ key: String, _ code: UInt16, typing word: String) -> [Double] {
      let press = time { send(key, code: code, hand) }
      presses.append(press)
      var (times, after) = ([Double](), [Double]())
      var left = Array(word)
      var next = Date()
      var typed = Date()
      var landed: Date?
      var sharpAt: Date?
      while times.count + after.count < 300 {
        var hasLetter = false
        let took = time {
          autoreleasepool {
            if !left.isEmpty, Date().timeIntervalSince(typed) >= 0.06 {
              send(String(left.removeFirst()), hand)
              (typed, hasLetter) = (Date(), true)
            }
            passOnce(hand)
          }
        }
        if landed != nil { after.append(took) } else if hasLetter { letters.append(took) } else { times.append(took) }
        if landed == nil, !hand.desk.isMoving { landed = Date() }
        // Sharp from this moment on, and not for a moment on the way.
        if !hand.desk.isSharp { sharpAt = nil } else if sharpAt == nil { sharpAt = Date() }
        if landed != nil, sharpAt != nil, left.isEmpty { break }
        next = max(next.addingTimeInterval(frame), Date())
        Thread.sleep(until: next)
      }
      if let landed, let sharpAt { sharp.append(max(sharpAt.timeIntervalSince(landed) * 1_000, 0)) }
      held = max(held, press, times.max() ?? 0, after.max() ?? 0)
      return times
    }
    func say(_ what: String, _ times: [Double]) {
      let sorted = times.sorted()
      guard !sorted.isEmpty else { return print("  \(what)".padded(38), "none") }
      print(
        "  \(what)".padded(38), "\(times.count) frames,", "late \(times.count { $0 > frame * 1_000 }),",
        "middle \(text(sorted[sorted.count / 2])),", "95% \(text(sorted[sorted.count * 95 / 100])),",
        "longest \(text(sorted[sorted.count - 1]))")
    }

    say("The way in", fly("\r", 36, typing: "Nora Ellis"))
    hand.waitUntilSharp()
    let close = megabytes()
    var between: [Double] = []
    var most = 0
    for stop in 0..<24 {
      let times = fly("\r", 36, typing: stop % 2 == 0 ? "Port" : "")
      most = max(most, times.count { $0 > frame * 1_000 })
      between += times
    }
    say("24 ways between blanks", between)
    print("  Most late frames in one of them        \(most)")
    hand.waitUntilSharp()
    let walked = megabytes()
    say("The way back", fly("\u{1B}", 53, typing: ""))
    say("Frames with a letter, on the way", letters)
    let pressed = presses.sorted()
    print(
      "  From the press to the caret            middle \(text(pressed[pressed.count / 2])),",
      "longest \(text(pressed[pressed.count - 1]))")
    print(
      "  The same with Tab, far away            middle \(text(plain.sorted()[plain.count / 2])),",
      "longest \(text(plain.max() ?? 0))")
    print(
      "  Sharp after it came to rest            middle \(text(sharp.sorted()[sharp.count / 2])),",
      "longest \(text(sharp.max() ?? 0))")
    print("  The main thread was held at most       \(text(held))")
    print("  Memory far, close, after 25 stops      \(far) MB, \(close) MB, \(walked) MB")
    let isClose = hand.desk.closeSize != nil
    print("  Back at \(Int(hand.desk.place.zoom * 100))%, \(isClose ? "but still close" : "and nobody is close")")

    // What the same costs on this form with the paper at rest, to tell the way from what is done on it.
    send("\t", code: 48, hand)
    hand.settle(0.6)
    var still: [Double] = []
    for letter in "Port Ellery" {
      still.append(
        time {
          send(String(letter), hand)
          passOnce(hand)
        })
      hand.settle(0.06)
    }
    say("A letter with the paper at rest", still)
    send("\u{1B}", code: 53, hand)
    hand.settle(0.3)
    var scrolled: [Double] = []
    var next = Date()
    for _ in 0..<120 {
      scrolled.append(
        time {
          autoreleasepool {
            hand.scroll(12)
            passOnce(hand)
          }
        })
      next = max(next.addingTimeInterval(frame), Date())
      Thread.sleep(until: next)
    }
    say("Scrolling the same form by hand", scrolled)
  }

  // MARK: Keys

  /// A key as the keyboard sends it, and the picture that follows it handed to the compositor.
  private func send(_ letters: String, code: UInt16 = 0, _ hand: Hand) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: hand.window.windowNumber, context: nil, characters: letters,
        charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)
      if let event { hand.window.sendEvent(event) }
    }
    hand.window.contentView?.layoutSubtreeIfNeeded()
    CATransaction.flush()
  }

  /// Everything that happens between two pictures on the screen, once.
  private func passOnce(_ hand: Hand) {
    for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
    hand.window.contentView?.layoutSubtreeIfNeeded()
    CATransaction.flush()
  }

  // MARK: Words

  private func time(_ work: () -> Void) -> Double {
    let start = ContinuousClock.now
    work()
    return (ContinuousClock.now - start) / .milliseconds(1)
  }

  private func text(_ milliseconds: Double) -> String {
    milliseconds.formatted(.number.precision(.fractionLength(1))) + " ms"
  }

  /// What Activity Monitor would show.
  private func megabytes() -> Int {
    var facts = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: facts) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &facts) { facts in
      facts.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Int(facts.phys_footprint / 1_000_000) : -1
  }
}

extension String {
  fileprivate func padded(_ width: Int) -> String {
    self + String(repeating: " ", count: max(width - count, 1))
  }
}
