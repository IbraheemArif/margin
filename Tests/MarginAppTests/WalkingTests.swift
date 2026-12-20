import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// A press while things are written one after another, and how the paper makes room.
extension WindowTests {
  /// Where a box to tick is in the window, and the box.
  private func box(_ desk: Desk) throws -> (place: CGPoint, blank: BlankPlace) {
    let found = try #require(desk.model.allBlanks.first { $0.blank.kind == .tick })
    let area = found.blank.area
    return (desk.hand.onPage(0, area.midX, desk.pages[0].size.height - area.midY), found.place)
  }

  @Test("A press while everything is filled in only finishes it, wherever it is and whichever button")
  func pressWhileWalking() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model, state) = (desk.hand, desk.model, desk.hand.controller.state)
      let box = try box(desk)
      let word = try #require(hand.frame(of: "Pages"))
      let tool = try #require(hand.frame(of: "Draw"))
      model.take(.fillIn)
      #expect(hand.wait(20) { !model.isWalking && desk.desk.closeUp == nil })
      let count = desk.marks().count
      let before = (model.tool, model.activeBlank)
      #expect(count > 2)

      let middle = { (frame: CGRect) in CGPoint(x: frame.midX, y: frame.midY) }
      let margin = CGPoint(x: hand.window.frame.width - 120, y: 500)
      for (place, button) in [
        (box.place, NSEvent.EventType.leftMouseDown), (middle(word), .leftMouseDown), (middle(tool), .leftMouseDown),
        (margin, .leftMouseDown), (box.place, .rightMouseDown),
      ] {
        model.undo()
        #expect(desk.marks().isEmpty)
        model.take(.fillIn)
        #expect(hand.wait(5) { desk.desk.closeUp?.view.scale ?? 1 > 1.2 } && model.isWalking)
        hand.mouse(button, place)
        #expect(!model.isWalking && desk.desk.closeUp == nil && desk.marks().count == count)
        let isLeft = button == .leftMouseDown
        // The hand goes on a little before it lets go. Nobody hears of that either.
        hand.mouse(isLeft ? .leftMouseDragged : .rightMouseDragged, CGPoint(x: place.x + 30, y: place.y + 20))
        #expect(desk.desk.gesture == nil)
        hand.mouse(isLeft ? .leftMouseUp : .rightMouseUp, CGPoint(x: place.x + 30, y: place.y + 20))
        hand.settle(0.3)
        #expect(desk.marks().count == count && model.answer(in: box.blank) == nil && state.card == nil)
        #expect(model.remark == nil && !model.hasSelection && model.tool == before.0 && model.activeBlank == before.1)
      }
      // The next one is a press like any other.
      hand.click(box.place)
      #expect(model.answer(in: box.blank) != nil)
    }
  }

  @Test("The same is true after the last thing is written, and while the view flies back")
  func pressWhileFlyingBack() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let box = try box(desk)
      model.take(.fillIn)
      let isLast = hand.wait(20) { model.isWalking && model.stepsLeft.isEmpty }
      #expect(isLast, "it isn't over with the last of them")
      let count = desk.marks().count
      hand.click(box.place, clicks: 2)
      #expect(!model.isWalking && desk.desk.closeUp == nil && desk.marks().count == count)
      #expect(model.message != nil, "what is said at the end is said")

      model.undo()
      model.take(.fillIn)
      let fliesBack = hand.wait(20) { desk.desk.closeUp?.isReturning == true }
      #expect(fliesBack || Glide.reducesMotion)
      #expect(!model.isWalking)
      hand.click(box.place)
      #expect(desk.desk.closeUp == nil && desk.marks().count == count && model.answer(in: box.blank) == nil)
      #expect(desk.desk.view.paper.allSatisfy { CATransform3DIsIdentity($0.transform) })
      hand.settle(0.3)
      hand.click(box.place)
      #expect(model.answer(in: box.blank) != nil)
    }
  }

  @Test("Undo and closing the window while it is filled in are about all of it")
  func walkingAndUndo() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let all = model.headOffers.count
      model.fillInAll()
      hand.settle(0.3)
      // Like every other key it only says that nobody wants to watch.
      hand.command("z")
      let filled = desk.marks().count
      #expect(!model.isWalking && filled > 2 && model.message?.action == "Undo")
      hand.command("z")
      #expect(desk.marks().isEmpty && model.headOffers.count == all)
      #expect(model.message == nil, "there is nothing to take back any more")
      // From the menu bar, with the pointer.
      model.fillInAll()
      hand.settle(0.3)
      model.undo()
      #expect(!model.isWalking && desk.marks().isEmpty && model.packet.redoName != nil)
      hand.settle(1)
      #expect(desk.marks().isEmpty)

      // The message is about the last thing that was done, and goes with the next one.
      model.fillInAll()
      model.hurry()
      #expect(model.message?.action == "Undo")
      hand.click(hand.onPage(0, 150, 265))
      hand.type("Olive")
      #expect(model.message == nil)
      hand.press(.escape)
      for _ in 0..<2 { model.undo() }
      #expect(desk.marks().isEmpty)
      model.fillInAll()
      #expect(hand.controller.windowShouldClose(hand.window) == false || desk.marks().count == filled)
      #expect(!model.isWalking && desk.marks().count == filled)
    }
  }

  @Test("The paper glides out of the way of the options, and stays if somebody has scrolled since")
  func glidesOutOfTheWay() async throws {
    try await Desk.work(.form, size: CGSize(width: 1100, height: 640)) { desk in
      let (hand, model, controller) = (desk.hand, desk.model, desk.desk)
      controller.show(.size(2))
      hand.wait { !controller.isMoving }
      // One that can be scrolled down to the tray.
      let found = try #require(
        model.allBlanks.filter { $0.blank.kind == .line }.min { $0.blank.area.minY < $1.blank.area.minY })
      let sheet = try #require(controller.sheet(of: found.place.page))
      let blank = sheet.onDesk(found.blank.area)
      let tray = try #require(controller.covers().map(\.maxY).max())
      @MainActor func press() {
        controller.scroll(to: CGPoint(x: 0, y: blank.maxY - (controller.viewport.height - tray) + 12))
        hand.settle(0.2)
        #expect(controller.origin.y > 0)
        let area = found.blank.area
        hand.mouse(.leftMouseDown, hand.onPage(0, area.midX, desk.pages[0].size.height - area.midY))
        hand.mouse(.leftMouseUp, hand.onPage(0, area.midX, desk.pages[0].size.height - area.midY))
      }
      press()
      let start = controller.origin.y
      var seen: Set<CGFloat> = []
      let end = Date().addingTimeInterval(1)
      while Date() < end {
        hand.settle(0.005)
        seen.insert(controller.origin.y)
      }
      #expect(model.activeBlank == found.place && controller.origin.y > start)
      #expect(seen.count > 4 || Glide.reducesMotion, "\(seen)")
      hand.press(.escape)
      hand.press(.escape)
      hand.settle(0.3)

      press()
      hand.scroll(-20)
      hand.settle(0.02)
      let there = controller.origin.y
      hand.settle(0.6)
      #expect(controller.origin.y == there)
    }
  }
}
