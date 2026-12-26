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
