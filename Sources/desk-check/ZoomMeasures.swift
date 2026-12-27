import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// What changing the size of the pages costs, with every way to do it and on documents that are hard. Build it with
/// `-c release`.
///
///     swift run -c release desk-check measure zoom [names of documents] [a form of one's own.pdf] [long] [dark]
///
/// A frame is everything between two pictures of the screen: what the main thread does for a report of the fingers,
/// and then what the compositor does to draw the window, at two pixels a point. At 60 frames a second there are
/// 16.7 ms for both. `long` goes on with the pinches for a while, for whoever looks where the time goes meanwhile.
@MainActor
struct ZoomMeasures {
  var paper: URL?
  var only: [String] = []
  var isLong = false
  /// Only the window that fills a large display.
  var isLarge = false
  /// On dark paper, which is a filter over each page in each picture.
  var isDark = false
  private let frame = 1.0 / 60
  private let windows = [CGSize(width: 1_440, height: 1_002), CGSize(width: 2_560, height: 1_440)]

  private struct Document {
    let name: String
    let engines: @MainActor () -> Engines
    let file: () throws -> URL
    var prepare: @MainActor (Hand) -> Void = { _ in }
  }

  func run() throws {
    // It moves, whatever this Mac is set to, and is as sharp as on a screen with two pixels a point.
    ReduceMotion.said = false
    DeskController.saidPixels = 2
    let files = try SampleFiles()
    defer { files.delete() }
    func fill(_ hand: Hand) {
      let model = hand.model
      model.choose(.fill)
      hand.wait(90) { !model.blanks(on: model.packet.pages[0].id).isEmpty }
      hand.settle(1)
    }
    var documents = [
      Document(name: "print", engines: { .samples() }) { try files.add(Papers.report(500), named: "Report.pdf") },
      Document(
        name: "form", engines: { .dense(DenseForm(12)) },
        file: { try files.add(Papers.denseForm(12), named: "Form.pdf") },
        prepare: fill),
      Document(
        name: "blank in hand", engines: { .dense(DenseForm(12)) },
        file: { try files.add(Papers.denseForm(12), named: "Form in hand.pdf") },
        prepare: { hand in
          fill(hand)
          // Going through: a blank in hand, and what is proposed for it pale in it.
          hand.press(.enter)
          hand.wait { !hand.desk.isMoving }
        }),
      Document(name: "scan", engines: { .samples() }) { try files.add(ZoomPapers.scan(10), named: "Scan.pdf") },
      Document(name: "photo", engines: { .samples() }) { try files.add(ZoomPapers.photo(), named: "Photo.pdf") },
      Document(name: "plan", engines: { .samples() }) {
        try files.add(ZoomPapers.plan(lines: 100_000), named: "Plan.pdf")
      },
      Document(
        name: "marks", engines: { .samples() }, file: { try files.add(Papers.report(20), named: "Marked.pdf") },
        prepare: { hand in
          let model = hand.model
          for page in model.packet.pages {
            for number in 0..<40 { model.add(Self.mark(number), to: page.id) }
          }
          model.select(nil)
        }),
    ]
    if let paper {
      documents.insert(Document(name: "own form", engines: { .reading() }, file: { paper }, prepare: fill), at: 3)
    }
    for document in documents where only.isEmpty || only.contains(where: { document.name.hasPrefix($0) }) {
      let file = try document.file()
      for size in windows where !isLarge || size.width > 2_000 { try measure(document, file, size) }
    }
  }

  /// Handwriting, boxes, a few words and lines that were highlighted.
  private static func mark(_ number: Int) -> Mark {
    let (x, y) = (60 + CGFloat(number % 5) * 100, 60 + CGFloat(number / 5) * 80)
    let area = CGRect(x: x, y: y, width: 80, height: 30)
    switch number % 4 {
    case 0: return .pen((0..<60).map { CGPoint(x: x + CGFloat($0), y: y + 20 * sin(CGFloat($0) / 4)) })
    case 1: return .box(area)
    case 2: return Mark(.text(TextNote("Ask about this before signing", topLeft: area.origin, width: 80)))
    default: return .highlighter([area.origin, CGPoint(x: area.maxX, y: area.minY)])
    }
  }

  // MARK: One document in one window

  private func measure(_ document: Document, _ file: URL, _ size: CGSize) throws {
    let hand = Hand(engines: document.engines(), size: size)
    defer { hand.close() }
    guard hand.open(file) else { return print("\(document.name): it didn't open") }
    if isDark { hand.choose("Dark Paper") }
    document.prepare(hand)
    hand.waitUntilSharp()
    hand.settle(0.5)
    let desk = hand.desk
    let real = hand.window.contentView?.bounds.size ?? .zero
    print(
      "\(document.name), \(Int(real.width)) by \(Int(real.height)) at two pixels a point,",
      "\(desk.pagesOnDesk) pages on the desk, \(Int(desk.place.zoom * 100))%, \(megabytes()) MB")
    let compositor = try Compositor(hand.window, scale: 2)
    defer { compositor.giveBack() }
    // What a picture of the window costs while nothing moves, and what of that the shadows of the pages are.
    func still() -> Double { (0..<7).map { _ in compositor.draw() }.sorted()[3] }
    let (with, _) = (still(), desk.hideShadows(true))
    let without = still()
    desk.hideShadows(false)
    print("  a picture at rest".padded(34), "\(text(with)), without the shadows of the pages \(text(without))")

    var place: CGPoint {
      CGPoint(
        x: desk.place.left + desk.place.paperMiddle, y: hand.underBar + desk.scrollView.contentView.bounds.height / 2)
    }
    func begin() {
      desk.show(.window)
      hand.wait { !desk.isMoving }
      hand.waitUntilSharp()
      hand.settle(0.3)
    }
    func pinch(_ name: String, events: Int, by amount: CGFloat, wander: CGFloat = 0) {
      let start = place
      row(name, hand, compositor, frames: events + 2) { number in
        let here = CGPoint(x: start.x + wander * CGFloat(number), y: start.y + wander * 0.6 * CGFloat(number))
        switch number {
        case 0: hand.magnify(.began, at: here)
        case events + 1: hand.magnify(.ended, at: here)
        default: hand.magnify(.changed, by: amount, at: here)
        }
      }
    }
    let rounds = isLong ? 12 : 1
    for _ in 0..<rounds {
      begin()
      pinch("pinch in, slowly", events: 60, by: 0.0116)
      pinch("pinch out, slowly", events: 60, by: -0.0115)
      pinch("pinch in, quickly", events: 15, by: 0.0473)
      pinch("pinch out, quickly", events: 15, by: -0.0452)
      pinch("pinch in, fingers wandering", events: 60, by: 0.0116, wander: 1.5)
      pinch("pinch out, fingers wandering", events: 60, by: -0.0115, wander: -1.5)
    }
    guard !isLong else { return }
    begin()
    row("Command and the wheel, 6 in, 6 out", hand, compositor, frames: 72) { number in
      if number % 6 == 0 { hand.wheel(number < 36 ? -1 : 1, flags: .command, at: place) }
    }
    begin()
    row("Command and two fingers, in and out", hand, compositor, frames: 70) { number in
      hand.scroll(number < 35 ? -2 : 2, flags: .command, at: place)
    }
    begin()
    row("plus four times, minus four times", hand, compositor, frames: 80) { number in
      if number % 5 == 0, number < 20 { desk.show(.larger) }
      if number % 5 == 0, (40..<60).contains(number) { desk.show(.smaller) }
    }
    begin()
    let far = desk.place.zoom
    row("the number dragged, up and down", hand, compositor, frames: 61) { number in
      if number == 60 { return desk.letGoOfNumber() }
      desk.dragNumber(to: far * pow(2, 1 - abs(Double(number) - 30) / 30))
    }
    begin()
    row("double tap, twice", hand, compositor, frames: 80) { number in
      if number % 40 == 0 { hand.doubleTap(at: place) }
    }
    begin()
    print("  memory afterwards".padded(34), "\(megabytes()) MB")
  }

  /// What the frames of one gesture took: the main thread, the compositor, and both together.
  private struct Frames {
    var main: [Double] = []
    var drawing: [Double] = []
    var both: [Double] = []
    var next = Date()
  }

  /// One frame: what the hand does, everything that follows from it, and a picture of the window.
  private func pass(_ frames: inout Frames, _ hand: Hand, _ compositor: Compositor, _ work: () -> Void) {
    let start = ContinuousClock.now
    autoreleasepool {
      work()
      passOnce(hand)
    }
    let took = (ContinuousClock.now - start) / .milliseconds(1)
    let drew = compositor.draw()
    frames.main.append(took)
    frames.drawing.append(drew)
    frames.both.append(took + drew)
    frames.next = max(frames.next.addingTimeInterval(frame), Date())
    Thread.sleep(until: frames.next)
  }

  /// One gesture: a report of the hand for each frame, and then until the paper has come to rest and is sharp.
  private func row(
    _ name: String, _ hand: Hand, _ compositor: Compositor, frames count: Int, _ event: (Int) -> Void
  ) {
    var frames = Frames()
    for number in 0..<count { pass(&frames, hand, compositor) { event(number) } }
    let during = frames.main.count
    // The hand rests. Sharp from some moment on, and not for a moment on the way.
    var (rested, sharpAt): (Date?, Date?) = (nil, nil)
    while frames.main.count - during < 240 {
      pass(&frames, hand, compositor) {}
      if rested == nil, !hand.desk.isMoving { rested = Date() }
      if !hand.desk.isSharp { sharpAt = nil } else if sharpAt == nil { sharpAt = Date() }
      if let rested, let sharpAt, Date().timeIntervalSince(max(rested, sharpAt)) > 0.12 { break }
    }
    guard !isLong else { return }
    let sharp = rested.flatMap { rested in sharpAt.map { max($0.timeIntervalSince(rested) * 1_000, 0) } }
    func said(_ times: [Double]) -> String {
      let sorted = times.sorted()
      return
        "\(text(sorted[sorted.count / 2])) \(text(sorted[sorted.count * 95 / 100])) \(text(sorted[sorted.count - 1]))"
    }
    let (main, drawing, both) = (frames.main, frames.drawing, frames.both)
    let hands = Array(main[..<during])
    print(
      "  \(name)".padded(38), "main \(said(hands)),", "over 4 ms \(hands.count { $0 > 4 }),",
      "drawing \(said(Array(drawing[..<during]))),",
      "late \(both[..<during].count { $0 > frame * 1_000 }) of \(during),",
      "left out \(both[..<during].reduce(0) { $0 + Int($1 / (frame * 1_000)) }),",
      "after it: longest \(text(both[during...].max() ?? 0)),", "sharp after \(sharp.map(text) ?? "never")")
  }

  /// Everything that happens between two pictures on the screen, once.
  private func passOnce(_ hand: Hand) {
    for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
    hand.window.contentView?.layoutSubtreeIfNeeded()
    CATransaction.flush()
  }

  // MARK: Words

  private func text(_ milliseconds: Double) -> String {
    milliseconds.formatted(.number.precision(.fractionLength(1)))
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
