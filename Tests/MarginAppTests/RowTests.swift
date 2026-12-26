import AppKit
import DeskKit
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

// The row under the toolbar: what it says and offers about what is on the paper, and the page in the title bar.
extension WindowTests {
  @Test("Whatever is selected can be deleted in the row, and black areas are put back")
  func deletingInTheRow() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      let words = Words.current
      model.choose(nil)
      // The small pages have a button with this name as well.
      if model.pagesAreSeen { model.switchPages() }
      hand.settle(0.5)
      #expect(hand.frame(of: words.pages.delete) == nil, "nothing is selected")
      model.takeStamp("PAID")
      hand.click(hand.onPage(0, 300, 300))
      let stamp = try #require(desk.marks().last)
      model.select(stamp.id)
      #expect(hand.press(words.pages.delete) && desk.marks().isEmpty)

      for x in [100.0, 200] { model.add(.box(CGRect(x: x, y: 300, width: 40, height: 40)), to: page) }
      model.selectedMarks = Set(desk.marks().map(\.id))
      #expect(ToolbarPart.hint(for: model) == words.tools.moments(.severalSelected))
      #expect(hand.press(words.pages.delete) && desk.marks().isEmpty)
      hand.command("z")
      #expect(desk.marks().count == 2, "it was one step")

      model.add(.blackout(CGRect(x: 300, y: 400, width: 80, height: 12)), to: page)
      model.select(desk.marks().last?.id)
      hand.settle(0.3)
      #expect(hand.frame(of: words.pages.delete) == nil)
      #expect(
        hand.press(words.margin.putBack) && desk.marks().count == 2 && !desk.marks().contains(where: \.isBlackout))
    }
  }

  @Test(
    "Nothing is deleted that nobody sees: the first press in the row or of Delete only goes there, and the next one does it",
    arguments: Movement.allCases, [true, false])
  func deletingOutOfView(_ movement: Movement, _ isKey: Bool) async throws {
    try await Desk.work(.agreement, movement) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      let words = Words.current
      if model.pagesAreSeen { model.switchPages() }
      @MainActor func press(_ name: String) throws {
        if isKey { return hand.press(.delete) }
        let button = try #require(hand.frames(of: name).min { $0.minY < $1.minY })
        hand.click(CGPoint(x: button.midX, y: button.midY))
      }
      // The black over a number on the first page is clicked, and then the third one is in view with black of its own.
      desk.readWords()
      desk.take("b")
      hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
      desk.scroll(2, 200, to: 400)
      hand.drag(from: hand.onPage(2, 75, 240), to: hand.onPage(2, 300, 240))
      desk.scroll(0, 675, to: 500)
      hand.click(hand.onPage(0, 120, 675))
      let black = try #require(desk.marks().first)
      desk.scroll(2, 200, to: 400)
      #expect(model.selectedMark == black.id && !desk.desk.sees(page, black.frame))
      try press(words.margin.putBack)
      #expect(desk.pages.map(\.marks.count) == [1, 0, 1] && model.selectedMark == black.id, "it only goes there")
      #expect(hand.wait { !desk.desk.isMoving } && desk.desk.sees(page, black.frame))
      hand.settle(0.3)
      try press(words.margin.putBack)
      #expect(desk.pages.map(\.marks.count) == [0, 0, 1])
      hand.command("z")
      #expect(desk.pages.map(\.marks.count) == [1, 0, 1], "it is one step")
      hand.settle(0.3)

      // The same for every other mark, also with a held key, a double click, or under all the pages.
      model.choose(nil)
      model.add(.box(CGRect(x: 100, y: 600, width: 40, height: 40)), to: page)
      let box = try #require(desk.marks().last)
      model.select(box.id)
      desk.scroll(2, 200, to: 400)
      if isKey {
        hand.press(.delete)
        for _ in 0..<3 { hand.press(.delete, isHeld: true) }
      } else {
        let button = try #require(hand.frames(of: words.pages.delete).min { $0.minY < $1.minY })
        hand.click(CGPoint(x: button.midX, y: button.midY), clicks: 2)
      }
      hand.wait { !desk.desk.isMoving }
      #expect(desk.mark(box.id) != nil && desk.desk.sees(page, box.frame))
      if !isKey {
        hand.command("3", .option)
        #expect(hand.wait { model.gridIsOpen })
        hand.settle(0.6)
        // As Paste leaves it there.
        model.select(box.id)
        hand.settle(0.3)
        try press(words.pages.delete)
        #expect(desk.mark(box.id) != nil && !model.gridIsOpen)
      }
      hand.settle(0.6)
      try press(words.pages.delete)
      #expect(desk.mark(box.id) == nil && desk.marks().count == 1)
    }
  }

  @Test("Cut takes nothing either that nobody sees")
  func cuttingOutOfView() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      model.choose(nil)
      model.add(.blackout(CGRect(x: 100, y: 600, width: 120, height: 14)), to: page)
      let black = try #require(desk.marks().last)
      model.select(black.id)
      desk.scroll(2, 200, to: 400)
      hand.command("x")
      #expect(desk.marks().count == 1 && model.selectedMark == black.id)
      #expect(hand.wait { !desk.desk.isMoving } && desk.desk.sees(page, black.frame))
      hand.command("x")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("A sliver of something tall at the side of the window isn't enough")
  func deletingASliver() async throws {
    try await Desk.work(.agreement, .still) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      model.choose(nil)
      let area = CGRect(x: 60, y: 300, width: 80, height: 300)
      model.add(.blackout(area), to: page)
      model.select(desk.marks().last?.id)
      hand.desk.show(.size(3))
      hand.settle(0.6)
      let target = try #require(desk.desk.sheet(of: page)).onDesk(area)
      desk.desk.scroll(to: CGPoint(x: target.maxX - 4, y: target.midY - 300))
      hand.settle(0.3)
      try #require(desk.desk.free.intersection(target).width < 40)
      hand.press(.delete)
      hand.settle(0.3)
      #expect(desk.marks().count == 1 && desk.desk.free.intersection(target).width >= 40)
      hand.press(.delete)
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("Of several marks one in view is enough, but every black area is shown before it is put back")
  func deletingSeveralOutOfView() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model, pages) = (desk.hand, desk.model, desk.pages.map(\.id))
      model.choose(nil)
      @MainActor func rest() { hand.wait { !desk.desk.isMoving } }
      let place = CGRect(x: 100, y: 600, width: 80, height: 14)
      for page in pages { model.add(.box(place), to: page) }
      model.selectedMarks = Set(desk.pages.flatMap(\.marks).map(\.id))
      desk.scroll(1, 190, to: 400)
      hand.press(.delete)
      #expect(desk.pages.map(\.marks.count) == [0, 0, 0], "the one on the second page is in view")
      hand.command("z")
      rest()

      for page in [0, 2] { model.add(.blackout(place), to: pages[page]) }
      model.selectedMarks = Set(desk.pages.flatMap(\.marks).map(\.id))
      desk.scroll(1, 190, to: 400)
      for page in [0, 2] {
        hand.press(.delete)
        rest()
        #expect(desk.pages.map(\.marks.count) == [2, 1, 2] && model.selectedMarks.count == 5)
        #expect(desk.desk.sees(pages[page], place), "page \(page + 1)")
      }
      hand.press(.delete)
      #expect(desk.pages.map(\.marks.count) == [0, 0, 0])
      hand.command("z")
      #expect(desk.pages.map(\.marks.count) == [2, 1, 2], "it is one step")
    }
  }

  @Test("What lies under the margin or past the edge of the window isn't in view, and a part of a mark is")
  func whatIsInView() async throws {
    try await Desk.work(.agreement, size: CGSize(width: 900, height: 600)) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      model.choose(nil)
      let area = CGRect(x: 100, y: 500, width: 120, height: 60)
      model.add(.box(area), to: page)
      let height = try #require(desk.desk.sheet(of: page)).onDesk(area).height
      model.select(desk.marks().last?.id)
      hand.settle(0.3)
      // What is seen of the paper begins under both bars.
      let bars = try #require(hand.frames(of: Words.current.pages.delete).min { $0.minY < $1.minY }).maxY
      for (top, isSeen) in [(-height - 2, false), (-height * 0.8, false), (-height * 0.2, true), (100, true)] {
        let edge = hand.window.frame.height - hand.desk.view.convert(hand.desk.visible.origin, to: nil).y
        #expect(edge >= bars)
        desk.scroll(0, 792 - area.maxY, to: edge + top)
        #expect(desk.desk.sees(page, area) == isSeen, "\(top)")
      }
      // Enlarged, the right of the paper goes on under the margin or the edge of the window.
      hand.controller.desk?.show(.size(3))
      rest(hand)
      model.marginRule.ask()
      hand.settle(0.5)
      let free = desk.desk.free
      let sheet = try #require(desk.desk.sheet(of: page))
      let beside = sheet.onPage(CGPoint(x: free.maxX + 20, y: free.midY))
      let left = sheet.onPage(CGPoint(x: free.midX, y: free.midY))
      let small = CGSize(width: 10, height: 10)
      #expect(!desk.desk.sees(page, CGRect(origin: beside, size: small)))
      #expect(desk.desk.sees(page, CGRect(origin: left, size: small)))
    }
  }

  @MainActor private func rest(_ hand: Hand) { hand.wait { !hand.desk.isMoving } }

  @Test("The hint is about what is going on, and only then about the tool in hand")
  func hintOfTheMoment() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model, page) = (desk.hand, desk.model, desk.pages[0].id)
      let words = Words.current.tools
      desk.readWords()
      model.choose(nil)
      #expect(ToolbarPart.hint(for: model) == words.moments(.nothingAdded))
      desk.desk.toggleLens()
      #expect(ToolbarPart.hint(for: model) == words.moments(.magnifier))
      desk.desk.toggleLens()
      hand.click(hand.onPage(0, 205, 526), clicks: 2)
      #expect(model.hasSelectedWords && ToolbarPart.hint(for: model) == words.moments(.words))
      model.add(.box(CGRect(x: 100, y: 300, width: 40, height: 40)), to: page)
      model.select(desk.marks().last?.id)
      #expect(ToolbarPart.hint(for: model) == words.moments(.selected))
      model.add(Mark(.highlight(Highlight([CGRect(x: 100, y: 400, width: 80, height: 12)]))), to: page)
      model.select(desk.marks().last?.id)
      #expect(ToolbarPart.hint(for: model) == words.moments(.highlight))
      model.select(nil)
      #expect(ToolbarPart.hint(for: model) == words.hints(.select))
      desk.take("t")
      #expect(ToolbarPart.hint(for: model) == words.hints(.text))
      hand.click(hand.onPage(0, 300, 580))
      #expect(ToolbarPart.hint(for: model) == words.moments(.typing))
      hand.press(.escape)
      model.beginCropping()
      #expect(ToolbarPart.hint(for: model) == words.moments(.cropping))
    }
  }

  @Test("With Match the page the options say what will be written, and only what was chosen stays without it")
  func optionsSayWhatIsWritten() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.readWords()
      let usual = try #require(model.texts.words(on: desk.pages[0]).usualStyle)
      let family = CTFontCopyFamilyName(CTFontCreateWithName(usual.regular as CFString, 12, nil)) as String
      let before = model.inHand.text
      desk.take("t")
      desk.set { $0.text.matches = true }
      let shown = model.options.text
      #expect(shown.matches && shown.font == family && shown.colour == nil)
      #expect(shown.size == Int(DocumentModel.size(like: usual).rounded()))
      desk.set { $0.text.colour = .black }
      #expect(model.options.text.colour == .black && model.options.text.font == family)
      desk.set { $0.text.matches = false }
      #expect(model.options.text.font == before.font && model.options.text.size == before.size)
      // And that is what is written.
      desk.set { $0.text.font = "Georgia" }
      hand.click(hand.onPage(0, 300, 580))
      hand.type("Hello")
      hand.press(.escape)
      let note = try #require(desk.marks().last?.note)
      #expect(note.look?.font?.hasPrefix("Georgia") == true && note.size == CGFloat(before.size))
    }
  }

  @Test("The bar says which page is in view, leads to any other, and has arrows for one page at a time")
  func pageInTheBar() async throws {
    try await Desk.report(3, size: Measure.openingWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let words = Words.current.bar
      let place = try #require(hand.frame(of: words.page))
      #expect(hand.frame(of: words.nextPage) == nil)
      #expect(hand.press(words.page) && model.sheet == .goToPage)
      hand.press(.escape)
      hand.controller.show(.one)
      hand.settle(0.5)
      #expect(hand.press(words.nextPage) && hand.wait { model.currentPage == desk.pages[1].id })
      #expect(hand.press(words.previousPage) && hand.wait { model.currentPage == desk.pages[0].id })
      hand.window.setContentSize(CGSize(width: 1000, height: 700))
      hand.settle(0.3)
      if !model.pagesAreSeen { model.switchPages() }
      hand.settle(0.5)
      #expect(hand.frame(of: words.page) == nil, "the small pages say it")
      model.switchPages()
      hand.settle(0.5)
      #expect(hand.frame(of: words.page)?.height == place.height)
    }
    try await Desk.work(.nothing) { desk in
      try #require(desk.hand.open(desk.files.add(Scans.file([["One page"]]), named: "One.pdf")))
      #expect(desk.pages.count == 1 && desk.hand.frame(of: Words.current.bar.page) == nil)
    }
  }
}
