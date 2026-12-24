import AppKit
import DeskKit
import MarginCore
@testable import MarginUI
import Testing

@testable import MarginApp

// Windows of every size: the paper and what stands beside it.

extension WindowTests {
  /// Where the paper can be seen, where the margin is, and everything else that stands at the sides, in the window.
  @MainActor
  struct Sides {
    let paper: CGRect
    let margin: CGRect?
    let others: [CGRect]
    let window: CGRect

    init(_ hand: Hand) throws {
      let stage = try #require(hand.controller.stage)
      let clip = hand.desk.scrollView.contentView
      let sheets = hand.desk.currentLayout.sheets.map { hand.desk.view.convert($0.frame, to: nil) }
      let seen = clip.convert(clip.bounds, to: nil)
      paper = sheets.map { $0.intersection(seen) }.filter { !$0.isNull }.reduce(.null) { $0.union($1) }
      func frame(_ view: NSView?) -> CGRect? { view.flatMap { $0.isHidden ? nil : $0.convert($0.bounds, to: nil) } }
      var margin = frame(hand.desk.scrollView.subviews.first { $0 is OverlayHost<MarginPart> })
      // The arrows are meant to reach over the edge of the paper.
      margin?.origin.x += Measure.arrowReach
      margin?.size.width -= Measure.arrowReach
      self.margin = hand.model.marginIsOpen ? margin : nil
      others = [
        hand.model.yoursIsOpen ? frame(stage.subviews.first { $0 is OverlayHost<YoursPart> }) : nil,
        frame(
          stage.subviews.first { $0 is OverlayHost<StripPart> && ($0 as? OverlayHost<StripPart>)?.takesAll == true }),
      ].compactMap { $0 }
      window = CGRect(origin: .zero, size: hand.window.frame.size)
    }

    /// What is wrong with it, in words.
    var faults: [String] {
      var faults: [String] = []
      let parts = others + [margin].compactMap { $0 }
      for (index, part) in parts.enumerated() {
        if part.intersection(paper.insetBy(dx: 1, dy: 1)).width > 1 { faults.append("\(part) lies over \(paper)") }
        if part.minX < -1 || part.maxX > window.maxX + 1 || part.minY < -1 { faults.append("\(part) is cut off") }
        for other in parts[(index + 1)...] where part.intersection(other).width > 1 {
          faults.append("\(part) lies over \(other)")
        }
      }
      return faults
    }
  }

  @Test("Nothing lies over the paper when the window gets narrow, at a size that somebody chose")
  func narrowWindow() async throws {
    try await Desk.work(.form) { desk in
      let hand = desk.hand
      hand.window.setContentSize(CGSize(width: 1440, height: 1000))
      desk.desk.setZoom(1.25)
      hand.window.setContentSize(CGSize(width: 900, height: 1000))
      hand.settle(0.5)
      #expect(desk.desk.place.zoom == 1.25 && desk.model.marginIsOpen)
      let faults = try Sides(hand).faults
      #expect(faults.isEmpty, "\(faults)")
    }
  }

  /// Whether every edge of the first page can be scrolled to a place where nothing lies over it.
  private func reachesEveryEdge(_ desk: DeskController) -> Bool {
    let (frame, start) = (desk.layout.sheets[0].frame, desk.origin)
    defer { desk.scroll(to: start) }
    return [
      CGPoint(x: frame.minX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.minY),
      CGPoint(x: frame.minX, y: frame.maxY), CGPoint(x: frame.maxX, y: frame.maxY),
    ].allSatisfy { corner in
      desk.scroll(to: CGPoint(x: corner.x - desk.viewport.width / 2, y: corner.y - desk.viewport.height / 2))
      return desk.visible.insetBy(dx: -1, dy: -1).contains(corner)
    }
  }

  @Test(
    "In every size of window nothing lies over the paper, nothing is cut off and all of the page can be reached",
    arguments: [900.0, 1000, 1100, 1280, 1440, 1728, 2505])
  func everySize(width: CGFloat) async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      for height in [600.0, 800, 1000, 1303] {
        hand.window.setContentSize(CGSize(width: width, height: height))
        hand.settle(0.02)
        for tool in ToolbarTool.allCases {
          let frame = hand.frame(of: tool.name)
          #expect(
            frame.map { CGRect(origin: .zero, size: hand.window.frame.size).contains($0) } == true,
            "\(tool.name) at \(width): \(String(describing: frame))")
        }
        for zoom in [nil, 0.75, 1.25, 2] as [Double?] {
          if let zoom { desk.desk.setZoom(zoom) } else { desk.desk.show(.window) }
          hand.wait { !desk.desk.isMoving }
          for (margin, yours, pages) in [
            (true, false, true), (true, true, true), (true, true, false), (true, false, false), (false, false, false),
            (false, true, false), (false, true, true), (false, false, true),
          ] {
            if model.marginIsOpen != margin { model.switchMargin() }
            if model.yoursIsOpen != yours { model.switchYours() }
            (model.pagesAreOpen, desk.desk.view.needsLayout) = (pages, true)
            hand.settle(0.005)
            hand.controller.stage?.needsLayout = true
            hand.controller.stage?.layoutSubtreeIfNeeded()
            let place = "\(width) x \(height), \(String(describing: zoom)), \((margin, yours, pages))"
            let faults = try Sides(hand).faults
            #expect(faults.isEmpty, "\(place): \(faults)")
            #expect(self.reachesEveryEdge(desk.desk), "\(place)")
            let layout = desk.desk.layout
            if let zoom {
              #expect(desk.desk.place.zoom == zoom, "\(place): it was chosen")
            } else {
              #expect(!layout.marginStands && layout.size.width <= layout.viewport.width, "\(place)")
              #expect(desk.desk.place.zoom >= 0.5, "\(place)")
            }
            #expect(yours || model.pagesAreSeen == pages, "\(place)")
          }
        }
      }
    }
  }

  @Test("While the window is dragged to another size the page goes with it, and gets its size back")
  func draggedWindow() async throws {
    try await Desk.work(.form) { desk in
      let hand = desk.hand
      hand.window.setContentSize(CGSize(width: 1440, height: 1000))
      hand.settle(0.2)
      let before = desk.desk.place.zoom
      var sizes: Set<Double> = []
      // Slowly, and then in jumps.
      let widths =
        Array(stride(from: 1440.0, through: 900, by: -12)) + Array(stride(from: 900.0, through: 1440, by: 12))
        + [900, 1280, 905, 1440]
      for width in widths {
        hand.window.setContentSize(CGSize(width: width, height: 1000 - (1440 - width) / 2))
        hand.window.contentView?.layoutSubtreeIfNeeded()
        let faults = try Sides(hand).faults
        #expect(faults.isEmpty, "\(width): \(faults)")
        let layout = desk.desk.layout
        #expect(!layout.marginStands && layout.size.width <= layout.viewport.width, "\(width)")
        sizes.insert(desk.desk.place.zoom)
      }
      #expect(sizes.count > 20 && desk.desk.place.zoom == before)

      // At a size that somebody chose nothing but the room for it is different.
      desk.desk.setZoom(1.25)
      let seen = stride(from: 1440.0, through: 900, by: -20).map { width in
        hand.window.setContentSize(CGSize(width: width, height: 1000))
        hand.window.contentView?.layoutSubtreeIfNeeded()
        #expect((try? Sides(hand).faults) == [] && desk.desk.place.zoom == 1.25, "\(width)")
        return desk.desk.layout.marginStands
      }
      #expect(seen.first == false && seen.last == true)
      desk.desk.show(.window)
      hand.wait { !desk.desk.isMoving }
      #expect(desk.desk.place.zoom < 1 && !desk.desk.layout.marginStands)
      // Also if it changes while the pages are on their way to their size.
      desk.desk.setZoom(2)
      desk.desk.show(.window)
      hand.window.setContentSize(CGSize(width: 1000, height: 1000))
      hand.settle(0.6)
      #expect(!desk.desk.layout.marginStands && desk.desk.place.zoom == Double(desk.desk.zoom(by: .comfortable)))
    }
  }

  @Test("Wide paper can be scrolled to its right edge beside the margin, which then only comes nearer to nothing")
  func besideStandingMargin() async throws {
    try await Desk.work(.form, size: CGSize(width: 900, height: 900)) { desk in
      let (hand, desk, view) = (desk.hand, desk.desk, desk.desk.scrollView)
      desk.setZoom(2)
      hand.settle(0.2)
      let margin = try #require(view.subviews.first { $0 is OverlayHost<MarginPart> })
      #expect(
        desk.place.marginStands && margin.frame.maxX == view.bounds.width && margin.frame.height == view.bounds.height)
      #expect(desk.viewport.width == view.bounds.width - Measure.margin)
      for _ in 1...4 { hand.scroll(0, across: 5_000) }
      hand.settle(0.3)
      #expect(desk.origin.x == desk.layout.paperRight - desk.viewport.width)
      let edge = desk.origin
      // Laid out once more it stays where it is.
      hand.window.setContentSize(CGSize(width: 900, height: 880))
      hand.settle(0.1)
      #expect(abs(desk.origin.x - edge.x) < 1)
      // A wheel over the margin scrolls the paper.
      hand.scroll(120, at: CGPoint(x: 800, y: 600))
      #expect(desk.origin.y > edge.y)
      // With a mouse the scrollers end with the paper.
      view.scrollerStyle = .legacy
      hand.settle(0.2)
      let (down, across) = (try #require(view.verticalScroller), try #require(view.horizontalScroller))
      let left = view.bounds.width - Measure.margin
      #expect(down.frame.maxX == left && across.frame.maxX <= left && !across.isHidden)
      #expect(desk.viewport.width == left - down.frame.width && desk.place.marginLeft == left)
      #expect(try Sides(hand).faults.isEmpty)
      // Smaller pages have the margin beside them again, and the scrollers go back to the edge.
      desk.setZoom(0.6)
      hand.settle(0.2)
      #expect(!desk.place.marginStands && down.frame.maxX == view.bounds.width)
    }
  }

  @Test("What is level with the paper, dropped on it, held at its edge or read aloud knows where the paper ends")
  func besideNarrowPaper() async throws {
    try await Desk.work(.form, size: CGSize(width: 900, height: 900)) { desk in
      let (hand, model, controller) = (desk.hand, desk.model, desk.desk)
      controller.setZoom(1.25)
      hand.settle(0.3)
      let edge = controller.scrollView.convert(CGPoint(x: controller.place.marginLeft, y: 0), to: nil).x
      #expect(edge == 604)
      // Under the margin there is no paper, for nothing that is dropped or pressed there.
      #expect(
        controller.paper(at: CGPoint(x: edge - 4, y: 400)) != nil
          && controller.paper(at: CGPoint(x: edge + 4, y: 400)) == nil)
      // A blank on the far side comes into view beside the margin, level with its note.
      let place = try #require(model.allBlanks.first { $0.blank.name == "Phone" })
      model.goToBlank(place.place)
      hand.wait { !controller.isMoving }
      hand.settle(0.2)
      let area = try #require(controller.sheet(of: place.place.page)).onDesk(place.blank.area)
      #expect(controller.visible.maxX >= area.midX && controller.origin.x > 0)
      let note = try #require(controller.margin.notes.first { $0.title == "Phone" })
      #expect(abs(note.anchor - (area.midY - controller.layout.paperTop)) < 1)
      // VoiceOver is told of what can be seen of the page, and of nothing under the margin.
      let page = try #require(controller.accessibility.elements.first)
      let frame = hand.window.convertFromScreen(page.accessibilityFrame())
      #expect(frame.maxX <= edge + 1, "\(frame)")
      // Something that is held at the edge of the paper scrolls it.
      model.endTyping()
      controller.scroll(to: .zero)
      desk.take("b")
      hand.mouse(.leftMouseDown, CGPoint(x: 450, y: 700))
      hand.mouse(.leftMouseDragged, CGPoint(x: 500, y: 700))
      hand.mouse(.leftMouseDragged, CGPoint(x: edge - 2, y: 700))
      #expect(hand.wait(3) { controller.origin.x > 20 })
      hand.mouse(.leftMouseUp, CGPoint(x: edge - 2, y: 700))
    }
  }

  @Test(
    "Filled in at once the view flies beside the margin, and the margin goes when it has nothing left to say",
    arguments: Movement.allCases)
  func nothingLeft(_ movement: Movement) async throws {
    try await Desk.work(.form, movement, size: CGSize(width: 900, height: 900)) { desk in
      let (hand, model, controller) = (desk.hand, desk.model, desk.desk)
      controller.setZoom(1.25)
      hand.settle(0.3)
      model.useTheRest()
      #expect(hand.wait(5) { movement == .still ? !desk.marks().isEmpty : controller.closeUp != nil })
      #expect(
        controller.margin.isLevel == (movement == .still), "no arrow points at a place that is somewhere else now")
      #expect(try controller.layout.marginStands && Sides(hand).faults.isEmpty)
      #expect(hand.wait(20) { !model.isWalking && controller.closeUp == nil })
      #expect(controller.margin.isLevel && model.marginIsOpen && model.waitingCount > 0, "something still waits")
      @MainActor func finish() {
        model.ignore(model.allBlanks.map(\.place))
        hand.settle(0.4)
      }
      finish()
      #expect(model.waitingCount == 0 && !model.marginIsOpen && controller.place.marginLeft > 604)
      hand.command("z")
      #expect(hand.wait { model.marginIsOpen }, "something waits again")
      // The blank that is written in keeps it, so that the paper doesn't go aside under the hand.
      let last = try #require(model.allBlanks.first { model.waits($0.blank, at: $0.place) })
      model.ignore(model.allBlanks.map(\.place).filter { $0 != last.place })
      model.goToBlank(last.place)
      model.useSuggestion(at: last.place, "Cat")
      model.goToBlank(last.place)
      hand.settle(0.2)
      #expect(model.marginIsOpen && model.activeBlank == last.place)
      model.endTyping()
      #expect(hand.wait { !model.marginIsOpen })
      // Opened by hand it stays.
      model.switchMargin()
      hand.settle(0.3)
      #expect(model.marginIsOpen && controller.layout.marginStands)
    }
    // Where it takes nothing from the paper nothing moves with the last blank.
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let before = desk.desk.layout.sheets[0].frame
      for place in model.allBlanks.map(\.place) { model.ignore(place) }
      hand.settle(0.4)
      #expect(model.waitingCount == 0 && model.marginIsOpen && desk.desk.layout.sheets[0].frame == before)
    }
  }

  @Test("Where there is no room for the pages and the saved things, opening one closes the other")
  func oneAtTheLeft() async throws {
    try await Desk.work(.form, size: Measure.smallestWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let stage = try #require(hand.controller.stage)
      #expect(model.pagesAreSeen && stage.left == PagesSize.usual.strip)
      #expect(hand.press("Yours") && hand.wait { stage.left == SavedColumn.width })
      #expect(!model.pagesAreSeen && desk.desk.place.zoom >= 0.5)
      #expect(hand.press("Pages") && hand.wait { stage.left == PagesSize.usual.strip })
      #expect(model.pagesAreSeen && !model.yoursIsOpen)
      // With more room both are there.
      hand.window.setContentSize(CGSize(width: 1440, height: 900))
      #expect(hand.press("Yours") && hand.wait { stage.left == PagesSize.usual.strip + SavedColumn.width })
      hand.window.setContentSize(Measure.smallestWindow)
      #expect(hand.wait { stage.left == SavedColumn.width })
      hand.window.setContentSize(CGSize(width: 1440, height: 900))
      #expect(hand.wait { stage.left == PagesSize.usual.strip + SavedColumn.width })
    }
  }

  @Test("A double click on the number gives the size back to the window, and one click only opens the sizes")
  func doubleClickOnTheNumber() async throws {
    try await Desk.work(.form) { desk in
      let (hand, controller) = (desk.hand, desk.desk)
      let before = controller.place.zoom
      MenuAnchor.onShow = { _ in }
      defer { (MenuAnchor.onShow, MenuAnchor.onClicked) = (nil, nil) }
      controller.setZoom(2)
      MenuAnchor.onClicked = { false }
      #expect(hand.press("Zoom") && controller.place.zoom == 2)
      MenuAnchor.onClicked = { true }
      #expect(hand.press("Zoom") && hand.wait { !controller.isMoving && abs(controller.place.zoom - before) < 0.001 })
      hand.window.setContentSize(Measure.smallestWindow)
      #expect(hand.wait { controller.place.zoom < before }, "it goes with the window again")
    }
    #expect(!ZoomControl.isDouble(after: 2) && ZoomControl.isDouble(after: 0.05))
  }
}
