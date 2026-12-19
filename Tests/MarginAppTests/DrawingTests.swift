import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  @Test("Ink goes where the pointer went")
  func ink() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      let way = (0...40).map { CGPoint(x: 100 + Double($0) * 4, y: 200 + 20 * sin(Double($0) / 4)) }
      desk.hand.drag(way.map { desk.hand.onPage(0, $0.x, $0.y) })
      let mark = try #require(desk.marks().first)
      guard case .pen(let stroke) = mark.kind else { return #expect(Bool(false), "not a pen line") }
      #expect(desk.model.packet.undoName == "Draw")
      // Pages are measured from their foot.
      for place in [way[0], way[40]] {
        let onPage = CGPoint(x: place.x, y: 792 - place.y)
        #expect(stroke.points.contains { $0.isNear(onPage, within: 0.6) })
      }
      #expect(way.allSatisfy { mark.distance(to: CGPoint(x: $0.x, y: 792 - $0.y)) < 1.5 })
    }
  }

  @Test("While drawing, the line is on the screen before the button is let go")
  func liveInk() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 100, 200))
      for step in 1...12 {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 100 + Double(step) * 8, 200))
      }
      let live = try #require(
        desk.desk.pageLayers[desk.pages[0].id]?.live.sublayers?.first as? InkLayer)
      let end = try #require(live.path?.boundingBoxOfPath.maxX)
      // As far as the pointer, and a little further: where it will be when this is seen.
      #expect(end >= 195.5 && end <= 196 + InkForesight.farthest)
      #expect(desk.marks().isEmpty)
      desk.hand.press(.escape)
      #expect(desk.desk.pageLayers[desk.pages[0].id]?.live.sublayers?.isEmpty != false)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 196, 200))
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo)
    }
  }

  @Test("A rough shape becomes a clean one when the pointer rests, and only then")
  func resting() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      let circle = Writing.roughCircle(in: CGRect(x: 170, y: 374, width: 160, height: 32)).map {
        desk.hand.onPage(0, $0.x, $0.y)
      }
      desk.hand.drag(circle)
      desk.hand.drag(circle, rest: 0.6)
      let arrow = Writing.roughArrow(from: CGPoint(x: 434, y: 410), to: CGPoint(x: 343, y: 393))
      desk.hand.drag(arrow.map { desk.hand.onPage(0, $0.x, $0.y) }, rest: 0.6)
      let kinds = desk.marks().map(\.spokenName)
      #expect(kinds == ["Drawing", "Circle", "Arrow"])
      #expect(desk.model.packet.undoName == "Draw Arrow")
    }
  }

  @Test("The shapes of the strip above the tray", arguments: DrawShape.allCases)
  func shapes(shape: DrawShape) async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      var options = desk.model.options
      options.draw.shape = shape
      options.draw.width = .thick
      desk.model.setOptions(options)
      desk.hand.drag(from: desk.hand.onPage(0, 100, 200), to: desk.hand.onPage(0, 220, 260))
      let mark = try #require(desk.marks().first)
      #expect(mark.width == desk.model.options.draw.lineWidth)
      switch (shape, mark.kind) {
      case (.pen, .pen), (.arrow, .arrow), (.box, .box), (.circle, .circle):
        #expect(mark.ink == .pencil)
      case (.highlighter, .highlighter): #expect(mark.ink == .yellow)
      default: #expect(Bool(false), "\(shape) made \(mark.kind)")
      }
    }
  }

  @Test("A click on the page draws nothing")
  func click() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.hand.click(desk.hand.onPage(0, 300, 300))
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo)
    }
  }

  // MARK: Marks that are there

  @Test("A mark can be taken hold of, moved, resized, restyled, duplicated and deleted")
  func changing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      var options = desk.model.options
      options.draw.shape = .box
      desk.model.setOptions(options)
      desk.hand.drag(from: desk.hand.onPage(0, 100, 200), to: desk.hand.onPage(0, 200, 260))
      desk.hand.click(desk.hand.onPage(0, 100, 230))
      let id = try #require(desk.model.selectedMark)
      @MainActor func frame() -> CGRect { desk.pages[0][id]?.frame ?? .null }
      #expect(frame().isNear(CGRect(x: 100, y: 532, width: 100, height: 60)))

      desk.hand.drag(from: desk.hand.onPage(0, 150, 230), to: desk.hand.onPage(0, 180, 250))
      #expect(frame().isNear(CGRect(x: 130, y: 512, width: 100, height: 60)))
      #expect(desk.model.packet.undoName == "Move Box")

      desk.hand.drag(from: desk.hand.onPage(0, 230, 280), to: desk.hand.onPage(0, 260, 320))
      #expect(frame().isNear(CGRect(x: 130, y: 472, width: 130, height: 100)))
      #expect(desk.model.packet.undoName == "Resize Box")

      var style = desk.model.options
      style.draw.colour = .blue
      style.draw.width = .thick
      desk.model.setOptions(style)
      #expect(desk.pages[0][id]?.ink == .blue && desk.pages[0][id]?.width == 4)

      for _ in 0..<3 { desk.hand.press(.right) }
      desk.hand.press(.up, flags: .shift)
      #expect(frame().isNear(CGRect(x: 133, y: 482, width: 130, height: 100)))
      // Pressing the arrows quickly is one step.
      desk.hand.command("z")
      #expect(frame().isNear(CGRect(x: 130, y: 472, width: 130, height: 100)))

      desk.hand.command("d")
      #expect(desk.marks().count == 2 && desk.model.selectedMark != id)
      desk.hand.press(.delete)
      #expect(desk.marks().map(\.id) == [id])
      #expect(desk.model.selectedMark == nil)
      while desk.model.packet.canUndo { desk.hand.command("z") }
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("Escape lets go step by step")
  func escape() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(0, 100, 200), to: desk.hand.onPage(0, 260, 200))
      desk.hand.click(desk.hand.onPage(0, 180, 200))
      #expect(desk.model.selectedMark != nil)
      desk.hand.press(.escape)
      #expect(desk.model.selectedMark == nil && desk.model.tool == .draw)
      desk.hand.press(.escape)
      #expect(desk.model.tool == nil)
    }
  }

  @Test("Escape during a drag puts the mark back")
  func escapeDuringDrag() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.add(.box(CGRect(x: 100, y: 500, width: 80, height: 60)), to: desk.pages[0].id)
      desk.model.select(desk.marks()[0].id)
      let before = desk.marks()
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 140, 262))
      desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, 240, 300))
      #expect(desk.marks() != before)
      desk.hand.press(.escape)
      #expect(desk.marks() == before)
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 240, 300))
      #expect(desk.marks() == before)
    }
  }

  @Test("The letters of the tools, and the numbers in the menu")
  func letters() async throws {
    try await Desk.work(.agreement) { desk in
      for (letter, tool) in [("d", TrayTool.draw), ("t", .text), ("f", .fill), ("b", .blackOut)] {
        desk.hand.type(letter)
        #expect(desk.model.tool == tool)
      }
      desk.hand.command("1")
      #expect(desk.model.tool == .draw)
      #expect(desk.hand.choose("No Tool"))
      #expect(desk.model.tool == nil)
    }
  }

  // MARK: Guessing ahead

  @Test("The guess goes on in the same direction, and not after a pause or round a corner")
  func foresight() {
    var line = InkForesight()
    for step in 0..<4 { line.add(CGPoint(x: Double(step) * 3, y: 0), at: Double(step) / 120) }
    let next = line.next
    #expect(next.map { $0.isNear(CGPoint(x: 9 + 3 * 120 * 0.012, y: 0), within: 0.01) } == true)

    var pause = line
    pause.add(CGPoint(x: 12, y: 0), at: 2)
    #expect(pause.next == nil)

    var corner = line
    corner.add(CGPoint(x: 9, y: 4), at: 4.0 / 120)
    corner.add(CGPoint(x: 6, y: 6), at: 5.0 / 120)
    #expect(corner.next == nil)

    var quick = InkForesight()
    for step in 0..<4 { quick.add(CGPoint(x: Double(step) * 90, y: 0), at: Double(step) / 120) }
    #expect((quick.next?.x ?? 0) - 270 <= InkForesight.farthest + 0.01)
  }
}

extension CGRect {
  func isNear(_ other: CGRect, within distance: CGFloat = 1) -> Bool {
    abs(minX - other.minX) <= distance && abs(minY - other.minY) <= distance
      && abs(maxX - other.maxX) <= distance && abs(maxY - other.maxY) <= distance
  }
}
