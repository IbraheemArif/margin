import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import QuartzCore
import Testing
import os

@testable import MarginApp

/// A walk through the blanks brings the paper close to each of them, and finds its way back.
extension WindowTests {
  private enum CloseSetting: CustomTestStringConvertible {
    case usual, small, turned, sideBySide, onePage, scan

    var testDescription: String {
      switch self {
      case .usual: "a window as usual"
      case .small: "a window of 900 by 600"
      case .turned: "a page that was turned"
      case .sideBySide: "two pages side by side"
      case .onePage: "one page at a time"
      case .scan: "a scan"
      }
    }

    var size: CGSize { self == .small ? CGSize(width: 900, height: 600) : CGSize(width: 1_280, height: 800) }
  }

  /// A dense form: 25 blanks on each page, and something to propose for the first ten of them.
  private func dense(
    _ pages: Int = 2, _ paper: CloseSetting = .usual, _ movement: Movement = .moves, late: LateWords? = nil,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop(movement) {
      let file = FileManager.default.temporaryDirectory.appending(path: "dense-\(UUID().uuidString).pdf")
      let form = Papers.denseForm(pages)
      try (paper == .scan ? Self.scanned(form) : form).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      var engines = Engines.dense(DenseForm(pages))
      if let late { engines.pages = late }
      let hand = Hand(engines: engines, size: paper.size)
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      if paper == .turned {
        model.turnPages([model.packet.pages[0].id])
        hand.wait { !hand.desk.isMoving }
      }
      if paper == .sideBySide { hand.desk.show(columns: 2) }
      if paper == .onePage { hand.desk.show(paged: true) }
      model.choose(.fill)
      #expect(hand.wait(30) { model.packet.pages.allSatisfy { model.blanks[$0.id] != nil } })
      hand.waitUntilSharp()
      try work(hand)
    }
  }

  /// The same pages as pictures, with no words in the file.
  private static func scanned(_ form: Data) throws -> Data {
    let provider = try #require(CGDataProvider(data: form as CFData))
    let printed = try #require(CGPDFDocument(provider))
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for number in 1...printed.numberOfPages {
      let bitmap = try #require(
        CGContext(
          data: nil, width: 1_224, height: 1_584, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
      bitmap.setFillColor(CGColor(gray: 1, alpha: 1))
      bitmap.fill(CGRect(x: 0, y: 0, width: 1_224, height: 1_584))
      bitmap.scaleBy(x: 2, y: 2)
      bitmap.drawPDFPage(try #require(printed.page(at: number)))
      context.beginPDFPage(nil)
      context.draw(try #require(bitmap.makeImage()), in: box)
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  /// Where a place on a page is seen at this moment, from the top left of what is seen of the desk. The place is measured
  /// from the foot of the page, as blanks are.
  private func seen(_ hand: Hand, _ page: Int, _ place: CGPoint) -> CGPoint {
    let desk = hand.desk
    let (onDesk, behind) = (desk.currentLayout.sheets[page].onDesk(place), desk.behind)
    return CGPoint(
      x: (1 + behind.scale) * onDesk.x + behind.shift.dx - desk.scrolledTo.x,
      y: (1 + behind.scale) * onDesk.y + behind.shift.dy - desk.scrolledTo.y)
  }

  /// Where that is in the window, from its top left, as the hand counts: where it is seen.
  private func inWindow(_ hand: Hand, _ page: Int, _ place: CGPoint) -> CGPoint {
    hand.onPage(page, place.x, hand.desk.currentLayout.sheets[page].size.height - place.y)
  }

  /// Whether the part of a blank that somebody writes in first is in view beside the margin: its first 200 points, or
  /// all of a line that runs up the page.
  private func startIsSeen(_ hand: Hand, _ page: Int, _ blank: CGRect) -> Bool {
    let desk = hand.desk
    let sheet = desk.currentLayout.sheets[page]
    guard blank.width >= blank.height else { return desk.isSeen(sheet.onDesk(blank)) }
    let start = CGRect(x: blank.minX, y: blank.minY, width: min(blank.width, 200), height: blank.height)
    return desk.free.insetBy(dx: -0.5, dy: -0.5).contains(sheet.onDesk(start))
  }

  /// The middle of a line of the dense form, from the foot of its page.
  private func middle(ofRow row: Int) -> CGPoint {
    let line = DenseForm.line(row)
    return CGPoint(x: line.midX, y: 792 - line.midY)
  }

  /// A key without the wait that follows it, for what has to be seen in the same moment.
  private func send(_ letters: String, code: UInt16, _ hand: Hand) {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
      let event = NSEvent.keyEvent(
        with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: hand.window.windowNumber, context: nil, characters: letters,
        charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)
      if let event { hand.window.sendEvent(event) }
    }
  }

  private func rest(_ hand: Hand) throws {
    try #require(hand.wait { !hand.desk.isMoving })
  }

  /// How the paper lies, to compare it with where it comes back to.
  private struct Lying: Equatable {
    let origin: CGPoint
    let zoom: Double
    let rule: ZoomRule
    let stands: Bool

    @MainActor init(_ desk: DeskController) {
      (origin, zoom, rule, stands) = (desk.scrolledTo, desk.place.zoom, desk.rule, desk.place.marginStands)
    }
  }

  // MARK: The way there

  @Test(
    "The paper comes close to the first blank, at one size for the whole walk, and letters typed on the way land in it")
  func typingOnTheWay() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      let far = desk.place.zoom
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.press(.enter)
      #expect(desk.isMoving && model.activeBlank?.blank == "row 0")
      hand.type("Ada")
      #expect(desk.isMoving && model.typedText == "Ada", "the paper is still on its way, and the letters are there")
      // The caret stands in the blank as it is laid out, which is where it will be seen.
      let first = try #require(model.activeBlank)
      let blank = try #require(model.blank(at: first))
      let caret = try #require(desk.typedCaret)
      #expect(desk.currentLayout.sheets[0].onDesk(blank.area).insetBy(dx: -4, dy: -4).contains(caret))
      hand.press(.enter)
      #expect(desk.isMoving && model.activeBlank?.blank == "row 1")
      hand.type("B")
      #expect(model.typedText == "B")
      Flight.times = 1
      try rest(hand)
      let size = try #require(desk.closeSize)
      #expect(desk.place.zoom == Double(size) && size >= CGFloat(far) * 1.4 && size <= CGFloat(far) * 2.4)
      #expect(model.packet.pages[0].marks.compactMap(\.answer?.value).contains("Ada"))
      for _ in 0..<4 {
        hand.press(.enter)
        try rest(hand)
        #expect(desk.place.zoom == Double(size), "between two blanks the paper only moves")
      }
      hand.waitUntilSharp()
      #expect(desk.isSharp)
    }
  }

  @Test("Escape in the middle of the way leads back to exactly where one was, and the size goes with the window again")
  func escapeOnTheWay() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.scroll(180)
      hand.waitUntilSharp()
      let before = Lying(desk)
      #expect(before.rule == .comfortable && before.origin.y == 180)
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.press(.enter)
      #expect(hand.wait { abs(desk.behind.scale) < 0.2 } && desk.isMoving, "it is in the middle of the way")
      hand.press(.escape)
      #expect(model.goingThrough == nil && model.activeBlank == nil)
      Flight.times = 1
      try rest(hand)
      #expect(Lying(desk) == before)
      // And from rest, after a few stops.
      hand.press(.enter)
      for _ in 0..<3 {
        hand.press(.enter)
        try rest(hand)
      }
      #expect(desk.place.zoom > before.zoom)
      hand.press(.escape)
      try rest(hand)
      #expect(Lying(desk) == before)
      hand.window.setContentSize(CGSize(width: 1_100, height: 760))
      #expect(hand.wait { desk.place.zoom != before.zoom } && desk.place.zoom == Double(desk.zoom(by: .comfortable)))
    }
  }

  @Test("At the end the paper takes back the size it had, with the last blank still in view")
  func endOfTheWalk() async throws {
    try await dense(1) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let before = Lying(desk)
      hand.press(.enter)
      // Something is proposed in ten of them, and the others are left as they are.
      for _ in 0..<25 { hand.press(.enter) }
      #expect(model.goingThrough == nil && model.packet.pages[0].marks.count == 10)
      try rest(hand)
      #expect(desk.place.zoom == before.zoom && desk.rule == before.rule && desk.closeSize == nil)
      let last = try #require(model.blanks(on: model.packet.pages[0].id).first { $0.id == "row 24" })
      #expect(desk.isSeen(desk.currentLayout.sheets[0].onDesk(last.area)))
    }
  }

  @Test("A new goal in the middle of the way goes on from where the paper is and as fast as it was")
  func newGoalOnTheWay() async throws {
    try await dense { hand in
      let desk = hand.desk
      hand.press(.enter)
      try rest(hand)
      // From the first line to the ninth, and in the middle of that on to the tenth.
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.model.goToBlank(BlankPlace(page: hand.model.packet.pages[0].id, blank: "row 8"))
      #expect(hand.wait { abs(desk.behind.shift.dy) < 120 } && desk.isMoving)
      let pace = try #require(desk.flight).pace(at: CACurrentMediaTime())
      let places = [middle(ofRow: 0), middle(ofRow: 9)]
      let start = ContinuousClock.now
      let before = places.map { seen(hand, 0, $0) }
      send("\r", code: 36, hand)
      let after = places.map { seen(hand, 0, $0) }
      let passed = (ContinuousClock.now - start) / .milliseconds(1)
      #expect(hand.model.activeBlank?.blank == "row 9")
      for (before, after) in zip(before, after) {
        // As far as it goes in that time at its speed, and no jump on top.
        let most = hypot(pace.shift.dx, pace.shift.dy) * passed / 1_000 + 2
        #expect(hypot(after.x - before.x, after.y - before.y) <= most, "\(before) \(after) in \(passed) ms")
      }
      let next = try #require(desk.flight).pace(at: CACurrentMediaTime())
      #expect(next.shift.dy * pace.shift.dy > 0 && abs(next.shift.dy) > abs(pace.shift.dy) * 0.5, "\(pace) \(next)")
      try rest(hand)
      #expect(desk.behind == Behind())
    }
  }

  @Test(
    "Whoever scrolls, presses or rests two fingers on the way home lets the paper come home, at the size it had",
    arguments: ["scroll", "press", "rest"])
  func handOnTheWayHome(_ what: String) async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      let home = Lying(desk)
      hand.press(.enter)
      hand.press(.enter)
      try rest(hand)
      #expect(desk.place.zoom > home.zoom)
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.press(.escape)
      #expect(model.goingThrough == nil && desk.isMoving)
      hand.settle(0.08)
      #expect(desk.isMoving, "it is on the way home")
      Flight.times = 1
      switch what {
      case "scroll": hand.scroll(4)
      case "press": desk.breakOff()
      default: desk.userScrolls(moves: false)
      }
      try rest(hand)
      hand.settle(0.3)
      #expect(abs(desk.place.zoom - home.zoom) < 0.005 && desk.rule == home.rule, "\(desk.place.zoom) \(desk.rule)")
    }
  }

  @Test("A scroll in the middle of the way stops the paper where it is, and from then on the size is the person's")
  func scrollOnTheWay() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      let home = Lying(desk)
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.press(.enter)
      #expect(hand.wait { abs(desk.behind.scale) < 0.25 } && desk.isMoving)
      let place = middle(ofRow: 4)
      let pace = try #require(desk.flight).pace(at: CACurrentMediaTime())
      let start = ContinuousClock.now
      let before = seen(hand, 0, place)
      let size = desk.currentLayout.zoom * (1 + desk.behind.scale)
      hand.scroll(1)
      let after = seen(hand, 0, place)
      // The paper goes on until the scroll is there. On a busy Mac that takes a moment.
      let passed = (ContinuousClock.now - start) / .seconds(1)
      let most = 12 + hypot(pace.shift.dx, pace.shift.dy) * passed
      let other = size * 0.03 + abs(pace.scale) * desk.currentLayout.zoom * passed
      #expect(hypot(after.x - before.x, after.y - before.y) < most, "\(before) \(after) in \(passed) s")
      #expect(desk.closeIsTheirs && abs(desk.currentLayout.zoom - size) < other)
      Flight.times = 1
      try rest(hand)
      let theirs = desk.place.zoom
      #expect(abs(theirs - Double(size)) < Double(other), "nothing went on to its end")
      // The next stops keep that size, and the paper only moves as far as it has to.
      for row in 1...3 {
        hand.press(.enter)
        try rest(hand)
        #expect(desk.place.zoom == theirs && model.activeBlank?.blank == "row \(row)")
      }
      // Scrolling isn't choosing a size: Escape still leads back.
      hand.press(.escape)
      try rest(hand)
      #expect(Lying(desk) == home)
    }
  }

  @Test("A pinch in the middle of the way takes over at the size that is seen")
  func pinchOnTheWay() async throws {
    try await dense { hand in
      let desk = hand.desk
      Flight.times = 6
      defer { Flight.times = 1 }
      hand.press(.enter)
      #expect(hand.wait { abs(desk.behind.scale) < 0.25 } && desk.isMoving)
      let size = desk.currentLayout.zoom * (1 + desk.behind.scale)
      let place = seen(hand, 0, middle(ofRow: 0))
      Flight.times = 1
      hand.pinch(by: 1.1, at: inWindow(hand, 0, middle(ofRow: 0)))
      try rest(hand)
      #expect(desk.closeIsTheirs && abs(desk.place.zoom - Double(size) * 1.1) < Double(size) * 0.06)
      let after = seen(hand, 0, middle(ofRow: 0))
      #expect(hypot(after.x - place.x, after.y - place.y) < 24, "the paper under the fingers stayed: \(place) \(after)")
      // A size that somebody chose is theirs when the walk ends as well.
      let theirs = Lying(desk)
      hand.press(.escape)
      try rest(hand)
      #expect(Lying(desk) == theirs && desk.closeSize == nil)
    }
  }

  @Test("A click on another blank lands where the eye sees it, close by and in the middle of the way")
  func clickWhileClose() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.press(.enter)
      try rest(hand)
      let fourth = DenseForm.line(3)
      hand.click(hand.onPage(0, fourth.midX, fourth.midY))
      #expect(model.activeBlank?.blank == "row 3" && model.goingThrough != nil)
      hand.type("x")
      #expect(model.typedText == "x")
      try rest(hand)
      // On the way to the seventh, a click where the second is seen just then.
      hand.model.goToBlank(BlankPlace(page: model.packet.pages[0].id, blank: "row 6"))
      #expect(hand.wait { abs(desk.behind.shift.dy) < 60 } && desk.isMoving)
      hand.click(inWindow(hand, 0, middle(ofRow: 1)))
      #expect(model.activeBlank?.blank == "row 1")
    }
  }

  @Test(
    "The margin stands from the beginning of the first way, lies again from the beginning of the way back, and never jumps"
  )
  func marginOnTheWay() async throws {
    try await dense { hand in
      let desk = hand.desk
      let margin = try #require(desk.scrollView.subviews.first { $0 is OverlayHost<MarginPart> })
      /// Where the margin is seen at this moment, which the window server moves.
      @MainActor func seen() -> CGFloat { margin.layer?.presentation()?.frame.minX ?? margin.frame.minX }
      #expect(!desk.place.marginStands)
      let lying = margin.frame.minX
      for (key, stands) in [(Hand.Key.enter, true), (.escape, false)] {
        let before = seen()
        hand.press(key, rest: 0)
        #expect(desk.place.marginStands == stands && desk.isMoving, "it has its form from the first moment")
        let goal = margin.frame.minX
        #expect(abs(goal - before) > 20, "it has another place: \(before) \(goal)")
        var last = seen()
        #expect(abs(last - before) < 6, "and is seen where it was: \(before) \(last)")
        while desk.isMoving {
          hand.settle(0.008)
          #expect(desk.place.marginStands == stands)
          let now = seen()
          #expect((now - last) * (goal - before) >= -0.5, "it never goes back: \(last) \(now)")
          last = now
        }
        #expect(hand.wait { abs(seen() - goal) < 0.5 })
      }
      #expect(margin.frame.minX == lying)
    }
  }

  @Test("What is seen on the way is the paper itself, a part of the way from where the desk is laid out")
  func pictureOnTheWay() async throws {
    try await dense { hand in
      let desk = hand.desk
      hand.press(.enter)
      try rest(hand)
      // A slow Mac needs a second or two for the picture, and the paper has to be under way until it is there.
      Flight.times = 15
      defer { Flight.times = 1 }
      let snapshot = try Snapshot()
      hand.model.goToBlank(BlankPlace(page: hand.model.packet.pages[0].id, blank: "row 8"))
      #expect(hand.wait { abs(desk.behind.shift.dy) < 150 } && desk.isMoving)
      let first = desk.behind.shift.dy
      let onTheWay = try snapshot.picture(of: hand.window, scale: 1)
      let last = desk.behind.shift.dy
      #expect(first > 20 && last > 5, "it comes from below: \(first) \(last)")
      desk.finishFlight()
      try rest(hand)
      hand.waitUntilSharp()
      let there = try snapshot.picture(of: hand.window, scale: 1)
      // How light the labels are, row by row of the screen. On the way they are the same ones, further down.
      let left = Int(hand.onPage(0, 74, 0).x)
      let rows = Int(hand.underBar) + 4..<Int(hand.underBar + desk.viewport.height) - 4
      func light(_ picture: CGImage) -> [Double] {
        rows.map { row in
          let pixels = picture.pixels(in: CGRect(x: left, y: row, width: 60, height: 1))
          return pixels.reduce(0) { $0 + Double($1) } / Double(max(pixels.count, 1))
        }
      }
      let (moving, resting) = (light(onTheWay), light(there))
      func difference(_ shift: Int) -> Double {
        let both = (max(shift, 0)..<min(rows.count + shift, rows.count))
        return both.reduce(0) { $0 + abs(moving[$1] - resting[$1 - shift]) } / Double(max(both.count, 1))
      }
      let shift = try #require((0...200).min { difference($0) < difference($1) })
      #expect(Double(shift) >= last - 4 && Double(shift) <= first + 4, "\(shift) between \(last) and \(first)")
      #expect(difference(shift) < difference(0) / 2, "\(difference(shift)) against \(difference(0))")
    }
  }

  @Test("Use all the rest, pressed from close by, writes out the rest as before and leaves the paper as it was")
  func useTheRestFromCloseBy() async throws {
    try await dense(1) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let before = Lying(desk)
      hand.press(.enter)
      hand.press(.enter)
      try rest(hand)
      #expect(desk.place.zoom > before.zoom)
      model.take(.useTheRest)
      #expect(desk.closeSize == nil && model.isWalking)
      #expect(hand.wait(60) { !model.isWalking && desk.closeUp == nil })
      try rest(hand)
      #expect(model.packet.pages[0].marks.count == 10)
      #expect(desk.place.zoom == before.zoom && desk.rule == before.rule && !desk.place.marginStands)
    }
  }

  // MARK: Where it stops

  @Test(
    "The paper comes at least 1.4 times closer, with the start of the label and the first 200 points of the blank in view",
    arguments: [CloseSetting.usual, .small])
  private func sizeOfTheWalk(paper: CloseSetting) async throws {
    try await dense(2, paper) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let far = desk.place.zoom
      hand.press(.enter)
      try rest(hand)
      #expect(
        desk.place.zoom >= far * 1.4 && desk.place.zoom <= far * 2.4, "\(paper): from \(far) to \(desk.place.zoom)")
      let place = try #require(model.activeBlank)
      let stop = try #require(model.closeStop(at: place))
      let (sheet, free) = (desk.currentLayout.sheets[0], desk.free)
      let printed = try #require(stop.label)
      let label = sheet.onDesk(printed)
      // The whole line has no room beside the margin, so the label begins near the left: nearer in a narrow window.
      #expect(abs(label.minX - free.minX - (paper == .small ? 32 : 48)) < 1, "\(paper): \(label) in \(free)")
      let start = CGRect(x: stop.blank.minX, y: stop.blank.minY, width: 200, height: stop.blank.height)
      // The paper is moved to a whole point of the screen.
      #expect(free.insetBy(dx: -1, dy: -1).contains(sheet.onDesk(start)), "\(paper): \(sheet.onDesk(start)) in \(free)")
    }
  }

  @Test("Whoever types further than what is in view has the caret followed, 60 points ahead, without a flight")
  func caretIsFollowed() async throws {
    try await dense(2, .small) { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.press(.enter)
      try rest(hand)
      let (size, start) = (desk.place.zoom, desk.scrolledTo)
      let inHand = try #require(model.activeBlank)
      let blank = try #require(model.blank(at: inHand))
      #expect(
        !desk.free.contains(desk.currentLayout.sheets[0].onDesk(blank.area)), "the end of the line is out of view")
      var ahead: [CGFloat] = []
      for letter in "14 Alder Lane, Apartment 3, Port Ellery PE4 7LN" {
        let before = desk.scrolledTo
        hand.type(String(letter))
        let caret = try #require(desk.typedCaret)
        #expect(desk.free.insetBy(dx: -1, dy: -1).contains(caret), "after \(model.typedText): \(caret) in \(desk.free)")
        #expect(desk.flight == nil && desk.place.zoom == size)
        if desk.scrolledTo != before { ahead.append(desk.free.maxX - caret.maxX) }
      }
      #expect(model.typedText.count == 47 && desk.scrolledTo.x > start.x + 40 && desk.scrolledTo.y == start.y)
      #expect(!ahead.isEmpty && ahead.allSatisfy { abs($0 - 60) < 3 }, "\(ahead)")
      // Back at its beginning, which is in view again by the least movement: none, if it never left.
      hand.press(.home)
      let caret = try #require(desk.typedCaret)
      #expect(desk.free.insetBy(dx: -1, dy: -1).contains(caret) && desk.flight == nil, "\(caret) in \(desk.free)")
    }
  }

  @Test("While going through, the wash of the other blanks is at half its strength, and comes back with the way back")
  func washOfTheOthers() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      let page = model.packet.pages[0].id
      let layer = try #require(desk.pageLayers[page])
      #expect(layer.wash(of: "row 0") == 1 && layer.wash(of: "row 3") == 1)
      hand.press(.enter)
      #expect(layer.wash(of: "row 0") == 1 && layer.wash(of: "row 3") == 0.5 && layer.wash(of: "row 20") == 0.5)
      hand.press(.enter)
      #expect(layer.wash(of: "row 1") == 1 && layer.wash(of: "row 3") == 0.5)
      try rest(hand)
      hand.press(.escape)
      #expect(layer.wash(of: "row 1") == 1 && layer.wash(of: "row 3") == 1 && layer.wash(of: "row 20") == 1)
    }
  }

  @Test(
    "At every stop the blank, the start of its label and its note under the head of the margin are in view, and it is sharp",
    arguments: [CloseSetting.usual, .small, .turned, .sideBySide, .onePage, .scan])
  private func everyStop(paper: CloseSetting) async throws {
    try await dense(2, paper) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let before = Lying(desk)
      hand.press(.enter)
      var size: Double?
      for stop in 0..<13 {
        try rest(hand)
        hand.waitUntilSharp()
        let place = try #require(model.activeBlank)
        let blank = try #require(model.blank(at: place))
        let page = try #require(model.packet.index(of: place.page))
        // A scan can be read a moment after its blanks are known, and then the paper goes on to the label.
        try #require(hand.wait(30) { model.texts.isRead(model.packet.pages[page]) })
        try rest(hand)
        hand.waitUntilSharp()
        let sheet = desk.currentLayout.sheets[page]
        #expect(
          startIsSeen(hand, page, blank.area), "\(paper), stop \(stop): \(sheet.onDesk(blank.area)) in \(desk.free)")
        #expect(desk.place.zoom == size ?? desk.place.zoom && desk.place.zoom >= before.zoom, "\(paper), stop \(stop)")
        size = desk.place.zoom
        if let label = model.closeStop(at: place)?.label, paper != .small, paper != .turned {
          let start = sheet.onDesk(CGRect(x: label.minX, y: label.minY, width: 8, height: label.height))
          #expect(desk.free.contains(start), "\(paper), stop \(stop): \(start) in \(desk.free)")
        }
        let note = try self.noteUnderTheHead(NoteTarget.blank(place).id, hand)
        // At the top of the document, or of a page that has the window for itself, the paper goes no further.
        let highest = max(desk.currentLayout.held(-1_000_000, on: page), 0)
        if desk.scrolledTo.y > highest + 0.5 { #expect(note.top >= note.head - 1, "\(paper), stop \(stop): \(note)") }
        #expect(note.top + note.height < desk.viewport.height, "\(paper), stop \(stop): \(note)")
        #expect(desk.isSharp, "\(paper), stop \(stop)")
        hand.press(.enter)
      }
      hand.press(.escape)
      try rest(hand)
      #expect(Lying(desk) == before)
      hand.waitUntilSharp()
      #expect(desk.isSharp)
    }
  }

  @Test(
    "If the words are read after the paper has come close, it goes on once to where the label is, unless somebody types",
    arguments: [false, true])
  func labelComesLater(isTyping: Bool) async throws {
    let late = LateWords()
    try await dense(2, late: late) { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.press(.enter)
      try rest(hand)
      let place = try #require(model.activeBlank)
      #expect(model.closeStop(at: place)?.label == nil, "nothing is read yet")
      let (before, size) = (desk.scrolledTo, desk.place.zoom)
      if isTyping { hand.type("N") }
      late.isIn.withLock { $0 = true }
      try #require(hand.wait(10) { model.texts.isRead(model.packet.pages[0]) })
      try rest(hand)
      let label = try #require(model.closeStop(at: place)?.label)
      let start = desk.currentLayout.sheets[0].onDesk(
        CGRect(x: label.minX, y: label.minY, width: 8, height: label.height))
      #expect(desk.place.zoom == size && model.activeBlank == place && model.typedText == (isTyping ? "N" : ""))
      if isTyping {
        #expect(desk.scrolledTo == before)
      } else {
        #expect(desk.free.contains(start) && desk.scrolledTo != before, "\(start) in \(desk.free)")
        #expect(startIsSeen(hand, 0, try #require(model.blank(at: place)).area))
      }
    }
  }

  @Test("The first and the last blank of a page lie as near to their place as the paper goes")
  func firstAndLastOfAPage() async throws {
    try await dense { hand in
      let (model, desk) = (hand.model, hand.desk)
      let before = Lying(desk)
      #expect(hand.wait(30) { model.packet.pages.allSatisfy(model.texts.isRead) })
      let places = model.allBlanks.map(\.place)
      let stops = model.closeStops(at: places)
      #expect(stops.count == 50 && stops.allSatisfy { $0.label != nil })
      desk.beginComingClose(to: stops)
      for index in [0, 24, 25, 49, 0] {
        desk.comeClose(to: stops[index], note: .blank(places[index]))
        try rest(hand)
        let sheet = desk.currentLayout.sheets[index / 25]
        let blank = sheet.onDesk(stops[index].blank)
        #expect(startIsSeen(hand, index / 25, stops[index].blank), "blank \(index)")
        // In the middle of a page it lies at its height. At the ends of the document the paper goes no further.
        let height = (blank.midY - desk.scrolledTo.y) / desk.viewport.height
        let atAnEnd =
          desk.scrolledTo.y < 1 || desk.scrolledTo.y > desk.currentLayout.size.height - desk.viewport.height - 1
        #expect(atAnEnd || (0.4...0.6).contains(height), "blank \(index) at \(height)")
      }
      desk.endComingClose(.whereItWas)
      try rest(hand)
      #expect(Lying(desk) == before)
    }
  }

  @Test("Further away than a window and a half the paper doesn't fly past the pages: it comes the last short way")
  func farAway() async throws {
    try await dense(6) { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.press(.enter)
      try rest(hand)
      let far = BlankPlace(page: model.packet.pages[4].id, blank: "row 12")
      model.goToBlank(far)
      let flight = try #require(desk.flight)
      #expect(flight.from.scale == 0 && abs(hypot(flight.from.shift.dx, flight.from.shift.dy) - 160) < 0.5)
      #expect(flight.from.shift.dy > 0, "it comes from below, as the pages go")
      try rest(hand)
      let blank = try #require(model.blank(at: far))
      #expect(startIsSeen(hand, 4, blank.area))
      hand.press(.escape)
      #expect(desk.flight.map { $0.from.shift.dy < 0 } == true)
      try rest(hand)
      hand.waitUntilSharp()
      #expect(desk.scrolledTo.y == 0 && desk.isSharp)
    }
  }

  @Test("With Reduce Motion nothing moves: the paper is close at once, and back at once")
  func closeWithoutMovement() async throws {
    try await dense(2, .usual, .still) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let before = Lying(desk)
      hand.press(.enter)
      #expect(!desk.isMoving && desk.closeSize.map { desk.place.zoom == Double($0) } == true)
      #expect(desk.place.zoom > before.zoom && model.activeBlank?.blank == "row 0")
      #expect(desk.view.pages.animation(forKey: "fade") != nil, "it fades in")
      hand.type("Ada")
      hand.press(.enter)
      #expect(!desk.isMoving && model.activeBlank?.blank == "row 1")
      hand.press(.escape)
      #expect(!desk.isMoving && Lying(desk) == before)
    }
  }
}

/// The arithmetic of the way: a spring without a bounce, which goes on from where it is.
@Suite struct FlightTests {
  private func behind(_ scale: CGFloat, _ x: CGFloat, _ y: CGFloat) -> Behind {
    var behind = Behind()
    (behind.scale, behind.shift, behind.scroll) = (scale, CGVector(dx: x, dy: y), -y)
    return behind
  }

  @Test("It comes nearer all the time, never goes past its goal, and is there within three quarters of a second")
  func noBounce() {
    let flight = Flight(from: behind(-0.5, 300, -800), pace: Behind(), start: 100, reach: .zero)
    var last = flight.from
    for step in 1...200 {
      let now = flight.behind(at: 100 + Double(step) / 240)
      #expect(now.scale <= 0 && now.scale >= last.scale - 1e-9)
      #expect(now.shift.dx >= 0 && now.shift.dx <= last.shift.dx + 1e-9)
      #expect(now.shift.dy <= 0 && now.shift.dy >= last.shift.dy - 1e-9)
      last = now
    }
    #expect(flight.duration < 0.75 && flight.behind(at: 100.001 + flight.duration) == Behind())
    // Nine tenths of the way are done after a third of a second.
    #expect(abs(flight.behind(at: 100.34).shift.dy) < 80)
  }

  @Test("From rest every place on the paper goes in a straight line, and the size only grows or only shrinks")
  func straightWay() {
    let flight = Flight(from: behind(-0.42, 260, -730), pace: Behind(), start: 0, reach: .zero)
    for place in [CGPoint(x: 80, y: 300), CGPoint(x: 900, y: 2_400)] {
      func seen(_ time: Double) -> CGPoint {
        let now = flight.behind(at: time)
        return CGPoint(x: (1 + now.scale) * place.x + now.shift.dx, y: (1 + now.scale) * place.y + now.shift.dy)
      }
      let (first, last) = (seen(0), place)
      let length = hypot(last.x - first.x, last.y - first.y)
      var before: CGFloat = 0
      for step in 1...60 {
        let now = seen(Double(step) / 120)
        // How far it is from the line between where it was seen and where it lies, and how far along it.
        let across = ((now.x - first.x) * (last.y - first.y) - (now.y - first.y) * (last.x - first.x)) / length
        let along = ((now.x - first.x) * (last.x - first.x) + (now.y - first.y) * (last.y - first.y)) / length
        #expect(abs(across) < 0.001 && along >= before - 0.001 && along <= length + 0.001, "\(step): \(now)")
        before = along
      }
    }
  }

  @Test("Begun again from where it is and as fast as it is, it goes on along the same way")
  func goesOn() {
    let flight = Flight(from: behind(0.8, -420, 610), pace: Behind(), start: 10, reach: .zero)
    let again = Flight(from: flight.behind(at: 10.12), pace: flight.pace(at: 10.12), start: 10.12, reach: .zero)
    for step in 0...40 {
      let time = 10.12 + Double(step) / 120
      let (first, second) = (flight.behind(at: time), again.behind(at: time))
      #expect(abs(first.scale - second.scale) < 1e-6 && abs(first.shift.dy - second.shift.dy) < 1e-3)
      #expect(abs(first.shift.dx - second.shift.dx) < 1e-3 && abs(first.scroll - second.scroll) < 1e-3)
    }
  }

  @Test("The window server is given the same way, and its last picture is where the desk is laid out")
  func pictures() {
    let flight = Flight(from: behind(-0.4, 120, 500), pace: Behind(), start: 0, reach: .zero)
    let (values, seconds) = flight.pictures()
    #expect(abs(seconds - flight.duration) < 0.02 && values.count == Int((seconds * 120).rounded()) + 1)
    #expect(CATransform3DIsIdentity(values[values.count - 1].caTransform3DValue))
    let tenth = values[12].caTransform3DValue
    let now = flight.behind(at: 0.1)
    #expect(abs(tenth.m11 - (1 + now.scale)) < 1e-6 && abs(tenth.m42 - now.shift.dy) < 1e-6)
  }
}

/// The words of the pages, as soon as they are let in.
private struct LateWords: PageReading {
  let isIn = OSAllocatedUnfairLock(initialState: false)
  private let reader = PDFKitReader()

  var canStraighten: Bool { false }
  func words(on page: Page) async throws -> [PageWord] {
    while !isIn.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
    return try await reader.words(on: page)
  }
  func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
  func name(for text: String) -> String { text }
  func isScan(_ page: Page) -> Bool { false }
  func lean(of page: Page) -> Double? { nil }
  func straightened(_ page: Page) async throws -> StraightPage? { nil }
}
