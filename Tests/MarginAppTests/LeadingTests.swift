import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Two fingers change the size of the pages: the paper stays under them, and the desk is laid out once they rest.
extension WindowTests {
  private func form(_ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "led-\(UUID().uuidString).pdf")
      try Papers.denseForm(2).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .dense(DenseForm(2)), size: CGSize(width: 1_280, height: 800))
      defer { hand.close() }
      #expect(hand.open(file))
      hand.model.choose(.fill)
      #expect(hand.wait(30) { hand.model.packet.pages.allSatisfy { hand.model.blanks[$0.id] != nil } })
      // Wider than its room, so that the paper can lie anywhere under the fingers.
      hand.desk.setZoom(2.2)
      hand.scroll(300)
      hand.waitUntilSharp()
      try work(hand)
    }
  }

  /// Where a place on the first page is seen, from the top left of what is seen of the desk, also while a hand leads.
  private func seen(_ desk: DeskController, _ place: CGPoint) -> CGPoint {
    let onDesk = desk.currentLayout.sheets[0].onDesk(place)
    guard let lead = desk.lead else {
      return CGPoint(x: onDesk.x - desk.scrolledTo.x, y: onDesk.y - desk.scrolledTo.y)
    }
    return CGPoint(
      x: lead.larger * onDesk.x + lead.shift.dx - desk.scrolledTo.x,
      y: lead.larger * onDesk.y + lead.shift.dy - desk.scrolledTo.y)
  }

  /// The same place in the window, from its top left, as the hand counts.
  private func inWindow(_ hand: Hand, _ place: CGPoint) -> CGPoint { hand.onPage(0, place.x, 792 - place.y) }

  @Test("The place under two fingers stays under them to the pixel, and the desk is laid out once, when they rest")
  func placeUnderTheFingers() async throws {
    try await form { hand in
      let desk = hand.desk
      let place = CGPoint(x: 300, y: 500)
      let pixel = 1 / desk.pixels + 0.01
      for amount in [0.03, -0.04] as [CGFloat] {
        let fingers = inWindow(hand, place)
        let (under, laidOut, size) = (seen(desk, place), desk.layoutChange, desk.place.zoom)
        hand.magnify(.began, at: fingers)
        for _ in 0..<20 {
          hand.magnify(.changed, by: amount, at: fingers)
          let now = seen(desk, place)
          #expect(abs(now.x - under.x) <= pixel && abs(now.y - under.y) <= pixel, "\(now) under \(under)")
        }
        #expect(desk.layoutChange == laidOut && desk.lead != nil, "nothing was laid out while the fingers moved")
        #expect(abs(Double(desk.zoomNow) / size - Double(pow(1 + amount, 20))) < 0.01, "that is the size that is seen")
        // They rest, without being lifted.
        let before = seen(desk, place)
        #expect(hand.wait { desk.lead == nil } && desk.layoutChange == laidOut + 1)
        let after = seen(desk, place)
        #expect(abs(after.x - before.x) <= pixel && abs(after.y - before.y) <= pixel, "\(after) was \(before)")
        #expect(desk.view.pages.transform.m11 == 1 && desk.currentLayout.zoom == CGFloat(desk.place.zoom))
        #expect(abs(desk.place.zoom / size - Double(pow(1 + amount, 20))) < 0.01, "at rest the bar says it exactly")
        hand.magnify(.ended, at: fingers)
        hand.waitUntilSharp()
        #expect(desk.isSharp && desk.layoutChange == laidOut + 1)
      }
    }
  }

  @Test(
    "While the size changes the notes of the margin hold still, and when the paper rests each is level with its blank")
  func notesHoldStill() async throws {
    try await form { hand in
      let (desk, model) = (hand.desk, hand.model)
      // How far the furthest note is from the height of its blank.
      @MainActor func off() -> CGFloat {
        let top = desk.currentLayout.paperTop
        return desk.margin.notes.compactMap { note -> CGFloat? in
          guard case .blank(let place) = desk.margin.targets[note.id], let blank = model.blank(at: place),
            let sheet = desk.sheet(of: place.page)
          else { return nil }
          return abs(note.anchor - (sheet.onDesk(CGPoint(x: 0, y: blank.area.midY)).y - top))
        }.max() ?? .infinity
      }
      #expect(off() < 0.5 && desk.margin.isLevel)
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      var held = (desk.place.scroll, desk.margin.notes)
      hand.magnify(.began, at: fingers)
      for _ in 0..<12 { hand.magnify(.changed, by: 0.03, at: fingers) }
      #expect(desk.lead != nil && desk.place.scroll == held.0 && desk.margin.notes == held.1)
      #expect(
        !desk.margin.isLevel && desk.margin.isHeld, "no arrow points from a column that holds still, and it is paler")
      #expect(hand.wait { desk.lead == nil })
      #expect(off() < 0.5 && desk.margin.isLevel && !desk.margin.isHeld && desk.place.scroll != held.0)
      hand.magnify(.ended, at: fingers)
      // A step holds them as well, until the paper lands.
      held = (desk.place.scroll, desk.margin.notes)
      Flight.times = 6
      defer { Flight.times = 1 }
      desk.show(.smaller)
      #expect(desk.isMoving && desk.place.scroll == held.0 && desk.margin.notes == held.1)
      hand.settle(0.05)
      #expect(desk.isMoving && desk.place.scroll == held.0 && desk.margin.notes == held.1 && !desk.margin.isLevel)
      #expect(hand.wait { !desk.isMoving })
      #expect(off() < 0.5 && desk.margin.isLevel && !desk.margin.isHeld && desk.margin.notes != held.1)
    }
  }

  @Test("A pinch that goes on after the fingers have rested goes on from there")
  func pinchGoesOn() async throws {
    try await form { hand in
      let desk = hand.desk
      let place = CGPoint(x: 300, y: 500)
      let fingers = inWindow(hand, place)
      let (under, size) = (seen(desk, place), desk.place.zoom)
      hand.magnify(.began, at: fingers)
      for _ in 0..<10 { hand.magnify(.changed, by: 0.02, at: fingers) }
      #expect(hand.wait { desk.lead == nil })
      let rested = desk.place.zoom
      #expect(abs(rested / size - pow(1.02, 10)) < 0.01)
      for _ in 0..<10 { hand.magnify(.changed, by: 0.02, at: fingers) }
      #expect(desk.lead != nil && abs(Double(desk.zoomNow) / rested - pow(1.02, 10)) < 0.01, "\(desk.zoomNow)")
      let now = seen(desk, place)
      #expect(abs(now.x - under.x) <= 1 && abs(now.y - under.y) <= 1, "\(now) under \(under)")
      // Lifted, the desk is laid out at once, where it is seen.
      hand.magnify(.ended, at: fingers)
      #expect(desk.lead == nil && abs(desk.place.zoom / size - pow(1.02, 20)) < 0.02)
      let after = seen(desk, place)
      #expect(abs(after.x - under.x) <= 1 && abs(after.y - under.y) <= 1, "\(after) under \(under)")
    }
  }

  @Test("After a pinch the caret stands where the letters are, and the next letter goes there")
  func caretAfterAPinch() async throws {
    try await form { hand in
      let (model, desk) = (hand.model, hand.desk)
      let line = DenseForm.line(8)
      hand.click(hand.onPage(0, line.minX + 30, line.midY))
      hand.type("Nora")
      #expect(model.activeBlank?.blank == "row 8" && model.typedText == "Nora")
      let fingers = hand.onPage(0, line.minX + 60, line.midY)
      hand.magnify(.began, at: fingers)
      for _ in 0..<15 { hand.magnify(.changed, by: 0.03, at: fingers) }
      hand.magnify(.ended, at: fingers)
      let caret = try #require(desk.typedCaret)
      let inHand = try #require(model.activeBlank)
      let blank = try #require(model.blank(at: inHand))
      let area = desk.currentLayout.sheets[0].onDesk(blank.area)
      #expect(area.insetBy(dx: -4, dy: -4).contains(caret) && caret.minX > area.minX + 10, "\(caret) in \(area)")
      hand.type("x")
      let next = try #require(desk.typedCaret)
      #expect(model.typedText == "Norax" && next.minX > caret.minX && abs(next.minY - caret.minY) < 1)
    }
  }
}
