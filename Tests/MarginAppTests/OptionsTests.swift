import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// The options in the toolbar. They are about the marks that are selected, or else about the tool.
extension WindowTests {
  private static func arrow(_ y: CGFloat = 500) -> Mark {
    Mark(
      .arrow(from: CGPoint(x: 100, y: y), to: CGPoint(x: 200, y: y)), ink: .pencil,
      width: LineWidth.medium.points)
  }

  @Test("Picking an old mark leaves the pen as it was")
  func pickingLeavesThePen() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(Self.arrow(), to: desk.pages[0].id)
      desk.take("d")
      desk.set {
        $0.draw.colour = .blue
        $0.draw.width = .thick
      }
      let pen = desk.model.options.draw
      desk.hand.click(desk.hand.onPage(0, 150, 292))
      #expect(desk.model.options.draw.colour == .rust && desk.model.options.draw.width == .medium)
      desk.hand.press(.delete)
      #expect(desk.model.options.draw == pen && desk.model.tool == .draw)
      desk.hand.drag(from: desk.hand.onPage(0, 300, 200), to: desk.hand.onPage(0, 360, 230))
      let mark = try #require(desk.marks().first)
      #expect(mark.spokenName == "Drawing" && mark.ink == .blue && mark.width == 4)
    }
  }

  @Test("The options show how the mark looks, also after Undo and Paste, and every press works")
  func optionsFollowTheMark() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(Self.arrow(), to: desk.pages[0].id)
      desk.hand.click(desk.hand.onPage(0, 150, 292))
      desk.set { $0.draw.colour = .blue }
      desk.hand.command("z")
      #expect(desk.model.options.draw.colour == .rust)
      desk.set { $0.draw.colour = .blue }
      #expect(desk.marks()[0].ink == .blue)

      desk.hand.command("c")
      desk.hand.command("7")
      desk.set { $0.draw.shape = .highlighter }
      desk.hand.command("v")
      #expect(desk.model.swatches == Swatch.standard)
      desk.set { $0.draw.width = .thick }
      #expect(desk.marks().last?.width == 4, "and not as wide as a highlighter")
    }
  }

  @Test("For a mark only options that change it are shown")
  func shownOptions() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(Self.arrow(), to: desk.pages[0].id)
      let words = Highlight([CGRect(x: 100, y: 400, width: 80, height: 12)])
      desk.model.add(Mark(.highlight(words)), to: desk.pages[0].id)
      desk.model.add(.blackout(CGRect(x: 300, y: 400, width: 80, height: 12)), to: desk.pages[0].id)
      let marks = desk.marks()
      desk.model.select(marks[0].id)
      #expect(desk.model.styledTool == .draw && desk.model.shownOptions == [.width, .colour])
      desk.hand.settle(0.5)
      #expect(desk.hand.frame(of: "Thick") != nil && desk.hand.frame(of: "Line and fill") != nil)
      #expect(desk.hand.frame(of: "Box") == nil, "it wouldn't become one")
      desk.model.select(marks[1].id)
      #expect(desk.model.shownOptions == [.colour] && desk.model.swatches == Swatch.forHighlighter)
      // What has no options of its own leaves those of the tool where they are.
      desk.take("b")
      desk.model.choose(.blackOut)
      desk.hand.click(desk.hand.onPage(0, 340, 386))
      #expect(desk.model.selectedMark == marks[2].id && desk.model.styledTool == .blackOut)
      desk.model.choose(nil)
      desk.model.select(marks[2].id)
      #expect(desk.model.styledTool == nil)
      desk.model.choose(.draw)
      #expect(desk.model.shownOptions == Set(DrawOption.allCases))
    }
  }

  @Test(
    "A white area has no line and no colour to choose, only Delete, and what White out covers while that is in hand")
  func optionsOfWhite() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let words = Words.current
      // The small pages have a button with this name as well.
      if model.pagesAreSeen { model.switchPages() }
      model.add(.whiteOut(CGRect(x: 300, y: 400, width: 80, height: 12), paper: .white), to: desk.pages[0].id)
      let white = try #require(desk.marks().last?.id)
      let colour = Swatch.standard[0].name
      for tool in [ToolbarTool.select, .whiteOut] {
        model.pickUp(tool)
        model.select(white)
        #expect(hand.wait { hand.frame(of: words.pages.delete) != nil }, "\(tool)")
        #expect(hand.wait { (hand.frame(of: words.tools.area) != nil) == (tool == .whiteOut) }, "\(tool)")
        #expect(hand.frame(of: LineWidth.thick.name) == nil && hand.frame(of: colour) == nil, "\(tool)")
      }
      // Together with something that has a colour, only that one gets another.
      model.add(Self.arrow(), to: desk.pages[0].id)
      model.selectedMarks = Set(desk.marks().map(\.id))
      let before = desk.marks()
      desk.set { $0.draw.colour = .blue }
      #expect(desk.marks().last?.ink == .blue && desk.marks().first == before.first)
      model.select(white)
      #expect(hand.press(words.pages.delete) && desk.marks().count == 1)
    }
  }

  @Test("Colours and widths change all marks that are selected, as one step")
  func styleOfSeveral() async throws {
    try await Desk.work(.agreement) { desk in
      for y in [500.0, 460, 420] { desk.model.add(Self.arrow(y), to: desk.pages[0].id) }
      desk.model.add(
        .blackout(CGRect(x: 300, y: 400, width: 80, height: 12)), to: desk.pages[0].id)
      desk.hand.click(desk.hand.onPage(0, 150, 292))
      desk.set { $0.draw.colour = .black }
      let before = desk.marks()
      for (x, y) in [(150.0, 332.0), (340, 386)] {
        desk.hand.click(desk.hand.onPage(0, x, y), flags: .command)
      }
      #expect(desk.model.selectedMarks.count == 3 && desk.model.styledTool == .draw)
      #expect(desk.model.options.draw.colour == nil, "they differ, so none is lit")
      desk.set { $0.draw.colour = .black }
      #expect(desk.marks().prefix(3).map(\.ink) == [.black, .black, .pencil])
      desk.set { $0.draw.width = .thin }
      #expect(desk.marks().prefix(3).map(\.width) == [1.4, 1.4, 2.3])
      #expect(desk.model.message == nil && desk.marks()[3] == before[3])
      desk.hand.command("z")
      desk.hand.command("z")
      #expect(desk.marks() == before)
    }
  }
}
