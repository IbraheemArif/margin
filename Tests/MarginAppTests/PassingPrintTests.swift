import AppKit
import DeskKit
import Foundation
import IOSurface
import MarginUI
import TestSupport
import Testing

@testable import MarginApp
@testable import MarginCore

/// Print that gets sharp while somebody changes the size of the pages, and not once they have stopped.
extension WindowTests {
  /// The pictures of a page as they lie on each other, the topmost last.
  private struct Print {
    /// How many pixels wide all of the page is in it.
    let width: CGFloat
    /// In points of the page from its top left.
    let area: CGRect
    let surface: IOSurface
    let layer: CALayer
  }

  private func prints(on layer: PageLayer) -> [Print] {
    func all(_ part: CALayer) -> [Print] {
      if let surface = part.contents as? IOSurface {
        let width = CGFloat(surface.width) / part.frame.width * layer.size.width
        return [Print(width: width, area: part.frame, surface: surface, layer: part)]
      }
      let parts = (part.sublayers ?? []).enumerated().sorted {
        ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset)
      }
      // Marks have pictures as well, and they don't belong to the print.
      return part is StillGroup ? [] : parts.flatMap { all($0.element) }
    }
    return all(layer.paper)
  }

  /// Everything that needs a page and no window.
  @MainActor
  private struct Alone {
    let page: Page
    let layer: PageLayer
    let painter = PagePainter()

    /// How the page lies at a size, for a screen with two pixels a point.
    func sheet(_ zoom: CGFloat) -> DeskLayout.Sheet {
      DeskLayout(pages: [(page.id, page.size)], zoom: zoom, viewport: CGSize(width: 1_440, height: 900)).sheets[0]
    }

    func width(_ zoom: CGFloat) -> CGFloat { (sheet(zoom).frame.width * 2).rounded() }

    var whole: CGRect { CGRect(origin: .zero, size: page.size) }

    func follow(_ zoom: CGFloat, _ visible: CGRect? = nil) {
      layer.follow(page, sheet(zoom), pixels: 2, visible: visible ?? whole)
    }

    func rest(_ zoom: CGFloat, _ visible: CGRect? = nil) {
      layer.sharpen(
        for: sheet(zoom), pixels: 2, visible: visible ?? whole, ahead: visible ?? whole, isUrgent: true)
    }

    init(_ page: Page) {
      self.page = page
      layer = PageLayer(page, painter: painter)
      layer.place(sheet(1))
    }

    /// Lets the main thread go on until something is so.
    func wait(_ isDone: () -> Bool) -> Bool {
      let end = Date().addingTimeInterval(20)
      while !isDone() {
        guard Date() < end else { return false }
        CFRunLoopRunInMode(.defaultMode, 0.001, true)
      }
      return true
    }
  }

  private func alone(_ data: Data, _ change: (inout Page) -> Void = { _ in }) throws -> Alone {
    let source = try SourceFile(contents: data, from: URL(filePath: "/made up.pdf"))
    var page = source.pages[0]
    change(&page)
    return Alone(page)
  }

  /// A page that takes a while to draw: very many thin lines.
  private func slow(_ lines: Int = 60_000) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    context.beginPDFPage(nil)
    context.setLineWidth(0.3)
    for number in 0..<lines {
      let (x, y) = (CGFloat(number * 37 % 560) + 20, CGFloat(number * 91 % 740) + 20)
      context.move(to: CGPoint(x: x, y: y))
      context.addLine(to: CGPoint(x: x + 9, y: y + CGFloat(number % 7)))
      if number % 100 == 99 { context.strokePath() }
    }
    context.strokePath()
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  @Test("A picture that was asked for is shown although the size has gone on, and the last one is exact by itself")
  func pictureOfASizeBefore() async throws {
    try await Desk.onRunLoop {
      let one = try alone(slow())
      one.rest(1)
      #expect(one.wait { one.layer.isSharp })
      var seen: [CGFloat] = []
      @MainActor func look() {
        if let width = prints(on: one.layer).last?.width, width != seen.last { seen.append(width) }
      }
      // The fingers are far further when the first picture is done.
      one.follow(1.2)
      one.follow(1.3)
      one.follow(1.4)
      #expect(
        one.wait {
          look()
          return seen.last == one.width(1.4)
        }, "\(seen)")
      #expect(seen.contains(one.width(1.2)), "the first one was worth being seen: \(seen)")
      #expect(!seen.contains(one.width(1.3)), "one after the other, and always for the size there is then: \(seen)")
      #expect(one.layer.isSharp)
      // Nothing is asked for any more, and only what is seen is kept beside what the page had before.
      #expect(one.wait { prints(on: one.layer).count == 2 })
    }
  }

  @Test("The picture that was drawn on the way is the one that the page has at rest, and nothing is drawn twice")
  func samePictureAtRest() async throws {
    try await Desk.onRunLoop {
      let one = try alone(Papers.report(1))
      one.rest(1)
      #expect(one.wait { one.layer.isSharp })
      one.follow(1.37)
      #expect(one.wait { one.layer.isSharp && prints(on: one.layer).last?.width == one.width(1.37) })
      let last = try #require(prints(on: one.layer).last)
      one.layer.place(one.sheet(1.37))
      one.rest(1.37)
      one.painter.finish()
      #expect(one.wait { prints(on: one.layer).count == 1 })
      let after = prints(on: one.layer)
      #expect(after.count == 1 && after[0].surface === last.surface && one.layer.isSharp)
    }
  }

  @Test("Laid out, a page has exactly as many pixels as it was drawn with while the fingers led it, at any size")
  func sameGrid() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      for (number, amount) in [0.0137, 0.021, -0.0173, 0.0091, -0.0112, 0.0233].enumerated() {
        let place = hand.onPage(0, 200 + CGFloat(number) * 20, 300)
        hand.magnify(.began, at: place)
        for _ in 0..<7 { hand.magnify(.changed, by: amount, at: place) }
        #expect(hand.wait { controller.showsNewest })
        let lead = try #require(controller.lead)
        let onTheWay = lead.next.sheets.map { TileGrid($0, pixels: controller.pixels) }
        hand.magnify(.ended, at: place)
        #expect(hand.wait { !controller.leads })
        let atRest = controller.currentLayout.sheets.map { TileGrid($0, pixels: controller.pixels) }
        #expect(atRest == onTheWay)
      }
    }
  }

  @Test("Print that was sharp in one place doesn't get blurred again if the size goes on before the rest has come")
  func squaresThatCameStay() async throws {
    try await Desk.onRunLoop {
      let one = try alone(slow())
      // So large that each picture is only a square of the page.
      one.rest(3)
      #expect(one.wait { one.layer.isSharp })
      let before = Set(prints(on: one.layer).map { ObjectIdentifier($0.surface) })
      one.rest(3.4)
      @MainActor func came() -> [Print] {
        prints(on: one.layer).filter { !before.contains(ObjectIdentifier($0.surface)) }
      }
      #expect(one.wait { !came().isEmpty })
      let sharp = came()
      try #require(!one.layer.isSharp, "some of the squares are there, and not all of them")
      one.rest(3.8)
      let kept = Set(prints(on: one.layer).map { ObjectIdentifier($0.surface) })
      #expect(sharp.allSatisfy { kept.contains(ObjectIdentifier($0.surface)) }, "what was sharp stays")
      #expect(one.wait { one.layer.isSharp })
      #expect(prints(on: one.layer).allSatisfy { abs($0.width - one.width(3.8)) < 1 }, "and goes once all is there")
    }
  }

  @Test("Of a large page one picture of what is seen is drawn, and the squares come under it without being seen")
  func onlyWhatIsSeen() async throws {
    try await Desk.onRunLoop {
      let one = try alone(Papers.report(1))
      let visible = CGRect(x: 100, y: 200, width: 300, height: 220)
      one.rest(2.5, visible)
      #expect(one.wait { one.layer.isSharp })
      one.follow(3, visible)
      #expect(one.wait { one.layer.isSharp })
      let last = try #require(prints(on: one.layer).last)
      #expect(last.area.contains(visible) && last.area.width < 330 && last.area.height < 250, "\(last.area)")
      one.layer.place(one.sheet(3))
      one.rest(3, visible)
      #expect(one.layer.isSharp, "it is sharp at once")
      #expect(one.wait { !prints(on: one.layer).contains { $0.surface === last.surface } })
      #expect(one.layer.isSharp && prints(on: one.layer).allSatisfy { abs($0.width - one.width(3)) < 1 })
    }
  }

  @Test("While a page gets smaller its finer picture stays, until half of its pixels would be left out")
  func finerStays() async throws {
    try await Desk.onRunLoop {
      let one = try alone(Papers.report(1))
      one.rest(1.6)
      #expect(one.wait { one.layer.isSharp })
      let fine = try #require(prints(on: one.layer).last)
      for zoom in [1.5, 1.3, 1.1, 0.9] {
        one.follow(zoom)
        one.painter.finish()
        CFRunLoopRunInMode(.defaultMode, 0.001, false)
        #expect(prints(on: one.layer).last?.surface === fine.surface, "\(zoom)")
      }
      one.follow(0.7)
      #expect(one.wait { prints(on: one.layer).last?.width == one.width(0.7) })
      // It stands still a little under its size: the exact picture comes by itself.
      one.follow(0.6)
      #expect(one.wait { prints(on: one.layer).last?.width == one.width(0.6) })
    }
  }

  @Test("Marks get sharp together with the print, and not by themselves")
  func marksWithThePrint() async throws {
    try await Desk.onRunLoop {
      let one = try alone(slow()) { page in
        page.everyMark = [
          .box(CGRect(x: 100, y: 100, width: 200, height: 90)), .pen([CGPoint(x: 60, y: 60), CGPoint(x: 90, y: 300)]),
        ]
      }
      one.rest(1)
      one.layer.showMarks(of: one.page, pixels: 2, visible: one.whole, moves: false)
      #expect(one.wait { one.layer.isSharp })
      @MainActor func pictures() -> [ObjectIdentifier] {
        let content = one.layer.paper.sublayers?.first?.sublayers ?? []
        return content.compactMap { $0 as? StillGroup }.flatMap { $0.sublayers ?? [] }
          .compactMap { $0.contents.map { ObjectIdentifier($0 as AnyObject) } }
      }
      let (print, marks) = (try #require(prints(on: one.layer).last), pictures())
      #expect(marks.count == 2)
      one.follow(1.5)
      #expect(pictures() == marks, "nothing is drawn on the main thread")
      #expect(one.wait { pictures() != marks })
      #expect(prints(on: one.layer).last?.surface !== print.surface, "the print has come in the same moment")
      #expect(Set(pictures()).isDisjoint(with: marks), "and all of the marks")
    }
  }

  @Test(
    "Many marks that get sharp at once are each in their place, as large and as dark as they were, on any screen",
    arguments: [1, 2] as [CGFloat])
  func everyMarkInItsPlace(pixels: CGFloat) async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, controller, page) = (desk.hand, desk.desk, desk.pages[0].id)
      defer { DeskController.saidPixels = nil }
      DeskController.saidPixels = pixels
      // Of different heights, in rows, each with an ink of its own.
      let inks: [Mark.Ink] = [.pencil, .blue, .yellow]
      for number in 0..<40 {
        let corner = CGPoint(x: 60 + CGFloat(number % 5) * 100, y: 150 + CGFloat(number / 5) * 70)
        let area = CGRect(
          origin: corner, size: CGSize(width: 40 + CGFloat(number % 3) * 15, height: 20 + CGFloat(number % 4) * 9))
        desk.model.add(
          number % 2 == 0
            ? Mark(.box(area), ink: inks[number % 3], width: 3)
            : Mark(.highlight(Highlight([area])), ink: inks[number % 3]), to: page)
      }
      desk.model.select(nil)
      controller.setZoom(1.2)
      hand.scroll(150)
      hand.waitUntilSharp()
      let layer = try #require(controller.pageLayers[page])
      @MainActor func contents() -> [AnyObject] {
        (layer.paper.sublayers?.first?.sublayers ?? []).compactMap { $0 as? StillGroup }.flatMap { $0.sublayers ?? [] }
          .compactMap { $0.contents.map { $0 as AnyObject } }
      }
      let place = CGPoint(x: 600, y: 520)
      hand.magnify(.began, at: place)
      for _ in 0..<9 { hand.magnify(.changed, by: 0.03, at: place) }
      hand.magnify(.ended, at: place)
      hand.waitUntilSharp()
      let together = contents()
      #expect(together.count == 40 && together.allSatisfy { $0 === together[0] }, "they were drawn into one picture")
      let after = try Snapshot().picture(of: hand.window, scale: pixels)
      // The same page with its marks, drawn by nothing but Core Graphics.
      let sheet = controller.currentLayout.sheets[0]
      let whole = CGSize(width: sheet.frame.width * pixels, height: sheet.frame.height * pixels)
      let context = try #require(PagePainter.small(Int(whole.width), Int(whole.height)))
      context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
      context.fill(CGRect(origin: .zero, size: whole))
      context.scaleBy(x: whole.width / desk.pages[0].size.width, y: whole.height / desk.pages[0].size.height)
      desk.pages[0].draw(in: context)
      let drawn = try #require(context.makeImage())
      let corner = hand.onPage(0, 0, 0)
      let (width, height) = (350 * pixels, 450 * pixels)
      let seen = CGRect(x: pixels * place.x - width / 2, y: pixels * place.y - height / 2, width: width, height: height)
      let same = seen.offsetBy(dx: -(pixels * corner.x).rounded(), dy: -(pixels * corner.y).rounded())
      let off = zip(after.pixels(in: seen), drawn.pixels(in: same)).map { abs(Int($0) - Int($1)) }
      let share = Double(off.count { $0 > 40 }) / Double(max(off.count, 1))
      #expect(off.count == Int(width * height) * 4 && share < 0.002, "\(share) of what is seen is another colour")
    }
  }

  @Test("Pages that come into sight while the size changes get their print and their marks before the fingers let go")
  func pagesIntoSight() async throws {
    try await Desk.report(6) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      controller.setZoom(2)
      hand.waitUntilSharp()
      for page in desk.pages { desk.model.add(.box(CGRect(x: 80, y: 400, width: 200, height: 90)), to: page.id) }
      let before = Set(controller.pageLayers.keys)
      let place = CGPoint(x: 500, y: 450)
      hand.magnify(.began, at: place)
      var new: PageLayer?
      for _ in 0..<60 where new == nil {
        hand.magnify(.changed, by: -0.03, at: place)
        // The next picture of the screen.
        CFRunLoopRunInMode(.defaultMode, 0.008, false)
        new = controller.pageLayers.values.first { !before.contains($0.id) && !prints(on: $0).isEmpty }
      }
      let layer = try #require(new, "no page came into sight")
      #expect(controller.lead != nil, "the fingers are still down")
      let marks = layer.paper.sublayers?.first?.sublayers?.compactMap { $0 as? StillGroup }.flatMap {
        $0.sublayers ?? []
      }
      #expect(marks?.contains { $0.contents != nil } == true)
      hand.magnify(.ended, at: place)
      hand.waitUntilSharp()
      #expect(controller.isSharp)
    }
  }

  @Test(
    "If the fingers let go before the print is there, it comes softly over the old one, and at once with Reduce Motion",
    arguments: Movement.allCases)
  func comesSoftly(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      controller.setZoom(1)
      hand.waitUntilSharp()
      let layer = try #require(controller.pageLayers[desk.pages[0].id])
      let place = hand.onPage(0, 300, 300)
      // All of it before anything can be drawn.
      controller.painter.isHeld = true
      hand.magnify(.began, at: place)
      for _ in 0..<12 { hand.magnify(.changed, by: 0.04, at: place) }
      hand.magnify(.ended, at: place)
      #expect(hand.wait { !controller.leads })
      controller.painter.isHeld = false
      let exact = (controller.currentLayout.sheets[0].frame.width * controller.pixels).rounded()
      var fades = false
      #expect(
        hand.wait {
          fades = fades || prints(on: layer).contains { $0.width == exact && $0.layer.animation(forKey: "fade") != nil }
          return prints(on: layer).map(\.width) == [exact]
        })
      #expect(fades == (movement == .moves))
      #expect(controller.isSharp && prints(on: layer).last?.layer.animation(forKey: "fade") == nil)
    }
  }

  @Test("A scan is never drawn with more pixels than it has while its size changes, and with all of them at rest")
  func scanOnTheWay() async throws {
    try await Desk.onRunLoop {
      let one = try alone(try Self.scanned(width: 1_224))
      let visible = CGRect(x: 100, y: 200, width: 300, height: 220)
      one.rest(0.8, visible)
      #expect(one.wait { one.layer.isSharp })
      var seen: Set<CGFloat> = []
      for step in 1...30 {
        one.follow(0.8 + CGFloat(step) * 0.05, visible)
        one.painter.finish()
        CFRunLoopRunInMode(.defaultMode, 0.001, true)
        if let width = prints(on: one.layer).last?.width { seen.insert(width.rounded()) }
      }
      // Until the first one is there, the page has the picture of before.
      seen.remove(one.width(0.8).rounded())
      #expect(seen == [1_224], "one picture with all of its dots is enough for the whole way: \(seen)")
      one.layer.place(one.sheet(2.3))
      one.rest(2.3, visible)
      #expect(one.wait { prints(on: one.layer).allSatisfy { abs($0.width - one.width(2.3)) < 2 } })
    }
  }

  @Test(
    "What is seen when the fingers let go is what was seen before, to the pixel, also on dark paper",
    arguments: [false, true])
  func sameToThePixel(isDark: Bool) async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      defer { DarkPaper.isOn = false }
      DarkPaper.isOn = isDark
      controller.showPaper()
      controller.setZoom(1.1)
      hand.scroll(200)
      hand.waitUntilSharp()
      for amount in [0.0137, 0.0391, -0.0372, 0.0173, 0.0351] {
        let place = hand.onPage(0, 300, 420)
        hand.magnify(.began, at: place)
        for _ in 0..<7 { hand.magnify(.changed, by: amount, at: place) }
        #expect(hand.wait { controller.showsNewest && controller.isSharp })
        // Print that is much sharper comes in softly.
        hand.settle(0.15)
        let before = try Snapshot().picture(of: hand.window, scale: 2)
        #expect(controller.lead != nil, "fingers that rest haven't let go")
        hand.magnify(.ended, at: place)
        #expect(hand.wait { !controller.leads })
        hand.waitUntilSharp()
        let after = try Snapshot().picture(of: hand.window, scale: 2)
        // Print on the paper, and no note of the margin beside it.
        let part = CGRect(x: 2 * place.x - 300, y: 2 * place.y - 500, width: 600, height: 1_000)
        let most = zip(before.pixels(in: part), after.pixels(in: part)).map { abs(Int($0) - Int($1)) }.max() ?? 255
        #expect(most <= 2, "\(amount): \(most)")
      }
    }
  }

  @Test(
    "Where the squares of a large page meet no line is seen, also at sizes at which they don't end on whole pixels",
    arguments: [1, 2] as [CGFloat])
  func noLinesBetweenSquares(pixels: CGFloat) async throws {
    // Black lines from the top to the foot, so narrow that they are grey in the small picture under the squares.
    let file = try CoverDesk.drawn([
      { page in for x in stride(from: 40, to: 570, by: 8) { page.fill(CGRect(x: x, y: 40, width: 4, height: 710)) } }
    ])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Lines.pdf")))
      let controller = desk.desk
      defer { DeskController.saidPixels = nil }
      DeskController.saidPixels = pixels
      // As many pixels on either screen, enough for the page to be drawn in squares. Each is 1,024 wide, and here four of
      // them meet. That is brought to the middle of the window.
      controller.setZoom(6 / pixels)
      #expect(abs(controller.place.zoom * pixels - 6) < 0.01)
      let corner: CGFloat = 1_024 / 3
      hand.scroll(hand.onPage(0, corner, corner).y - 560)
      hand.waitUntilSharp()
      let layer = try #require(controller.pageLayers[desk.pages[0].id])
      #expect(hand.wait { prints(on: layer).count >= 4 })
      let place = hand.onPage(0, corner, corner)
      try #require(abs(place.y - 560) < 60)
      hand.magnify(.began, at: place)
      for _ in 0..<3 {
        // Smaller, so that the squares stay what is seen.
        hand.magnify(.changed, by: -0.0137, at: place)
        let picture = try Snapshot().picture(of: hand.window, scale: 2)
        let seen = CGRect(x: 2 * place.x - 200, y: 2 * place.y - 200, width: 400, height: 400)
        let pixels = picture.pixels(in: seen)
        try #require(pixels.count == 400 * 400 * 4)
        // Down the middle of each line it is black everywhere.
        let columns = (0..<400).map { x in (0..<400).map { y in pixels[(y * 400 + x) * 4 + 1] }.sorted() }
        let black = columns.filter { $0[200] < 8 }
        #expect(black.count > 60)
        #expect(black.allSatisfy { $0[399] < 24 }, "\(black.compactMap(\.last).max() ?? 0)")
      }
      hand.magnify(.ended, at: place)
    }
  }

  @Test("Following the fingers costs next to nothing while there is nothing to draw")
  func followingIsCheap() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      controller.setZoom(2)
      hand.waitUntilSharp()
      let place = hand.onPage(0, 300, 300)
      hand.magnify(.began, at: place)
      hand.magnify(.changed, by: 0.01, at: place)
      #expect(hand.wait { controller.isSharp })
      if controller.lead == nil { hand.magnify(.changed, by: 0.001, at: place) }
      let took = Pace.work { for _ in 0..<1_000 { controller.followPrint() } }
      #expect(took < Pace.limit(.milliseconds(100)), "\(took) for 1,000 times")
      hand.magnify(.ended, at: place)
    }
  }

  /// A page that is one picture.
  private static func scanned(width: Int) throws -> Data {
    let height = width * 792 / 612
    let bitmap = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue))
    bitmap.setFillColor(gray: 0.9, alpha: 1)
    bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
    bitmap.setFillColor(gray: 0.1, alpha: 1)
    for row in 0..<60 { bitmap.fill(CGRect(x: 90, y: 60 + row * height / 66, width: width - 180, height: 3)) }
    let picture = try #require(bitmap.makeImage())
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
    context.beginPDFPage(nil)
    context.draw(picture, in: box)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  @Test("What is blacked out is black all over in the first picture at a smaller size")
  func blackIsWholeAtOnce() async throws {
    try await Desk.onRunLoop {
      let area = CGRect(x: 60, y: 380, width: 480, height: 40)
      let one = try alone(Papers.report(1)) { $0.everyMark = [.blackout(area)] }
      // From very close: more pixels than one picture of a mark has, so only a part of it is drawn.
      one.layer.showMarks(
        of: one.page, pixels: 12, visible: CGRect(x: 260, y: 350, width: 120, height: 80), moves: false)
      // A step to the whole page. Nothing else runs before this is seen.
      one.layer.showMarks(of: one.page, pixels: 4, visible: one.whole, moves: false)
      let marks = (one.layer.paper.sublayers?.first?.sublayers ?? []).compactMap { $0 as? StillGroup }
        .flatMap { $0.sublayers ?? [] }
      let black = try #require(marks.first)
      let wanted = CGRect(x: 60, y: one.page.size.height - 420, width: 480, height: 40)
      #expect(black.frame.insetBy(dx: -0.5, dy: -0.5).contains(wanted), "\(black.frame) leaves words open")
    }
  }

  @Test("What is blacked out stays black all over while the fingers go in and out again")
  func blackStaysWhole() async throws {
    try await Desk.onRunLoop {
      let area = CGRect(x: 60, y: 380, width: 480, height: 40)
      let one = try alone(Papers.report(1)) { $0.everyMark = [.blackout(area)] }
      one.rest(1.25)
      one.layer.showMarks(of: one.page, pixels: 2.5, visible: one.whole, moves: false)
      #expect(one.wait { one.layer.isSharp })
      @MainActor func black() -> CGRect {
        (one.layer.paper.sublayers?.first?.sublayers ?? []).compactMap { $0 as? StillGroup }
          .flatMap { $0.sublayers ?? [] }
          .reduce(CGRect.null) { all, mark in
            // Whatever lies in the layer of the mark counts as well.
            (mark.sublayers ?? []).reduce(all.union(mark.frame)) {
              $0.union(mark.convert($1.frame, to: mark.superlayer))
            }
          }
      }
      let wanted = CGRect(x: 60, y: one.page.size.height - 420, width: 480, height: 40).insetBy(dx: 1, dy: 1)
      #expect(black().contains(wanted))
      // Close to the middle of the line, until its print has come, and back without letting go.
      one.follow(6, CGRect(x: 260, y: 350, width: 120, height: 80))
      #expect(one.wait { one.layer.isSharp })
      #expect(black().contains(wanted), "cut to \(black())")
      one.follow(1.2)
      #expect(black().contains(wanted), "words lie open beside \(black())")
    }
  }

  @Test("What is blacked out on a page that comes into sight while the size changes is there from its first moment")
  func blackComesWithThePage() async throws {
    try await Desk.report(8) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      controller.setZoom(2)
      hand.waitUntilSharp()
      let area = CGRect(x: 60, y: 380, width: 480, height: 40)
      let height = desk.pages[0].size.height
      let wanted = CGRect(x: 60, y: height - 420, width: 480, height: 40).insetBy(dx: 1, dy: 1)
      for page in desk.pages {
        desk.model.add(.blackout(area), to: page.id)
        desk.model.add(.box(CGRect(x: 80, y: 500, width: 200, height: 90)), to: page.id)
      }
      hand.waitUntilSharp()
      var known = Set(controller.pageLayers.keys)
      let place = CGPoint(x: 500, y: 450)
      hand.magnify(.began, at: place)
      var came = 0
      for _ in 0..<60 {
        hand.magnify(.changed, by: -0.03, at: place)
        CFRunLoopRunInMode(.defaultMode, 0.008, false)
        // Before its print has come, nothing else has put it there.
        for (id, layer) in controller.pageLayers where !known.contains(id) && prints(on: layer).isEmpty {
          known.insert(id)
          came += 1
          let marks = (layer.paper.sublayers?.first?.sublayers ?? []).compactMap { $0 as? StillGroup }
            .flatMap { $0.sublayers ?? [] }
          let isCovered = marks.contains { $0.contents != nil && $0.frame.contains(wanted) }
          #expect(isCovered, "its words lie open until the print has come")
        }
      }
      #expect(controller.lead != nil && came > 2, "only \(came) pages came into sight")
      hand.magnify(.ended, at: place)
      hand.waitUntilSharp()
      let page = try #require(controller.pageLayers.values.first { $0.isSharp })
      let marks = (page.paper.sublayers?.first?.sublayers ?? []).compactMap { $0 as? StillGroup }
        .flatMap { $0.sublayers ?? [] }
      let count = marks.count { $0.contents != nil }
      #expect(count == 2, "each of them is there once")
    }
  }

  @Test("If the fingers turn round, what was sharp at the edges stays until something as sharp covers it")
  func edgesStaySharp() async throws {
    try await Desk.onRunLoop {
      let one = try alone(Papers.report(1))
      @MainActor func part(_ width: CGFloat) -> CGRect {
        CGRect(x: 300 - width / 2, y: 400 - width * 0.375, width: width, height: width * 0.75)
      }
      one.rest(2.5, part(290))
      #expect(one.wait { one.layer.isSharp })
      one.follow(3, part(240))
      #expect(one.wait { one.layer.isSharp })
      // The next picture is asked for from closer, and the fingers turn round before it is there.
      one.follow(3.6, part(200))
      let seen = part(220)
      one.follow(3.3, seen)
      var widths: [CGFloat] = []
      #expect(
        one.wait {
          // The finest picture that has all of what is seen.
          widths.append(
            prints(on: one.layer).filter { $0.area.insetBy(dx: -0.01, dy: -0.01).contains(seen) }.map(\.width).max()
              ?? 0)
          return one.layer.isSharp
        })
      #expect(widths.allSatisfy { $0 > one.width(3) - 2 }, "blurred at the edges: \(Set(widths))")
    }
  }

  @Test("Squares of the size before aren't drawn any more once the fingers have gone on")
  func noSquaresOfBefore() async throws {
    try await Desk.onRunLoop {
      let one = try alone(slow())
      // Twenty squares, and the fingers are back before they have come.
      one.rest(3)
      one.follow(3.4)
      @MainActor func squares() -> Int { prints(on: one.layer).count { abs($0.width - one.width(3)) < 1 } }
      #expect(one.wait { one.layer.isSharp })
      one.painter.finish()
      for _ in 0..<50 { CFRunLoopRunInMode(.defaultMode, 0.001, true) }
      // Those that had begun may still come, one for each thread.
      #expect(squares() <= 3, "\(squares()) squares were drawn that nobody sees")
    }
  }
}
