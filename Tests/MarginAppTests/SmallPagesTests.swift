import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import SwiftUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// The small pictures of pages: which of them are drawn and kept, and what they take.
@MainActor
struct SmallPagesTests {
  private static func pages(_ count: Int) throws -> [Page] {
    Packet(try SourceFile(contents: StrangeFiles.rawPages(count).data, from: URL(filePath: "/book.pdf"))).pages
  }

  /// Waits without a window until everything that was asked for is drawn.
  private static func finish(_ pictures: PagePictures...) async throws {
    for _ in 0..<2_000 where !pictures.allSatisfy(\.isComplete) { try await Task.sleep(for: .milliseconds(5)) }
    #expect(!pictures.contains { !$0.isComplete })
  }

  private static func sharp(_ pictures: PagePictures, _ pages: [Page]) -> [Int] {
    pages.indices.filter { pictures.images(of: pages[$0].id).sharp != nil }
  }

  private static func soft(_ pictures: PagePictures, _ pages: [Page]) -> [Int] {
    pages.indices.filter { pictures.images(of: pages[$0].id).soft != nil }
  }

  @Test("Only the pages in view and a few screens around them have a picture, and a tiny one stays of the others")
  func followsWhatIsSeen() async throws {
    let pages = try Self.pages(400)
    let pictures = PagePictures(budget: PictureBudget(limit: 100_000_000))
    pictures.update(pages)
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages).isEmpty, "nothing is drawn because a document opened")
    pictures.see(0..<6, in: .strip)
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages) == Array(0..<30) && Self.soft(pictures, pages).isEmpty)
    pictures.see(200..<206, in: .strip)
    #expect(Self.sharp(pictures, pages).isEmpty && Self.soft(pictures, pages) == Array(0..<30), "at once")
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages) == Array(176..<230))
    // What was scrolled past before it was drawn isn't drawn any more.
    for first in 230..<390 { pictures.see(first..<first + 6, in: .strip) }
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages) == Array(365..<400))
    #expect(Self.soft(pictures, pages).count < 230)
    // The page on the desk has one as well, wherever the strip is.
    pictures.see(100..<101, in: .desk)
    try await Self.finish(pictures)
    #expect(pictures.sheet(of: pages[100])?.width == 184 && pictures.sheet(of: pages[2])?.width == 48)
    #expect(pictures.sheet(of: pages[60]) == nil)
    pictures.show(.strip, false)
    #expect(Self.sharp(pictures, pages) == Array(84..<117))
    pictures.stop()
    #expect(pictures.bytes == (0, 0))
  }

  @Test("All windows together keep to one budget, and what is in view is always there")
  func budget() async throws {
    let pages = try Self.pages(100)
    let each = PagePainter.bytes(of: pages[0], width: 184)
    let budget = PictureBudget(limit: each * 40)
    let (one, other) = (PagePictures(budget: budget), PagePictures(budget: budget))
    one.update(pages)
    one.see(40..<46, in: .strip)
    try await Self.finish(one)
    #expect(Self.sharp(one, pages).count == 40, "as many as there is room for, the nearest ones")
    #expect(Self.sharp(one, pages) == Array(23..<63))
    other.update(pages)
    other.see(0..<10, in: .strip)
    try await Self.finish(one, other)
    #expect(one.bytes.sharp + other.bytes.sharp <= budget.limit)
    #expect(Self.sharp(one, pages).count == 18 && Self.sharp(other, pages).count == 22)
    // More is in view than there is room for.
    other.see(0..<60, in: .grid)
    try await Self.finish(one, other)
    #expect(Self.sharp(other, pages) == Array(0..<60) && Self.sharp(one, pages) == Array(40..<46))
    other.stop()
    try await Self.finish(one)
    #expect(Self.sharp(one, pages).count == 40, "a closed window gives its share back")
    one.stop()
  }

  @Test("When memory is short only what is in view stays, and it comes back afterwards")
  func shortOfMemory() async throws {
    let pages = try Self.pages(100)
    let budget = PictureBudget(limit: 100_000_000)
    let pictures = PagePictures(budget: budget)
    pictures.update(pages)
    pictures.see(40..<46, in: .strip)
    try await Self.finish(pictures)
    budget.follow(.warning)
    #expect(Self.sharp(pictures, pages) == Array(40..<46) && Self.soft(pictures, pages).count == 48)
    pictures.see(50..<56, in: .strip)
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages) == Array(50..<56), "nothing is drawn ahead")
    budget.follow(.critical)
    #expect(Self.soft(pictures, pages) == Array(50..<56) && pictures.bytes.tiny < 6 * 8_000)
    budget.follow(.normal)
    try await Self.finish(pictures)
    #expect(Self.sharp(pictures, pages) == Array(26..<80))
    pictures.stop()
  }

  @Test("A picture shows the marks as they are, and a tiny one from before a change isn't shown any more")
  func marksOnSmallPages() async throws {
    var packet = Packet(
      try SourceFile(contents: StrangeFiles.rawPages(100).data, from: URL(filePath: "/book.pdf")))
    let ids = packet.pages.map(\.id)
    let pictures = PagePictures(budget: PictureBudget(limit: 100_000_000))
    pictures.update(packet.pages)
    pictures.see(0..<6, in: .strip)
    try await Self.finish(pictures)
    let before = pictures.images(of: ids[0]).sharp
    for id in [ids[0], ids[20]] {
      try packet.add(.blackout(CGRect(x: 0, y: 0, width: 612, height: 792)), to: id)
      pictures.markSoon(try #require(packet.pages.first { $0.id == id }))
    }
    #expect(pictures.images(of: ids[0]).sharp == before, "the old one stays until the new one is there")
    try await Self.finish(pictures)
    #expect(pictures.images(of: ids[0]).sharp != before)
    pictures.see(80..<86, in: .strip)
    #expect(pictures.images(of: ids[20]).soft != nil)
    try packet.add(.box(CGRect(x: 10, y: 10, width: 50, height: 20)), to: ids[20])
    pictures.markSoon(try #require(packet.pages.first { $0.id == ids[20] }))
    #expect(pictures.images(of: ids[20]) == PageImages(), "white paper is better than what isn't so")
    let changed = try #require(packet.pages.first { $0.id == ids[20] })
    #expect(pictures.sheet(of: changed) != nil, "without its marks it still is")
    pictures.stop()
  }

  /// Pages that take a while to draw, with nothing in the middle.
  private static func plans(_ count: Int, lines: Int = 500) throws -> Packet {
    var random = SeededNumbers(seed: 7)
    let points = (0..<lines * 2).map { _ in
      CGPoint(x: CGFloat.random(in: 0..<612, using: &random), y: CGFloat.random(in: 0..<200, using: &random))
    }
    let page: (CGContext) -> Void = { context in
      context.setLineWidth(0.1)
      for start in stride(from: 0, to: points.count, by: 500) {
        context.addLines(between: Array(points[start..<start + 500]))
        context.strokePath()
      }
    }
    let data = try CoverDesk.drawn(Array(repeating: page, count: count))
    return Packet(try SourceFile(contents: data, from: URL(filePath: "/plans.pdf")))
  }

  /// Whether the middle of what is shown of a page is black. Nil if nothing sharp is shown.
  private static func isBlack(_ pictures: PagePictures, _ id: Page.ID) throws -> Bool? {
    guard let image = pictures.images(of: id).sharp else { return nil }
    let shown = try #require(ImageRenderer(content: image).cgImage)
    let middle = try #require(
      shown.cropping(to: CGRect(x: shown.width / 2, y: shown.height / 2, width: 1, height: 1)))
    var pixel: [UInt8] = [0, 0, 0, 0]
    let context = try #require(
      CGContext(
        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.draw(middle, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return pixel[0] < 60
  }

  @Test("On dark paper the small pages are dark as well, and white again afterwards")
  func smallPagesOnDarkPaper() async throws {
    let packet = try Self.plans(2)
    let id = packet.pages[0].id
    let pictures = PagePictures(budget: PictureBudget(limit: 100_000_000))
    pictures.isDark = false
    pictures.update(packet.pages)
    pictures.see(0..<2, in: .strip)
    try await Self.finish(pictures)
    let sheet = pictures.sheet(of: packet.pages[0])
    #expect(try Self.isBlack(pictures, id) == false)
    pictures.isDark = true
    try await Self.finish(pictures)
    #expect(try Self.isBlack(pictures, id) == true && pictures.images(of: id).isDark)
    #expect(pictures.sheet(of: packet.pages[0]) === sheet, "the desk turns its pages dark by itself")
    pictures.isDark = false
    try await Self.finish(pictures)
    #expect(try Self.isBlack(pictures, id) == false)
  }

  @Test(
    "A page that is deleted and brought back while it is being drawn shows every change to it afterwards",
    arguments: [0, 6])
  func backWhileItIsDrawn(before: Int) async throws {
    var packet = try Self.plans(2, lines: 5_000)
    let id = packet.pages[0].id
    let pictures = PagePictures(budget: PictureBudget(limit: 100_000_000))
    pictures.update(packet.pages)
    pictures.see(0..<2, in: .strip)
    try await Self.finish(pictures)
    for index in 0..<before {
      try packet.add(.box(CGRect(x: 20 + index * 30, y: 20, width: 20, height: 20)), to: id)
      pictures.markSoon(packet.pages[0])
    }
    try await Self.finish(pictures)
    // Its drawing has to have begun, so that it can't be called off any more, and not be over yet. On a busy Mac that moment
    // can pass while this sleeps, so the page is turned until it is hit.
    for _ in 0..<50 {
      packet.turn([id])
      pictures.update(packet.pages)
      try await Task.sleep(for: .milliseconds(20))
      if !pictures.isComplete { break }
    }
    try #require(!pictures.isComplete)
    try packet.delete(pages: [id])
    pictures.update(packet.pages)
    _ = packet.undo()
    pictures.update(packet.pages)
    try await Self.finish(pictures)
    #expect(try Self.isBlack(pictures, id) == false)
    try packet.add(.blackout(CGRect(x: 156, y: 296, width: 300, height: 200)), to: id)
    pictures.markSoon(packet.pages[0])
    try await Self.finish(pictures)
    #expect(try Self.isBlack(pictures, id) == true)
    pictures.stop()
  }

  @Test(
    "Whatever is done to a page while it is being drawn, in the end its picture has the black that is there",
    arguments: 1...6)
  func picturesAreTrue(_ seed: UInt64) async throws {
    var random = SeededNumbers(seed: seed)
    var packet = try Self.plans(5)
    let pictures = PagePictures(budget: PictureBudget(limit: 100_000_000))
    pictures.update(packet.pages)
    pictures.see(0..<5, in: .strip)
    func isCovered(_ page: Page) -> Bool { page.marks.contains(where: \.isBlackout) }
    for _ in 0..<40 {
      let pages = packet.pages
      let page = pages[Int.random(in: pages.indices, using: &random)]
      let before = pages.map(PageFace.init) + packet.heldPages.map(PageFace.init)
      switch Int.random(in: 0..<7, using: &random) {
      case 0: packet.turn([page.id])
      case 1, 2:
        if let black = page.marks.first(where: \.isBlackout) {
          packet.delete(marks: [black.id])
        } else {
          try packet.add(.blackout(CGRect(x: 156, y: 296, width: 300, height: 200)), to: page.id)
        }
      case 3: if pages.count > 2 { try packet.delete(pages: [page.id]) }
      case 4: if pages.count > 2 { try packet.takeOut([page.id]) }
      default: _ = packet.canUndo ? packet.undo() : nil
      }
      let all = packet.pages + packet.heldPages
      // As the desk does it.
      if all.map(PageFace.init) != before { pictures.update(all) } else { all.forEach(pictures.markSoon) }
      pictures.see(0..<all.count, in: .strip)
      if Int.random(in: 0..<3, using: &random) < 2 {
        try await Task.sleep(for: .milliseconds(Int.random(in: 0..<60, using: &random)))
      }
    }
    try await Self.finish(pictures)
    let all = packet.pages + packet.heldPages
    let shown = try all.map { try Self.isBlack(pictures, $0.id) }
    #expect(shown == all.map { Optional(isCovered($0)) })
    pictures.stop()
  }

  @Test("Of a page far longer or wider than others only what is seen is drawn, as sharp as the others")
  func longPages() throws {
    for size in [CGSize(width: 72, height: 14_400), CGSize(width: 14_400, height: 72)] {
      let data = StrangeFiles.pdf(1, sizes: { _ in size }) { $0.fill(CGRect(x: 0, y: 0, width: 30, height: $1 * 30)) }
      let file = try SourceFile(contents: data, from: URL(filePath: "/strip.pdf"))
      let page = try #require(Packet(file).pages.first)
      let sheet = try #require(PagePainter.sheet(of: page, width: 184))
      #expect(
        sheet.shown.width == 184
          && CGFloat(sheet.shown.height) == 2 * PageShape.height(size.height / size.width, at: 92))
      #expect(sheet.whole.height <= 4 * 184)
    }
    let usual = try #require(PagePainter.sheet(of: try Self.pages(1)[0], width: 184))
    #expect(usual.shown === usual.whole && usual.shown.width == 184)
  }
}

extension WindowTests {
  @Test("The small pages show every mark as the desk does, on white paper and on dark paper")
  func marksLookAsOnTheDesk() async throws {
    let print = CGRect(x: 100, y: 452, width: 100, height: 40)
    let file = try CoverDesk.drawn([{ $0.fill(print) }])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Print.pdf")))
      let page = desk.pages[0]
      let places = [
        "text": CGRect(x: 100, y: 640, width: 150, height: 50),
        "signature": CGRect(x: 320, y: 640, width: 120, height: 40),
        "highlight": CGRect(x: 100, y: 560, width: 150, height: 40),
        "black": CGRect(x: 320, y: 560, width: 120, height: 40), "white": print.insetBy(dx: 25, dy: 5),
        "paper": CGRect(x: 320, y: 440, width: 120, height: 40),
      ]
      let text = Mark.text("NORA ELLIS", at: CGPoint(x: 100, y: 690), on: page, size: 40)
      let name = try #require(Signature(Writing.signature))
      for mark in [
        Mark(text.kind, ink: .black), Mark.signature(name, on: CGPoint(x: 330, y: 645), height: 34),
        Mark(.highlight(Highlight([places["highlight"]!]))), .blackout(places["black"]!, text: "x"),
        .whiteOut(places["white"]!, paper: .white),
      ] { desk.model.add(mark, to: page.id) }
      #expect(desk.marks().count == 5)
      let was = DarkPaper.isOn
      defer { DarkPaper.isOn = was }
      for isDark in [false, true] {
        DarkPaper.isOn = isDark
        desk.desk.showPaper()
        hand.settle(0.6)
        hand.waitUntilSharp()
        let shown = try Snapshot().picture(of: hand.window, scale: 1)
        let drawn = try #require(
          PictureDrawer.drawn(.init(page: desk.pages[0], version: 1, width: 612, isDark: isDark)))
        for (name, place) in places {
          // A little less than all of it, because the edges fall on other pixels.
          let area = place.insetBy(dx: 4, dy: 4)
          let (a, b) = (hand.onPage(0, area.minX, 792 - area.maxY), hand.onPage(0, area.maxX, 792 - area.minY))
          let onDesk = shown.average(in: CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
          for picture in [drawn.sharp.marked, drawn.tiny.marked] {
            let scale = CGFloat(picture.width) / 612
            let small = picture.average(
              in: CGRect(x: area.minX, y: 792 - area.maxY, width: area.width, height: area.height)
                .applying(CGAffineTransform(scaleX: scale, y: scale)))
            // A tiny one has a pixel for a whole letter, so it only says about how light something is there.
            let most = picture === drawn.sharp.marked || name == "paper" ? 10.0 : 50
            #expect(
              onDesk.count == 3 && small.count == 3
                && zip(onDesk, small).allSatisfy { abs($0 - $1) < most },
              "\(name) dark \(isDark) \(picture.width): \(onDesk) \(small)")
          }
        }
      }
    }
  }

  @Test("In a long document the small pages have their pictures wherever somebody scrolls to, and in the grid as well")
  func smallPagesOfALongDocument() async throws {
    try await Desk.work(.nothing) { desk in
      // The Mac that this runs on can be short of memory, and then only what is in view has a picture.
      PictureBudget.shared.follow(.normal)
      let file = try desk.files.add(StrangeFiles.rawPages(1_000).data, named: "Book.pdf")
      let hand = desk.hand
      try #require(hand.open(file))
      let pictures = desk.desk.pictures
      @MainActor func sharp() -> [Int] {
        desk.pages.indices.filter { pictures.images(of: desk.pages[$0].id).sharp != nil }
      }
      #expect(hand.wait { pictures.isComplete })
      #expect(sharp().first == 0 && (20...60).contains(sharp().count))
      // Far down, with the paper where it was.
      for _ in 0..<20 { hand.scroll(2_000, at: CGPoint(x: 66, y: 400)) }
      hand.settle(0.3)
      #expect(hand.wait { pictures.isComplete })
      let seen = (240...280).filter { number in
        hand.frame(of: "Page \(number)").map { $0.maxY > 200 && $0.minY < 880 } ?? false
      }
      #expect(seen.count >= 4 && seen.allSatisfy { sharp().contains($0 - 1) }, "\(seen)")
      #expect(sharp().contains(0) && sharp().count < 120, "those on the desk stay")
      #expect(hand.frame(of: "Page 1") == nil, "only the rows near what is seen exist")
      // It goes to a page that has no row yet, and also to one that came into view while the strip was closed.
      for number in [900, 30] {
        if number == 30 { desk.model.switchPages() }
        desk.model.go(to: desk.pages[number - 1].id)
        hand.settle(0.6)
        if number == 30 { desk.model.switchPages() }
        #expect(
          hand.wait { hand.frame(of: "Page \(number)").map { $0.minY >= 188 && $0.maxY <= 894 } ?? false }, "\(number)")
      }
      desk.model.toggleGrid()
      hand.settle(0.5)
      #expect(hand.wait { pictures.isComplete })
      // It opens at the page in hand. With little memory only what is in view is sharp.
      #expect(hand.wait { hand.frame(of: "Page 30") != nil }, "the page that somebody was at")
      #expect(pictures.images(of: desk.pages[29].id).sharp != nil && pictures.bytes.sharp <= PictureBudget.shared.limit)
      desk.model.leaveGrid()
      hand.settle(0.5)
      #expect(hand.wait { pictures.isComplete } && sharp().count < 120)
    }
  }
}

extension WindowTests {
  @Test(
    "A page that was left out, deleted and brought back has its small picture, also if something was done in between")
  func leftOutPageComesBack() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pictures = desk.desk.pictures
      let ids = desk.pages.map(\.id)
      @MainActor func isShown() -> Bool { pictures.images(of: ids[1]).sharp != nil }
      model.holdBack([ids[1]])
      #expect(hand.wait { pictures.isComplete && isShown() })
      model.delete(pages: [ids[1]])
      model.turnPages([ids[0]])
      hand.settle(0.5)
      hand.command("z")
      hand.command("z")
      #expect(model.heldPages.map(\.id) == [ids[1]])
      #expect(hand.wait(5) { pictures.isComplete && isShown() })
      // Among all pages as well.
      model.beginPicking()
      #expect(hand.wait(5) { pictures.isComplete && isShown() })
    }
  }
}

extension CGImage {
  /// The average red, green and blue of a part, from 0 to 255, counted from the top left.
  fileprivate func average(in area: CGRect) -> [Double] {
    guard let part = cropping(to: area.integral) else { return [] }
    var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
    let isDrawn = bytes.withUnsafeMutableBytes { memory in
      let context = CGContext(
        data: memory.baseAddress, width: part.width, height: part.height, bitsPerComponent: 8,
        bytesPerRow: part.width * 4, space: PagePainter.colours, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      context?.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
      return context != nil
    }
    guard isDrawn else { return [] }
    return (0..<3).map { colour in
      let all = stride(from: colour, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }
      return Double(all) / Double(part.width * part.height)
    }
  }
}
