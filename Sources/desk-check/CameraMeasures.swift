import AppKit
import DeskKit
import MarginApp
import MarginCore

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
    try measure("A form of 12 pages with 300 blanks", first: 0, among: nil)
    try measure("The same form inside 1,000 pages", first: 494, among: 1_000)
  }

  private func measure(_ name: String, first: Int, among all: Int?) throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let file = try files.add(Papers.denseForm(12, from: first, among: all), named: "Application.pdf")
    let hand = Hand(engines: .dense(DenseForm(12, from: first)))
    defer { hand.close() }
    guard hand.open(file) else { return print("\(name): it didn't open") }
    let model = hand.model
    let pages = model.packet.pages
    hand.desk.reveal(pages[first].id, nil, isGentle: false)
    model.choose(.fill)
    hand.wait(120) { pages[first..<first + 12].allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    hand.waitUntilSharp()
    hand.settle(0.5)
    print("\(name), \(pages.reduce(0) { $0 + model.blanks(on: $1.id).count }) blanks")
    let far = megabytes()

    var presses: [Double] = []
    var sharp: [Double] = []
    var held = 0.0
    func fly(_ what: String, _ key: Hand.Key, typing letters: String) -> [Double] {
      let press = time { send(key, hand) }
      presses.append(press)
      var times: [Double] = []
      var left = Array(letters)
      var next = Date()
      var typed = Date()
      var landed: Date?
      // Until the paper has come to rest and is sharp, and a few pictures more.
      while times.count < 240 {
        times.append(
          time {
            autoreleasepool {
              if !left.isEmpty, Date().timeIntervalSince(typed) >= 0.06 {
                send(String(left.removeFirst()), hand)
                typed = Date()
              }
              passOnce(hand)
            }
          })
        if landed == nil, !hand.desk.isMoving { landed = Date() }
        if let landed, hand.desk.isSharp, left.isEmpty {
          sharp.append(max(Date().timeIntervalSince(landed) * 1_000 - frame * 1_000, 0))
          break
        }
        next = max(next.addingTimeInterval(frame), Date())
        Thread.sleep(until: next)
      }
      held = max(held, press, times.max() ?? 0)
      return times
    }
    func say(_ what: String, _ times: [Double]) {
      let sorted = times.sorted()
      print(
        "  \(what)".padded(34), "\(times.count) frames,", "late \(times.count { $0 > frame * 1_000 }),",
        "middle \(text(sorted[sorted.count / 2])),", "longest \(text(sorted[sorted.count - 1]))")
    }

    say("The way in, typing", fly("in", .enter, typing: "Nora Ellis"))
    let close = megabytes()
    var between: [Double] = []
    var most = 0
    for stop in 0..<24 {
      let times = fly("between", .enter, typing: stop % 2 == 0 ? "Port" : "")
      most = max(most, times.count { $0 > frame * 1_000 })
      between += times
    }
    say("24 ways between blanks, typing", between)
    print("  Most late frames in one of them    \(most)")
    let walked = megabytes()
    say("The way back", fly("back", .escape, typing: ""))
    let pressed = presses.sorted()
    print(
      "  From the press to the caret        middle \(text(pressed[pressed.count / 2])), longest \(text(pressed[pressed.count - 1]))"
    )
    print(
      "  Sharp after it came to rest        middle \(text(sharp.sorted()[sharp.count / 2])), longest \(text(sharp.max() ?? 0))"
    )
    print("  The main thread was held at most   \(text(held))")
    print("  Memory far, close, after 25 stops  \(far) MB, \(close) MB, \(walked) MB")
    print(
      "  Back at \(hand.desk.place.zoom), where it was \(hand.desk.closeSize == nil ? "and nobody is close" : "but still close")"
    )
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

  private func send(_ key: Hand.Key, _ hand: Hand) {
    switch key {
    case .escape: send("\u{1B}", code: 53, hand)
    default: send("\r", code: 36, hand)
    }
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
