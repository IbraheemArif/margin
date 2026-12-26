import AppKit
import DeskKit
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

/// The place of the pages at the left: the signs on a page, what is under them, and the pages that stay here.
extension WindowTests {
  /// The middle of something that has this name.
  @MainActor
  private func middle(of name: String, _ desk: Desk) throws -> CGPoint {
    let frame = try #require(desk.hand.frame(of: name), "\(name)")
    return CGPoint(x: frame.midX, y: frame.midY)
  }

  /// In the upper part of *Left out of the copy*.
  @MainActor
  private func stays(_ desk: Desk) -> CGPoint { Desk.small(desk.pages.count) + CGPoint(x: 0, y: 37) }

  /// Presses a sign, and not so soon after the last one that it would be the second half of a double click.
  @MainActor
  private func press(_ name: String, _ desk: Desk) throws {
    desk.hand.settle(NSEvent.doubleClickInterval)
    desk.hand.click(try middle(of: name, desk))
  }

  @MainActor
  private func carry(_ desk: Desk, from start: CGPoint, to end: CGPoint) {
    desk.hand.drag(
      (0...16).map { step in
        let t = CGFloat(step) / 16
        return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
      }, wait: 0.02)
    desk.hand.settle(0.6)
  }

  // MARK: The signs on a page

  @Test("The signs on a page turn it, hold it back or delete it at once, and nobody goes there for that")
  func signsOnAPage() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      #expect(hand.frame(of: "Turn, page 2") == nil)
      hand.point(at: Desk.small(1))
      try self.press("Turn, page 2", desk)
      #expect(desk.pages.map { $0.turn.count } == [0, 1, 0, 0, 0])
      #expect(model.currentPage == ids[0] && desk.isOnPaper, "the keys are for what they were for")
      hand.point(at: Desk.small(2))
      #expect(hand.frame(of: "Turn, page 2") == nil)
      try self.press("Leave out, page 3", desk)
      #expect(model.heldPages.map(\.id) == [ids[2]])
      hand.settle(0.6)
      #expect(hand.perform("Delete", on: "Page 3"))
      #expect(desk.pages.map(\.id) == [ids[0], ids[1], ids[4]] && model.currentPage == ids[0])
      for _ in 0..<3 { hand.command("z") }
      #expect(desk.pages.map(\.id) == ids && desk.pages.allSatisfy { $0.turn == .none })
    }
  }

  @Test("On one of several chosen pages the signs are about all of them, and never about every page there is")
  func signsOnChosenPages() async throws {
    try await Desk.report(5) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      model.select(pages: [ids[1], ids[3]])
      hand.point(at: Desk.small(1))
      try self.press("Turn 2 pages", desk)
      #expect(desk.pages.map { $0.turn.count } == [0, 1, 0, 1, 0] && model.selectedPages.count == 2)
      hand.point(at: Desk.small(2))
      try self.press("Turn, page 3", desk)
      #expect(desk.pages.map { $0.turn.count } == [0, 1, 1, 1, 0], "that one isn't chosen")
      model.select(pages: Set(ids))
      hand.point(at: Desk.small(1))
      try self.press("Leave out 5 pages", desk)
      #expect(desk.pages.count == 5)
    }
  }

  @Test("A drag that begins on a sign carries nothing, and a press between two signs goes nowhere")
  func dragFromASign() async throws {
    try await Desk.report(4) { desk in
      let ids = desk.pages.map(\.id)
      desk.hand.point(at: Desk.small(1))
      let sign = try self.middle(of: "Turn, page 2", desk)
      self.carry(desk, from: sign, to: sign + CGPoint(x: 0, y: 200))
      #expect(desk.pages.map(\.id) == ids && desk.pages.allSatisfy { $0.turn == .none })
      #expect(desk.model.currentPage == ids[0])
    }
  }

  @Test("The page that the keys have led to shows its signs, and one that was only clicked doesn't")
  func signsForTheKeys() async throws {
    try await Desk.report(4) { desk in
      desk.hand.click(Desk.small(1))
      desk.hand.settle(0.3)
      #expect(desk.hand.frame(of: "Turn, page 2") == nil)
      desk.hand.press(.down)
      #expect(desk.hand.wait { desk.hand.frame(of: "Turn, page 3") != nil })
      // The keys are at the page, and not at each of its signs. Over them there is nothing but the plate.
      desk.hand.settle(0.3)
      let first = try #require(desk.hand.frame(of: "Turn, page 3"))
      let last = try #require(desk.hand.frame(of: "Leave out, page 3"))
      let image = try Snapshot().picture(of: desk.hand.window, scale: 2)
      let line = image.pixels(
        in: CGRect(x: first.midX * 2, y: (first.minY + 5) * 2, width: (last.midX - first.midX) * 2, height: 1))
      let green = stride(from: 1, to: line.count, by: 4).map { Int(line[$0]) }
      #expect((green.max() ?? 255) - (green.min() ?? 0) < 30, "no ring")
    }
  }

  // MARK: The foot

  @Test("The names at the foot are about the chosen pages, or else the one in view")
  func footOfThePages() async throws {
    try await Desk.report(4) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      #expect(hand.press("Turn"))
      #expect(desk.pages.map { $0.turn.count } == [1, 0, 0, 0] && desk.isOnPaper)
      model.select(pages: [ids[1], ids[2]])
      hand.settle()
      #expect(hand.press("Delete"))
      #expect(desk.pages.map(\.id) == [ids[0], ids[3]])
      model.select(pages: Set([ids[0], ids[3]]))
      hand.settle()
      #expect(hand.press("Delete") && desk.pages.count == 2, "one has to stay")
      #expect(hand.press("Leave out") && desk.pages.count == 2, "the same here")
      model.select(pages: [ids[3]])
      hand.settle(NSEvent.doubleClickInterval)
      #expect(hand.press("Leave out"))
      #expect(desk.pages.map(\.id) == [ids[0]] && model.heldPages.map(\.id) == [ids[3]])
      hand.command("z")
      #expect(desk.pages.map(\.id) == [ids[0], ids[3]] && model.heldPages.isEmpty)
      model.select(pages: [])
      #expect(hand.press("All pages at a glance") && model.gridIsOpen)
    }
  }

  /// What *More* would open, as it stands in the menu. A line between two groups is empty.
  @MainActor
  private func more(_ desk: Desk) -> [(title: String, action: () -> Void)] {
    var items: [MenuAnchor.Item] = []
    MenuAnchor.onShow = { items = $0 }
    defer { MenuAnchor.onShow = nil }
    #expect(desk.hand.press("More"))
    return items.map { if case .choice(let title, _, let action) = $0 { (title, action) } else { ("", {}) } }
  }

  @Test("More has what else can be done now, with the words of the menu bar")
  func moreAboutPages() async throws {
    try await Desk.report(3) { desk in
      let ids = desk.pages.map(\.id)
      let items = self.more(desk)
      #expect(
        items.map(\.title) == [
          "Crop…", "Turn Page Left", "Straighten", "", "Add Blank Page", "Insert Pages…", "", "Page Numbers…",
          "Watermark…", "", "Split…", "Save Page as PDF…",
        ])
      let bar = Set(desk.hand.menuItems.map(\.title))
      #expect(items.allSatisfy { $0.title.isEmpty || bar.contains($0.title) })
      items[0].action()
      #expect(desk.model.cropping?.page == ids[0])
      desk.model.endCropping()
      items[1].action()
      #expect(desk.pages[0].turn.count == 3)
      items[4].action()
      #expect(desk.pages.count == 4)
      items[7].action()
      #expect(desk.model.labels != nil)
      // Cropping is for one page.
      desk.model.select(pages: Set(ids))
      desk.hand.settle(NSEvent.doubleClickInterval)
      #expect(self.more(desk).first?.title == "Turn 3 Pages Left")
    }
    try await Desk.work(.statement) { desk in
      let titles = self.more(desk).map(\.title)
      #expect(!titles.contains("Split…") && titles.contains("Save Page as PDF…"))
    }
  }

  // MARK: Left out

  @Test("A page that is dragged to where pages are left out leaves the copy, and is dragged out again to any gap")
  func draggingToStay() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      let names = ["Part 1"]
      self.carry(desk, from: Desk.small(0), to: self.stays(desk))
      #expect(desk.pages.map(\.id) == Array(ids[1...]) && model.heldPages.map(\.id) == [ids[0]])
      #expect(model.packet.undoName == "Leave Out Page")
      #expect(hand.wait { hand.frame(of: names[0]) != nil })

      // To the end, which isn't where it was.
      let place = try self.middle(of: names[0], desk)
      self.carry(desk, from: place, to: Desk.small(1) + CGPoint(x: 0, y: 110))
      #expect(desk.pages.map(\.id) == [ids[1], ids[2], ids[0]] && model.heldPages.isEmpty)
      #expect(model.packet.undoName == "Put Back Page" && hand.frame(of: names[0]) == nil)
      hand.command("z")
      #expect(desk.pages.map(\.id) == Array(ids[1...]) && model.heldPages.map(\.id) == [ids[0]], "in one step")
      hand.command("z")
      #expect(desk.pages.map(\.id) == ids)
    }
  }

  @Test("Nothing speaks of pages left out until one is, and then it is said over the pages and leads there")
  func leftOutIsSaidOverThePages() async throws {
    try await Desk.report(12) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      let row = Words.current.pages.leftOutCount(1)
      #expect(hand.frame(of: Words.current.pages.leftOut) == nil && hand.frame(of: row) == nil)
      // On its way there a page goes over the edge, where the strip scrolls.
      @MainActor func carry(to end: CGPoint) {
        self.carry(desk, from: Desk.small(1), to: end)
        hand.scroll(-3_000, at: Desk.small(1))
        hand.settle(0.5)
      }
      // The place itself is far below what is seen, so the button takes the page. The others there don't.
      for name in [Words.current.pages.turn, Words.current.pages.delete] {
        carry(to: try self.middle(of: name, desk))
        #expect(desk.pages.map(\.id) == ids && model.heldPages.isEmpty && !model.packet.canUndo, "\(name)")
      }
      let button = try self.middle(of: Words.current.pages.leaveOutThese(1), desk)
      carry(to: button)
      #expect(model.heldPages.map(\.id) == [ids[1]])
      hand.command("z")
      #expect(desk.pages.map(\.id) == ids && model.heldPages.isEmpty)
      hand.settle(0.5)
      carry(to: button)
      #expect(model.heldPages.map(\.id) == [ids[1]] && desk.pages.count == 11)
      #expect(hand.wait { hand.frame(of: row) != nil })
      try self.press(row, desk)
      let strip = try #require(hand.frame(of: Words.current.pages.turn)).minY
      #expect(hand.wait { hand.frame(of: "Part 2").map { $0.minY > 200 && $0.minY < strip } == true })
      model.putBackLast()
      #expect(hand.wait { hand.frame(of: row) == nil })
    }
  }

  @Test("Over the head of the pages the strip scrolls up, and what is let go of there is the first page")
  func carryingToTheTop() async throws {
    try await Desk.report(200) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      let head = CGPoint(x: 66, y: try self.middle(of: Words.current.pages.glance, desk).y)
      // At once, and from the middle of the document, and also far over it.
      self.carry(desk, from: Desk.small(2), to: head)
      #expect(desk.pages.prefix(3).map(\.id) == [ids[2], ids[0], ids[1]] && model.heldPages.isEmpty)
      hand.command("z")
      self.carry(desk, from: Desk.small(2), to: CGPoint(x: 66, y: 20))
      #expect(desk.pages.first?.id == ids[2] && model.heldPages.isEmpty)
      hand.command("z")
      #expect(desk.pages.map(\.id) == ids)

      model.go(to: ids[39])
      #expect(hand.wait { hand.frame(of: "Page 40") != nil })
      hand.settle(0.8)
      let start = try self.middle(of: "Page 40", desk) - CGPoint(x: 0, y: 20)
      hand.mouse(.leftMouseDown, start)
      for step in 1...16 {
        hand.mouse(
          .leftMouseDragged, CGPoint(x: 66, y: start.y + (head.y - start.y) * CGFloat(step) / 16))
        hand.settle(0.01)
      }
      #expect(
        hand.wait(20) { hand.frame(of: "Page 1").map { $0.minY > head.y } == true }, "it scrolls while it is held")
      #expect(desk.pages.map(\.id) == ids)
      hand.mouse(.leftMouseUp, head)
      hand.settle(0.6)
      #expect(desk.pages.map(\.id) == [ids[39]] + ids[..<39] + ids[40...] && model.heldPages.isEmpty)
    }
  }

  @Test("While pages are chosen the head has a cross that lets go of them")
  func chosenPagesInTheHead() async throws {
    try await Desk.report(5) { desk in
      let words = Words.current.pages
      desk.model.select(pages: Set(desk.pages[1...3].map(\.id)))
      try self.press(words.letGo, desk)
      #expect(desk.model.selectedPages.isEmpty && desk.hand.wait { desk.hand.frame(of: words.letGo) == nil })
    }
  }

  @Test("Several pages can stay here together, and Escape or too many of them change nothing")
  func draggingSeveralToStay() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      let place = self.stays(desk)
      model.select(pages: Set(ids))
      hand.settle()
      self.carry(desk, from: Desk.small(0), to: place)
      #expect(desk.pages.map(\.id) == ids && model.heldPages.isEmpty)
      #expect(model.message?.title == "One page has to stay, or there would be nothing to send.")
      #expect(hand.wait { hand.frame(of: "Page 1") != nil }, "they are back in their places")

      model.select(pages: [ids[0], ids[1]])
      hand.settle()
      hand.mouse(.leftMouseDown, Desk.small(0))
      for step in 1...10 {
        let t = CGFloat(step) / 10
        hand.mouse(.leftMouseDragged, CGPoint(x: 66, y: Desk.small(0).y + (place.y - Desk.small(0).y) * t))
        hand.settle(0.02)
      }
      hand.press(.escape)
      hand.mouse(.leftMouseUp, place)
      hand.settle(0.6)
      #expect(desk.pages.map(\.id) == ids && model.heldPages.isEmpty)

      self.carry(desk, from: Desk.small(0), to: place)
      #expect(desk.pages.map(\.id) == [ids[2]] && Set(model.heldPages.map(\.id)) == Set(ids[0...1]))
      #expect(hand.wait { hand.frame(of: "Part 1") != nil && hand.frame(of: "Part 2") != nil })
    }
  }

  @Test("A press on a page that stays here shows its signs: it is put back, or deleted")
  func signsWhereTheyStay() async throws {
    try await Desk.report(3) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let ids = desk.pages.map(\.id)
      model.holdBack([ids[1]])
      #expect(hand.wait { hand.frame(of: "Part 2") != nil })
      let place = try self.middle(of: "Part 2", desk) - CGPoint(x: 0, y: 30)
      hand.click(place)
      hand.settle(0.3)
      #expect(model.currentPage == ids[0])
      try self.press("Put back Part 2", desk)
      #expect(desk.pages.map(\.id) == ids)
      model.holdBack([ids[1]])
      #expect(hand.wait { hand.frame(of: "Part 2") != nil })
      hand.settle(0.5)
      #expect(hand.frame(of: "Put back Part 2") == nil, "nobody pressed it since")
      hand.click(place)
      hand.settle(0.3)
      try self.press("Delete Part 2", desk)
      #expect(desk.pages.count == 2 && model.heldPages.isEmpty)
      #expect(hand.perform("Leave out", on: "Page 2") && model.heldPages.map(\.id) == [ids[2]])
      #expect(hand.wait { hand.frame(of: "Part 3") != nil })
      #expect(hand.perform("Put back", on: "Part 3") && model.heldPages.isEmpty)
    }
  }

  // MARK: Open and closed

  @Test(
    "The pages close and open, the paper slides to its place, and both can be turned round halfway",
    arguments: Movement.allCases)
  func closingThePages(_ movement: Movement) async throws {
    try await Desk.work(.agreement, movement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let stage = try #require(hand.controller.stage)
      let paper = try #require(desk.desk.scrollView.layer)
      @MainActor func slides() -> Int { paper.animationKeys()?.count ?? 0 }
      let (zoom, still) = (desk.desk.currentLayout.zoom, slides())
      #expect(stage.left == PagesSize.usual.strip && hand.frame(of: "More") != nil)
      model.switchPages()
      #expect(hand.wait { stage.left == 0 }, "everything has its place at once")
      #expect(desk.desk.scrollView.frame.minX == 0 && desk.desk.currentLayout.zoom == zoom)
      #expect((slides() > still) == (movement == .moves))
      model.switchPages()
      #expect(hand.wait { stage.left == PagesSize.usual.strip })
      #expect(hand.wait { slides() == still } && hand.frame(of: "More") != nil)
      model.switchPages()
      #expect(hand.wait { hand.frame(of: "More") == nil && slides() == still })
      // Nothing is left there that a press could reach.
      #expect(
        hand.window.contentView?.superview?.hitTest(CGPoint(x: 60, y: 60))?.isDescendant(of: stage.desk.view) == true)
    }
  }

  @Test("The keyboard doesn't stay in pages that are closed, and Go to the Small Pages opens them again")
  func keyboardWhenClosing() async throws {
    try await Desk.report(4) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let stage = try #require(hand.controller.stage)
      hand.click(Desk.small(1))
      hand.wait { !desk.desk.isMoving }
      #expect(desk.isInStrip)
      model.switchPages()
      #expect(hand.wait { stage.left == 0 } && desk.isOnPaper)
      hand.press(.delete)
      #expect(desk.pages.count == 4)
      #expect(hand.choose("Go to the Small Pages"))
      #expect(desk.isInStrip && model.pagesAreOpen && stage.left == PagesSize.usual.strip)
      hand.press(.down)
      #expect(model.currentPage == desk.pages[2].id)
    }
  }

  @Test("The next window begins with the pages as they were left")
  func pagesAreRemembered() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let hand = Hand(windows)
      defer { hand.close() }
      hand.open(files.agreement)
      #expect(hand.model.pagesAreOpen)
      hand.model.switchPages()

      let next = windows.make()
      let window = try #require(next.window)
      Hand.putOutOfSight(window, size: Measure.openingWindow)
      window.orderBack(nil)
      defer { window.close() }
      next.open(files.form)
      #expect(hand.wait { next.model != nil })
      hand.settle(0.2)
      #expect(next.model?.pagesAreOpen == false && next.stage?.left == 0)
      hand.model.switchPages()
      #expect(Settled.pagesAreOpen)
    }
  }

  // MARK: Sizes

  @Test("In a large window the pages are larger, sharp, and answer where they are seen")
  func largePages() async throws {
    try await Desk.report(3, size: CGSize(width: 1800, height: 1000)) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let (stage, ids) = (try #require(hand.controller.stage), desk.pages.map(\.id))
      let large = PagesSize.large
      #expect(stage.left == large.strip && hand.frame(of: "Page 1")?.midX == large.strip / 2)
      #expect(hand.wait { desk.pages.allSatisfy { (desk.desk.pictures.sheet(of: $0)?.width ?? 0) >= 300 } })
      let second = try self.middle(of: "Page 2", desk)
      hand.click(second)
      #expect(model.currentPage == ids[1])
      // The first one to under the second one.
      self.carry(desk, from: try self.middle(of: "Page 1", desk), to: second - CGPoint(x: 0, y: 20))
      #expect(desk.pages.map(\.id) == [ids[1], ids[0], ids[2]])
      hand.window.setContentSize(Measure.openingWindow)
      #expect(hand.wait { stage.left == PagesSize.usual.strip && hand.frame(of: "Page 1")?.midX == 66 })
    }
  }

  @Test("In a low window the pages scroll, and what is under them stays")
  func lowWindow() async throws {
    try await Desk.report(8, size: Measure.smallestWindow) { desk in
      let hand = desk.hand
      let before = try #require(hand.frame(of: "More"))
      #expect(before.maxY <= 600 && before.minY > 500)
      hand.scroll(400, at: CGPoint(x: 66, y: 300))
      hand.settle(0.3)
      #expect(hand.frame(of: "More") == before && hand.frame(of: "Page 1")?.minY ?? -1000 < 0)
    }
  }
}

// MARK: Files between the small pages

extension WindowTests {
  /// Whether the pages lie in the strip as they do when nothing goes on: one under the other, and nothing between them.
  @MainActor
  private func isClosed(_ desk: Desk) throws -> Bool {
    let numbers = 1...min(desk.pages.count, 5)
    let frames = numbers.map { desk.hand.frame(of: "Page \($0)") }
    let first = try #require(frames[0])
    guard first.minY == 198, zip(numbers, frames).allSatisfy({ $1?.minY == 198 + 155 * CGFloat($0 - 1) }) else {
      return false
    }
    // Where a gap would be seen beside the numbers there is only the ground.
    let picture = try Snapshot().picture(of: desk.hand.window, scale: 1)
    let ground = try #require(picture.colour(x: 10, y: 640))
    func isGround(_ x: Int, _ y: Int) -> Bool {
      picture.colour(x: x, y: y).map { abs($0.green - ground.green) < 6 } ?? false
    }
    // Under three pages there is the place for more, and under that nothing.
    if desk.pages.count == 3, !isGround(66, 716) { return false }
    return numbers.dropLast().allSatisfy { number in
      stride(from: 14.0, to: 24, by: 3).allSatisfy {
        isGround(24, Int(202 + 119 + 155 * CGFloat(number - 1) + $0))
      }
    }
  }

  @Test("Files dropped between the small pages go where the gap is, and the strip closes round them", arguments: 0...3)
  func droppingOnTheStrip(at gap: Int) async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      let before = desk.pages.map(\.id)
      let report = try desk.files.add(Papers.report(5), named: "Five.pdf")
      let photo = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let place = CGPoint(x: 66, y: 215 + 155 * CGFloat(gap))
      #expect(hand.hold([report, photo], over: place))
      hand.settle(0.5)
      #expect(try !self.isClosed(desk), "there is a gap")
      #expect(hand.hold([report, photo], over: place, drops: true))
      #expect(hand.wait { desk.pages.count == 9 })
      #expect(desk.pages.map(\.id).filter(before.contains) == before)
      #expect(desk.pages[gap].source?.file.url.lastPathComponent == "Five.pdf" && desk.pages[gap + 5].picture != nil)
      hand.settle(1)
      hand.scroll(-3_000, at: CGPoint(x: 66, y: 400))
      hand.settle(0.3)
      #expect(try self.isClosed(desk))
      hand.command("z")
      hand.settle(1)
      #expect(desk.pages.map(\.id) == before && !desk.model.packet.canUndo)
      #expect(try self.isClosed(desk))
    }
  }

  @Test("The gap for files closes when they leave, and when nothing can be read from them")
  func noPagesForTheGap() async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      let words = try desk.files.add(Data("Only words".utf8), named: "Words.pdf")
      let place = CGPoint(x: 66, y: 370)
      #expect(hand.hold([words], over: place))
      hand.settle(0.5)
      #expect(try !self.isClosed(desk))
      hand.takeAway([words], from: place)
      hand.settle(0.6)
      #expect(try self.isClosed(desk), "they left")
      #expect(hand.hold([words], over: place, drops: true))
      #expect(hand.wait { desk.model.message != nil })
      hand.settle(0.6)
      #expect(try self.isClosed(desk) && desk.pages.count == 3)
    }
  }

  /// A page that is taken up under or over the gap that waits for a slow file: which one, how far, and the order after it.
  struct Grab: Sendable {
    var page: Int
    var way: CGFloat
    var order: [Int]
  }

  @Test(
    "While a dropped file is still being read, a page that is dragged or clicked is the one that is seen",
    arguments: [
      // A hand that only shakes, down and up, moves nothing.
      Grab(page: 3, way: 6, order: [1, 2, 3, 4, 5, 6]), Grab(page: 3, way: -6, order: [1, 2, 3, 4, 5, 6]),
      Grab(page: 3, way: 108, order: [1, 2, 4, 3, 5, 6]), Grab(page: 3, way: -150, order: [1, 3, 2, 4, 5, 6]),
      Grab(page: 1, way: 108, order: [2, 1, 3, 4, 5, 6]),
    ])
  func dragWhileAFileIsRead(_ grab: Grab) async throws {
    try await Desk.report(6) { desk in
      let hand = desk.hand
      let ids = desk.pages.map(\.id)
      // A pipe is read only as quickly as somebody writes into it.
      let pipe = desk.files.folder.appending(path: "Slow.pdf")
      #expect(mkfifo(pipe.path, 0o600) == 0)
      #expect(hand.hold([pipe], over: CGPoint(x: 66, y: 370), drops: true))
      hand.settle(1.2)
      #expect(desk.model.message?.title == "Adding “Slow”")
      @MainActor func tops() -> [CGFloat] { (1...5).map { hand.frame(of: "Page \($0)")?.minY ?? -1 } }
      let before = tops()
      #expect(before[1] - before[0] > 300 && before[2] - before[1] < 160, "the gap is between the first two")
      let seen = try #require(hand.frame(of: "Page \(grab.page)"))
      let start = CGPoint(x: seen.midX, y: seen.minY + 67)
      func at(_ way: CGFloat) -> CGPoint { CGPoint(x: start.x, y: start.y + way) }
      hand.mouse(.leftMouseDown, start)
      for step in 1...6 { hand.mouse(.leftMouseDragged, at(grab.way < 0 ? -CGFloat(step) : CGFloat(step))) }
      hand.settle(0.6)
      // What lies under the hand and further down stays where it is.
      if grab.page == 3 { #expect(zip(tops()[3...], before[3...]).allSatisfy { abs($0 - $1) < 1 }, "\(tops())") }
      for step in 1...12 { hand.mouse(.leftMouseDragged, at(grab.way * CGFloat(step) / 12)) }
      hand.settle(0.3)
      hand.mouse(.leftMouseUp, at(grab.way))
      hand.settle(0.8)
      #expect(desk.pages.map(\.id) == grab.order.map { ids[$0 - 1] })
      if abs(grab.way) < 10 {
        #expect(desk.model.currentPage == ids[grab.page - 1], "it was a click")
        #expect(zip(tops(), before).allSatisfy { abs($0 - $1) < 1 }, "the gap still waits")
      }
      Thread.detachNewThread {
        for _ in 0..<2 {
          let end = FileHandle(forWritingAtPath: pipe.path)
          try? end?.write(contentsOf: Data("no file".utf8))
          try? end?.close()
          Thread.sleep(forTimeInterval: 0.3)
        }
      }
      #expect(hand.wait(10) { desk.model.message?.title == "“Slow” can’t be added." })
      hand.settle(0.6)
      #expect(tops()[1] - tops()[0] < 160, "it has closed, \(tops())")
    }
  }

  @Test("More files can be dropped while the strip still opens for the ones before")
  func droppingTwice() async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      let report = try desk.files.add(Papers.report(5), named: "Five.pdf")
      let place = CGPoint(x: 66, y: 370)
      #expect(hand.hold([report], over: place, drops: true))
      #expect(hand.wait { desk.pages.count == 8 })
      #expect(hand.hold([desk.files.form], over: place, drops: true))
      #expect(hand.wait { desk.pages.count == 9 })
      hand.command("z")
      hand.command("z")
      hand.settle(1)
      #expect(try desk.pages.count == 3 && self.isClosed(desk))
    }
  }
}

extension WindowTests {
  @Test("The line between all pages goes when files are dropped there")
  func droppingAmongAllPages() async throws {
    try await Desk.report(3) { desk in
      let hand = desk.hand
      desk.model.toggleGrid()
      hand.settle(0.6)
      let (first, second) = (try #require(hand.frame(of: "Page 1")), try #require(hand.frame(of: "Page 2")))
      let middle = CGPoint(x: (first.maxX + second.minX) / 2, y: first.midY)
      @MainActor func hasLine() throws -> Bool {
        let picture = try Snapshot().picture(of: hand.window, scale: 1)
        let line = try #require(picture.colour(x: Int(middle.x), y: Int(middle.y)))
        let ground = try #require(picture.colour(x: 14, y: Int(middle.y)))
        return abs(line.green - ground.green) > 40
      }
      #expect(hand.hold([desk.files.form], over: middle))
      #expect(try hasLine())
      #expect(hand.hold([desk.files.form], over: middle, drops: true))
      #expect(
        hand.wait { desk.pages.count == 4 } && desk.pages[1].source?.file.url.lastPathComponent == "New patient.pdf")
      hand.settle(0.6)
      #expect(try !hasLine())
    }
  }
}
