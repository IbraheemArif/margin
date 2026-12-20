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

  @Test("Everything that can be drawn with", arguments: DrawShape.allCases)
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
      case (.pen, .pen), (.arrow, .arrow), (.box, .box), (.circle, .circle), (.line, .line), (.star, .figure),
        (.hexagon, .figure), (.bubble, .figure):
        #expect(mark.ink == .pencil)
      case (.highlighter, .highlighter): #expect(mark.ink == .yellow)
      default: #expect(Bool(false), "\(shape) made \(mark.kind)")
      }
    }
  }

  @Test("A shape can be dashed and filled, before and after it is drawn, and is taken by its inside then")
  func fillAndDashes() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set {
        $0.draw.shape = .bubble
        $0.draw.fill = .yellow
        $0.draw.isDashed = true
      }
      desk.hand.drag(from: desk.hand.onPage(0, 100, 200), to: desk.hand.onPage(0, 260, 320))
      let mark = try #require(desk.marks().first)
      #expect(mark.fill != nil && mark.dashes != nil && mark.spokenName == "Speech bubble")
      #expect(desk.model.packet.undoName == "Draw Speech Bubble")
      desk.hand.press(.escape)
      desk.hand.click(desk.hand.onPage(0, 180, 250))
      #expect(desk.model.selectedMark == mark.id, "its inside is a part of it")
      #expect(desk.model.options.draw.fill == .yellow && desk.model.options.draw.isDashed)
      desk.set { $0.draw.fill = .none }
      desk.set { $0.draw.isDashed = false }
      #expect(desk.marks().first?.fill == nil && desk.marks().first?.dashes == nil)
      desk.hand.command("z")
      desk.hand.command("z")
      #expect(desk.marks().first == mark)
      // It goes round with the page, and back.
      desk.model.turnPages([desk.pages[0].id])
      let turned = try #require(desk.marks().first)
      #expect(abs(turned.frame.width - mark.frame.height) < 0.01)
      desk.hand.command("z")
      #expect(desk.marks().first == mark)
      // A copy of it has the same.
      desk.model.select(mark.id)
      desk.hand.command("d")
      #expect(desk.marks().count == 2 && desk.marks()[1].fill == mark.fill && desk.marks()[1].isDashed == true)
    }
  }

  @Test("A click with the pen leaves a dot, also close to a line, and one on the line picks it")
  func dots() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(0, 300, 240), to: desk.hand.onPage(0, 300, 260))
      desk.hand.click(desk.hand.onPage(0, 300, 234))
      #expect(desk.marks().count == 2 && desk.model.selectedMarks.isEmpty)
      let dot = try #require(desk.marks().last)
      #expect(dot.spokenName == "Drawing" && desk.model.packet.undoName == "Draw")
      #expect(CGPoint(x: dot.frame.midX, y: dot.frame.midY).isNear(CGPoint(x: 300, y: 558)))
      #expect(dot.frame.width < 3 && dot.frame.width > 2)
      desk.hand.click(desk.hand.onPage(0, 300, 250))
      #expect(desk.marks().count == 2 && desk.model.selectedMark == desk.marks()[0].id)
    }
  }

  @Test("A click with a shape draws nothing", arguments: [DrawShape.arrow, .box, .circle])
  func clickWithShape(shape: DrawShape) async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = shape }
      desk.hand.click(desk.hand.onPage(0, 300, 300))
      // A hand that slips a little, and one that goes exactly sideways.
      desk.hand.drag(from: desk.hand.onPage(0, 300, 300), to: desk.hand.onPage(0, 303, 303))
      if shape != .arrow {
        desk.hand.drag(from: desk.hand.onPage(0, 300, 300), to: desk.hand.onPage(0, 400, 300))
      }
      #expect(desk.marks().isEmpty && !desk.model.packet.canUndo && desk.model.message == nil)
    }
  }

  @Test("Going on after a rest goes on with the drawing as it was")
  func pausing() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      let corners = [(100, 200), (200, 200), (200, 260), (100, 260), (100, 206)]
        .map { CGPoint(x: $0.0, y: $0.1) }
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 100, 200))
      for (from, to) in zip(corners, corners.dropFirst()) {
        for step in 1...12 {
          let t = CGFloat(step) / 12
          desk.hand.mouse(
            .leftMouseDragged,
            desk.hand.onPage(0, from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t))
        }
        // The hand stops at the first corner, to aim.
        if to == corners[1] {
          desk.hand.settle(0.6)
          let gesture = desk.desk.gesture as? InkGesture
          #expect(gesture?.isClean == true, "what it would be is shown")
        }
      }
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 100, 206))
      desk.hand.settle()
      let mark = try #require(desk.marks().first)
      guard case .pen = mark.kind else { return #expect(Bool(false), "it became \(mark.kind)") }
      for corner in corners {
        #expect(mark.distance(to: CGPoint(x: corner.x, y: 792 - corner.y)) < 1.5)
      }
      #expect(desk.marks().count == 1)
    }
  }

  @Test("Undo gives back the drawing that was tidied, and then takes it away")
  func undoingTidying() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      let circle = Writing.roughCircle(in: CGRect(x: 170, y: 374, width: 160, height: 32))
      desk.hand.drag(circle.map { desk.hand.onPage(0, $0.x, $0.y) }, rest: 0.6)
      #expect(desk.marks().map(\.spokenName) == ["Circle"])
      desk.hand.command("z")
      #expect(desk.marks().map(\.spokenName) == ["Drawing"])
      let mark = try #require(desk.marks().first)
      #expect(circle.allSatisfy { mark.distance(to: CGPoint(x: $0.x, y: 792 - $0.y)) < 1.5 })
      desk.hand.command("z")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("A free highlight that is held still becomes straight and stays see-through")
  func restingHighlighter() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      desk.hand.drag(
        (0...30).map { desk.hand.onPage(0, 200 + Double($0) * 4, 220 + sin(Double($0))) }, rest: 0.6
      )
      let mark = try #require(desk.marks().first)
      guard case .highlighter(let stroke) = mark.kind else {
        return #expect(Bool(false), "it became \(mark.kind)")
      }
      #expect(stroke.points.count == 2 && mark.ink == .yellow && mark.width == 14)
      #expect(desk.marks().count == 1)
    }
  }

  @Test("What is drawn past the edge of the paper, or begins beside it, lies on it whole")
  func edges() async throws {
    try await Desk.work(.agreement) { desk in
      let paper = CGRect(x: 0, y: 0, width: 612, height: 792)
      desk.take("d")
      desk.set { $0.draw.shape = .box }
      desk.hand.drag(from: desk.hand.onPage(0, 560, 200), to: desk.hand.onPage(0, 640, 260))
      desk.hand.drag(
        from: desk.hand.onPage(0, 560, 300), to: desk.hand.onPage(0, 640, 420), flags: .shift)
      desk.hand.drag(
        from: desk.hand.onPage(0, 590, 520), to: desk.hand.onPage(0, 530, 560), flags: .option)
      desk.hand.drag(from: desk.hand.onPage(0, -8, 300), to: desk.hand.onPage(0, 90, 340))
      let frames = desk.marks().map(\.frame)
      try #require(frames.count == 4)
      #expect(frames[0].isNear(CGRect(x: 560, y: 532, width: 52, height: 60)))
      #expect(abs(frames[1].width - frames[1].height) < 0.1 && frames[1].maxX > 611, "even")
      #expect(frames[2].isNear(CGRect(x: 568, y: 232, width: 44, height: 80)))
      #expect(frames[3].isNear(CGRect(x: 0, y: 452, width: 90, height: 40)))
      desk.set { $0.draw.shape = .pen }
      desk.hand.drag(from: desk.hand.onPage(0, -8, 400), to: desk.hand.onPage(0, 60, 430))
      desk.set { $0.draw.shape = .arrow }
      desk.hand.drag(
        from: desk.hand.onPage(0, 500, 100), to: desk.hand.onPage(0, 700, 104), flags: .shift)
      desk.take("b")
      desk.desk.scroll(to: CGPoint(x: 0, y: 400))
      desk.set { $0.blackOut = .area }
      desk.hand.drag(from: desk.hand.onPage(0, -8, 740), to: desk.hand.onPage(0, 60, 788))
      #expect(desk.marks().count == 7)
      #expect(desk.marks().allSatisfy { paper.insetBy(dx: -1, dy: -1).contains($0.frame) })
      #expect(desk.marks().last?.frame.minX == 0)
    }
  }

  @Test("The pen, the highlighter and the shapes each keep their colour and width")
  func inks() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("d")
      desk.set { $0.draw.colour = .black }
      desk.set { $0.draw.width = .thick }
      desk.set { $0.draw.shape = .highlighter }
      #expect(desk.model.options.draw == DrawOptions(shape: .highlighter, colour: .yellow))
      desk.set { $0.draw.colour = .blue }
      desk.set { $0.draw.shape = .box }
      #expect(desk.model.options.draw == DrawOptions(shape: .box))
      desk.set { $0.draw.width = .thin }
      desk.set { $0.draw.shape = .highlighter }
      #expect(desk.model.options.draw.colour == .blue)
      desk.set { $0.draw.shape = .circle }
      #expect(desk.model.options.draw == DrawOptions(shape: .circle, width: .thin), "all shapes have one together")
      desk.set { $0.draw.shape = .pen }
      #expect(desk.model.options.draw == DrawOptions(shape: .pen, width: .thick, colour: .black))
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

      let corner = try desk.dot(.bottomRight)
      let way = desk.hand.onPage(0, 30, 40) - desk.hand.onPage(0, 0, 0)
      desk.hand.drag(from: corner, to: corner + way)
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
      // Sign says how to go on, and opens nothing.
      for tool in ToolbarTool.allCases {
        guard let key = tool.key else { continue }
        desk.hand.type(String(key))
        #expect(desk.model.litTool == tool && desk.model.sheet == nil, "\(tool)")
      }
      for (number, tool) in [ToolbarTool.fill, .text, .sign, .date, .highlight, .note, .draw].enumerated() {
        desk.hand.command("\(number + 1)")
        #expect(desk.model.litTool == tool, "\(tool)")
        desk.model.closeSheet()
      }
      #expect(desk.hand.choose("Select"))
      #expect(desk.model.tool == nil && desk.model.litTool == .select)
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
