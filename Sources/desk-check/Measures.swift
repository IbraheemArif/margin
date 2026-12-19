import AppKit
import DeskKit
import MarginApp
import MarginCore

/// How quick the window is and what it needs, on this Mac. Build it with `-c release`, or the
/// numbers mean nothing.
@MainActor
struct Measures {
  private let files: SampleFiles
  private let pages = 500

  init() throws { files = try SampleFiles() }

  func run() throws {
    defer { files.delete() }
    let long = try files.add(Papers.report(pages), named: "Report.pdf")
    print("Memory of an empty window           \(emptyWindow())")
    let hand = Hand(engines: .samples())
    hand.open(long)
    print("Memory with \(pages) pages open        \(megabytes())")
    hand.wait(60) { hand.desk.finishPictures() }
    print("  and all small pictures drawn      \(megabytes())")
    measureScrolling(hand, "reading, 12 points a frame", by: 12, frames: 1200)
    measureScrolling(hand, "flicking, 90 points a frame", by: 90, frames: 1200)
    measureScrolling(hand, "flying, 900 points a frame", by: 900, frames: 400)
    print("Memory after scrolling through it   \(megabytes())")
    measureZooming(hand)
    measureInk(hand)
    measureDragging(hand)
    measureTyping()
    print("Memory at the end                   \(megabytes())")
    hand.close()
    try measureOpening(long)
  }

  private func emptyWindow() -> String {
    let hand = Hand(engines: .samples())
    hand.settle(0.5)
    defer { hand.close() }
    return megabytes()
  }

  // MARK: Opening

  private func measureOpening(_ file: URL) throws {
    let clock = ContinuousClock()
    var read: [Duration] = []
    for _ in 0..<3 { read.append(try clock.measure { _ = try SourceFile(opening: file) }) }
    print("Reading \(pages) pages                   \(middle(read))")
    var shown: [Duration] = []
    for _ in 0..<5 {
      let hand = Hand(engines: .samples())
      let start = clock.now
      hand.controller.open(file)
      hand.wait { hand.controller.desk != nil }
      while !hand.desk.isSharp { RunLoop.main.run(until: Date().addingTimeInterval(0.0005)) }
      CATransaction.flush()
      shown.append(clock.now - start)
      hand.close()
    }
    print("From opening to a sharp first page  \(middle(shown))")
  }

  // MARK: Scrolling

  /// What the main thread does for one frame: take the scroll, move everything, hand the result to
  /// the compositor, and put pictures in their place that were drawn meanwhile. At 120 frames a
  /// second there are 8.3 ms for it.
  private func measureScrolling(_ hand: Hand, _ name: String, by distance: CGFloat, frames: Int) {
    let clock = ContinuousClock()
    hand.model.desk?.reveal(hand.model.packet.pages[0].id, nil, isGentle: false)
    hand.waitUntilSharp()
    var times: [Duration] = []
    var blurred = 0
    let frame = 1.0 / 120
    var next = Date()
    for _ in 0..<frames {
      times.append(
        clock.measure {
          autoreleasepool {
            hand.scroll(distance)
            passOnce(hand)
          }
        })
      if !hand.desk.isSharp { blurred += 1 }
      next = max(next.addingTimeInterval(frame), Date())
      Thread.sleep(until: next)
    }
    let sorted = times.sorted()
    let slow = times.count { $0 > .milliseconds(8.3) }
    print(
      "Scrolling, \(name)".padded(44), "middle \(text(sorted[frames / 2]))",
      " 95% \(text(sorted[frames * 95 / 100]))", " 99% \(text(sorted[frames * 99 / 100]))",
      " worst \(text(sorted[frames - 1]))", " late \(slow) of \(frames)",
      " not yet sharp \(blurred)")
  }

  /// Everything that happens between two pictures on the screen, once.
  ///
  /// A window nobody can see isn't held back by the screen, and SwiftUI would go through an
  /// animation as often as it can. In front it goes through it once a frame, so here it does too.
  private func passOnce(_ hand: Hand) {
    for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
    hand.window.contentView?.layoutSubtreeIfNeeded()
    CATransaction.flush()
  }

  // MARK: Zooming

  private func measureZooming(_ hand: Hand) {
    let clock = ContinuousClock()
    var times: [Duration] = []
    for step in 0..<240 {
      let grows = step % 80 < 40
      times.append(
        clock.measure {
          autoreleasepool {
            hand.desk.setZoom(hand.desk.place.zoom * (grows ? 1.03 : 1 / 1.03))
            passOnce(hand)
          }
        })
      Thread.sleep(forTimeInterval: 0.004)
    }
    let sorted = times.sorted()
    print(
      "Zooming".padded(44), "middle \(text(sorted[120]))", " 95% \(text(sorted[228]))",
      " worst \(text(sorted[239]))")
    hand.desk.setZoom(4)
    let start = clock.now
    hand.wait { hand.desk.isSharp }
    print("Sharp again at 400%                 \(text(clock.now - start)) after it came to rest")
    hand.desk.setZoom(1.127)
    hand.waitUntilSharp()
  }

  // MARK: Ink

  /// From the moment the app gets a report of the pointer until the line that ends there has gone
  /// to the compositor.
  private func measureInk(_ hand: Hand) {
    let clock = ContinuousClock()
    hand.model.choose(.draw)
    let way = (0...1500).map { step in
      let t = Double(step) / 60
      return hand.onPage(
        hand.model.packet.index(of: hand.model.currentPage ?? UUID()) ?? 0,
        306 + 200 * sin(t * 0.9) * cos(t * 0.13), 396 + 250 * sin(t * 0.7))
    }
    var times: [Duration] = []
    hand.mouse(.leftMouseDown, way[0])
    for place in way.dropFirst() {
      times.append(
        clock.measure {
          autoreleasepool {
            hand.mouse(.leftMouseDragged, place)
            CATransaction.flush()
          }
        })
    }
    hand.mouse(.leftMouseUp, way[way.count - 1])
    for (name, part) in [
      ("the first 200 points", times.prefix(200)), ("points 1300 to 1500", times.suffix(200)),
    ] {
      let sorted = part.sorted()
      print(
        "Ink, \(name)".padded(44), "middle \(text(sorted[100]))", " 95% \(text(sorted[190]))",
        " worst \(text(sorted[199]))")
    }
  }

  /// Moving a mark with the pointer, in the same long document.
  private func measureDragging(_ hand: Hand) {
    let clock = ContinuousClock()
    let page = hand.model.packet.index(of: hand.model.currentPage ?? UUID()) ?? 0
    hand.model.choose(nil)
    hand.model.add(
      .box(CGRect(x: 100, y: 300, width: 200, height: 120)), to: hand.model.packet.pages[page].id)
    hand.mouse(.leftMouseDown, hand.onPage(page, 100, 450))
    var times: [Duration] = []
    for step in 0..<200 {
      times.append(
        clock.measure {
          autoreleasepool {
            hand.mouse(.leftMouseDragged, hand.onPage(page, 100 + Double(step), 450))
            passOnce(hand)
          }
        })
    }
    hand.mouse(.leftMouseUp, hand.onPage(page, 300, 450))
    let sorted = times.sorted()
    print(
      "Moving a mark".padded(44), "middle \(text(sorted[100]))", " 95% \(text(sorted[190]))",
      " worst \(text(sorted[199]))")
  }

  private func measureTyping() {
    let clock = ContinuousClock()
    let hand = Hand(engines: .samples())
    hand.open(files.form)
    hand.press(.tab)
    var times: [Duration] = []
    for letter in "Nora Ellis of 14 Alder Lane in Port Ellery" {
      times.append(
        clock.measure {
          let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: hand.window.windowNumber, context: nil, characters: String(letter),
            charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0)
          if let event { hand.window.sendEvent(event) }
          hand.window.contentView?.layoutSubtreeIfNeeded()
          CATransaction.flush()
        })
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    let sorted = times.sorted()
    print(
      "Typing a letter".padded(44), "middle \(text(sorted[sorted.count / 2]))",
      " worst \(text(sorted[sorted.count - 1]))")
    hand.close()
  }

  // MARK: Words

  private func middle(_ times: [Duration]) -> String { text(times.sorted()[times.count / 2]) }

  private func text(_ time: Duration) -> String {
    (time / .milliseconds(1)).formatted(.number.precision(.fractionLength(1))) + " ms"
  }

  /// What Activity Monitor would show.
  private func megabytes() -> String {
    var facts = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout.size(ofValue: facts) / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &facts) { facts in
      facts.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? "\(facts.phys_footprint / 1_000_000) MB" : "unknown"
  }
}

extension String {
  fileprivate func padded(_ width: Int) -> String {
    self + String(repeating: " ", count: max(width - count, 1))
  }
}
