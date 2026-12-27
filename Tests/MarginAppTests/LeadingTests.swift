import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Two fingers change the size of the pages: the paper stays under them, and the desk is laid out once they are lifted.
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

  /// One report of fingers that move, and the 8 ms until the next one.
  private func move(_ hand: Hand, by amount: CGFloat, at place: CGPoint) {
    hand.magnify(.changed, by: amount, at: place)
    RunLoop.main.run(until: Date().addingTimeInterval(0.008))
  }

  /// The same place in the window, from its top left, as the hand counts.
  private func inWindow(_ hand: Hand, _ place: CGPoint) -> CGPoint { hand.onPage(0, place.x, 792 - place.y) }

  @Test("The place under two fingers stays under them to the pixel, and the desk is laid out when they are lifted")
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
          move(hand, by: amount, at: fingers)
          let now = seen(desk, place)
          #expect(abs(now.x - under.x) <= pixel && abs(now.y - under.y) <= pixel, "\(now) under \(under)")
        }
        // They rest without being lifted, for as long as they like, and nothing comes of that.
        hand.settle(0.06)
        #expect(abs(Double(desk.zoomNow) / size - Double(pow(1 + amount, 20))) < 0.01, "that is the size that is seen")
        let before = seen(desk, place)
        hand.settle(0.6)
        #expect(desk.layoutChange == laidOut && desk.lead != nil, "nothing is laid out while the fingers are down")
        #expect(seen(desk, place) == before)
        hand.magnify(.ended, at: fingers)
        #expect(hand.wait { !desk.leads } && desk.layoutChange == laidOut + 1)
        let after = seen(desk, place)
        #expect(abs(after.x - before.x) <= pixel && abs(after.y - before.y) <= pixel, "\(after) was \(before)")
        #expect(desk.view.paper.allSatisfy { CATransform3DIsIdentity($0.transform) })
        #expect(desk.currentLayout.zoom == CGFloat(desk.place.zoom), "at rest the bar says it exactly")
        #expect(abs(desk.place.zoom / size - Double(pow(1 + amount, 20))) < 0.01)
        hand.waitUntilSharp()
        #expect(desk.isSharp && desk.layoutChange == laidOut + 1)
      }
    }
  }

  @Test("Every page in sight is seen on the way where it lies once the desk is laid out, and not only the one in hand")
  func everyPageInItsPlace() async throws {
    try await form { hand in
      let desk = hand.desk
      desk.setZoom(0.8)
      hand.scroll(-900)
      hand.waitUntilSharp()
      /// Where the pages are seen, from the top left of what is seen.
      @MainActor func pages() -> [CGRect] {
        desk.currentLayout.sheets.compactMap { sheet in
          guard let paper = desk.pageLayers[sheet.id]?.paper, let host = desk.view.layer else { return nil }
          return paper.convert(paper.bounds, to: host).offsetBy(dx: -desk.scrolledTo.x, dy: -desk.scrolledTo.y)
        }
      }
      #expect(pages().count > 1)
      let fingers = inWindow(hand, CGPoint(x: 300, y: 300))
      for amount in [0.013, 0.021, -0.017, -0.009, 0.011] as [CGFloat] {
        hand.magnify(.began, at: fingers)
        for _ in 0..<8 { move(hand, by: amount, at: fingers) }
        hand.settle(0.06)
        let before = pages()
        hand.magnify(.ended, at: fingers)
        #expect(hand.wait { !desk.leads })
        let after = pages()
        #expect(before.count == after.count && desk.view.pages.transform.m11 == 1)
        for (was, now) in zip(before, after) {
          let off = [was.minX - now.minX, was.minY - now.minY, was.maxX - now.maxX, was.maxY - now.maxY].map(abs)
          #expect(off.max() ?? 1 < 0.02, "\(now) was \(was)")
        }
      }
    }
  }

  @Test("What the fingers say is only collected, and is seen when the screen shows its next picture")
  func onlyWithTheBeat() async throws {
    try await form { hand in
      let desk = hand.desk
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      hand.magnify(.began, at: fingers)
      for _ in 0..<5 { hand.magnify(.changed, by: 0.02, at: fingers) }
      #expect(desk.lead == nil && desk.zoomNow == desk.currentLayout.zoom)
      #expect(hand.wait { desk.zoomNow > desk.currentLayout.zoom * 1.1 })
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
      hand.settle(0.05)
      #expect(!desk.leadBeat.isGoing, "nothing asks the screen for its beat any more")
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
      for _ in 0..<12 { move(hand, by: 0.03, at: fingers) }
      #expect(desk.lead != nil && desk.place.scroll == held.0 && desk.margin.notes == held.1)
      #expect(
        !desk.margin.isLevel && desk.margin.isHeld, "no arrow points from a column that holds still, and it is paler")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
      #expect(off() < 0.5 && desk.margin.isLevel && !desk.margin.isHeld && desk.place.scroll != held.0)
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

  @Test("A pinch that goes on after the fingers have rested goes on from there, and nothing was laid out meanwhile")
  func pinchGoesOn() async throws {
    try await form { hand in
      let desk = hand.desk
      let place = CGPoint(x: 300, y: 500)
      let fingers = inWindow(hand, place)
      let (under, size, laidOut) = (seen(desk, place), desk.place.zoom, desk.layoutChange)
      hand.magnify(.began, at: fingers)
      for round in 1...3 {
        for _ in 0..<10 { move(hand, by: 0.02, at: fingers) }
        hand.settle(0.15)
        #expect(desk.layoutChange == laidOut && desk.lead != nil)
        #expect(abs(Double(desk.zoomNow) / size - pow(1.02, Double(round) * 10)) < 0.01, "\(desk.zoomNow)")
      }
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads } && desk.layoutChange == laidOut + 1)
      let after = seen(desk, place)
      #expect(abs(after.x - under.x) <= 1 && abs(after.y - under.y) <= 1, "\(after) under \(under)")
    }
  }

  @Test("Fingers that touch down again at once go on from what is seen, and nothing is laid out in between")
  func pinchAfterPinch() async throws {
    try await form { hand in
      let desk = hand.desk
      let (size, laidOut) = (desk.place.zoom, desk.layoutChange)
      // Each time at another place, which stays under them from then on.
      let places = [CGPoint(x: 300, y: 500), CGPoint(x: 280, y: 480), CGPoint(x: 310, y: 510)]
      for place in places {
        let fingers = inWindow(hand, place)
        hand.magnify(.began, at: fingers)
        // The paper went the last bit of the way from before when they touched down.
        let place = try #require(desk.leader).anchor.point
        let under = seen(desk, place)
        for _ in 0..<8 { move(hand, by: 0.02, at: fingers) }
        let now = seen(desk, place)
        #expect(abs(now.x - under.x) <= 1 && abs(now.y - under.y) <= 1, "\(now) under \(under)")
        hand.magnify(.ended, at: fingers)
        #expect(desk.leads && desk.layoutChange == laidOut)
      }
      #expect(hand.wait { !desk.leads } && desk.layoutChange == laidOut + 1)
      #expect(abs(desk.place.zoom / size - pow(1.02, 24)) < 0.01, "\(desk.place.zoom)")
      // Fingers that only touch it change nothing, and nothing is laid out for them.
      let rule = desk.rule
      hand.magnify(.began, at: inWindow(hand, places[0]))
      hand.settle(0.1)
      hand.magnify(.ended, at: inWindow(hand, places[0]))
      #expect(hand.wait { !desk.leads } && desk.layoutChange == laidOut + 1 && desk.rule == rule)
    }
  }

  @Test("A key while the fingers rest finds the desk laid out as they meant it last, and they go on from there")
  func keyWhileTheFingersRest() async throws {
    try await form { hand in
      let (model, desk) = (hand.model, hand.desk)
      let line = DenseForm.line(8)
      hand.click(hand.onPage(0, line.minX + 30, line.midY))
      hand.type("Nora")
      let (size, laidOut) = (desk.place.zoom, desk.layoutChange)
      let fingers = hand.onPage(0, line.minX + 60, line.midY)
      hand.magnify(.began, at: fingers)
      for _ in 0..<10 { move(hand, by: 0.02, at: fingers) }
      // The last report hasn't been seen yet when the key comes. It counts all the same.
      hand.magnify(.changed, by: 0.02, at: fingers)
      hand.key("x", code: 0, rest: 0)
      #expect(model.typedText == "Norax" && desk.lead == nil && desk.layoutChange == laidOut + 1)
      #expect(abs(Double(desk.currentLayout.zoom) / size - pow(1.02, 11)) < 0.0001)
      for _ in 0..<5 { move(hand, by: 0.02, at: fingers) }
      hand.settle(0.06)
      #expect(desk.lead != nil && abs(Double(desk.zoomNow) / size - pow(1.02, 16)) < 0.001)
      // A press as well, and it lands where the paper is seen.
      let other = DenseForm.line(9)
      hand.click(hand.onPage(0, other.minX + 30, other.midY))
      #expect(model.activeBlank?.blank == "row 9" && desk.lead == nil)
      hand.magnify(.ended, at: fingers)
      hand.settle(0.1)
      #expect(!desk.leads && abs(desk.place.zoom / size - pow(1.02, 16)) < 0.001)
    }
  }

  @Test("What the Mac still says of a scroll in the middle of a pinch lays nothing out and moves nothing")
  func scrollsByNothing() async throws {
    try await form { hand in
      let desk = hand.desk
      let place = CGPoint(x: 300, y: 500)
      let fingers = inWindow(hand, place)
      let (under, laidOut) = (seen(desk, place), desk.layoutChange)
      // Two fingers touch down and could scroll. Then they turn out to pinch.
      hand.scroll(0, phase: 128, at: fingers)
      hand.scroll(0, phase: 1, at: fingers)
      hand.magnify(.began, at: fingers)
      for step in 0..<12 {
        move(hand, by: 0.02, at: fingers)
        switch step {
        case 1: hand.scroll(0, phase: 8, at: fingers)
        case 3: hand.scroll(0, phase: 128, at: fingers)
        case 5: hand.scroll(3, phase: 2, at: fingers)
        case 7: hand.scroll(40, phase: 0, momentum: 2, at: fingers)
        case 9: desk.scrollView.tile()
        default: break
        }
        #expect(desk.leads && desk.layoutChange == laidOut, "after step \(step)")
        let now = seen(desk, place)
        #expect(abs(now.x - under.x) <= 1 && abs(now.y - under.y) <= 1, "\(now) under \(under)")
      }
      // Fingers that really scroll afterwards do so from there.
      let size = desk.zoomNow
      hand.magnify(.ended, at: fingers)
      hand.scroll(0, phase: 1, at: fingers)
      hand.scroll(30, phase: 2, at: fingers)
      hand.settle(0.05)
      #expect(!desk.leads && desk.layoutChange == laidOut + 1 && abs(desk.currentLayout.zoom - size) < size * 0.03)
      #expect(abs(seen(desk, place).y - (under.y - 30)) <= 1)
    }
  }

  @Test("Two fingers with Command go on however long they rest, also sideways, until they are lifted")
  func commandAndFingers() async throws {
    try await form { hand in
      let desk = hand.desk
      let place = CGPoint(x: 300, y: 500)
      let fingers = inWindow(hand, place)
      let (under, size, laidOut) = (seen(desk, place), desk.place.zoom, desk.layoutChange)
      @MainActor func slide(_ phase: NSEvent.Phase, _ way: CGFloat) {
        hand.slide(phase, by: way, flags: .command, at: fingers)
        RunLoop.main.run(until: Date().addingTimeInterval(0.008))
      }
      slide(.began, 0)
      for _ in 0..<10 { slide(.changed, -2) }
      hand.settle(0.5)
      for _ in 0..<4 { slide(.changed, 0) }
      for _ in 0..<10 { slide(.changed, -2) }
      #expect(desk.layoutChange == laidOut && desk.lead != nil)
      // Command is let go first. The fingers are lifted, and what runs on after them scrolls nothing.
      hand.scroll(0, phase: 4, at: fingers)
      #expect(hand.wait { !desk.leads } && desk.layoutChange == laidOut + 1)
      #expect(abs(desk.place.zoom / size - exp(0.4)) < 0.001, "\(desk.place.zoom)")
      let origin = desk.scrolledTo
      hand.scroll(60, phase: 0, momentum: 1, at: fingers)
      hand.scroll(40, phase: 0, momentum: 2, at: fingers)
      hand.scroll(0, phase: 0, momentum: 3, at: fingers)
      hand.settle(0.05)
      #expect(desk.scrolledTo == origin)
      let after = seen(desk, place)
      #expect(abs(after.x - under.x) <= 1 && abs(after.y - under.y) <= 1, "\(after) under \(under)")
      // The next one is a scroll again.
      hand.scroll(0, phase: 1, at: fingers)
      hand.scroll(20, phase: 2, at: fingers)
      hand.settle(0.05)
      #expect(desk.scrolledTo.y == origin.y + 20)
    }
  }

  @Test("Something that never says it is done is done a quarter of a second after its last report")
  func withoutPhases() async throws {
    try await form { hand in
      let desk = hand.desk
      let (size, laidOut) = (desk.place.zoom, desk.layoutChange)
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      for isPinch in [false, true] {
        for _ in 0..<2 {
          for _ in 0..<5 {
            if isPinch {
              hand.magnify([], by: 1 / exp(0.02) - 1, at: fingers)
            } else {
              hand.scroll(-2, flags: .command, at: fingers)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.008))
          }
          hand.settle(0.12)
          #expect(desk.layoutChange == laidOut + (isPinch ? 1 : 0) && desk.lead != nil)
        }
        #expect(hand.wait(1) { !desk.leads } && desk.layoutChange == laidOut + (isPinch ? 2 : 1))
        // There with Command, and back.
        #expect(abs(desk.place.zoom / size - (isPinch ? 1 : exp(0.2))) < 0.001)
      }
    }
  }

  @Test("Another size of the window is laid out at once at the size the fingers meant, and they go on")
  func windowWhilePinching() async throws {
    try await form { hand in
      let desk = hand.desk
      let size = desk.place.zoom
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      hand.magnify(.began, at: fingers)
      for _ in 0..<10 { move(hand, by: 0.02, at: fingers) }
      hand.window.setContentSize(CGSize(width: 1_100, height: 760))
      hand.window.contentView?.layoutSubtreeIfNeeded()
      #expect(desk.lead == nil && abs(Double(desk.currentLayout.zoom) / size - pow(1.02, 10)) < 0.0001)
      #expect(desk.currentLayout.viewport.height == desk.viewport.height)
      for _ in 0..<5 { move(hand, by: 0.02, at: fingers) }
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads } && abs(desk.place.zoom / size - pow(1.02, 15)) < 0.001)
    }
  }

  @Test("Shadows reach as far, and lines and dots are as fine, on the way as at rest")
  func whatKeepsItsMeasure() async throws {
    try await form { hand in
      let (model, desk) = (hand.model, hand.desk)
      let box = Mark.box(CGRect(x: 250, y: 260, width: 120, height: 60))
      model.add(box, to: model.packet.pages[0].id)
      model.choose(nil)
      model.select(box.id)
      hand.settle(0.05)
      /// What is seen of it: how far the shadow reaches over the page, how wide the frame round the mark is and how far
      /// from it, and how large its dots are.
      @MainActor func measures() throws -> [CGFloat] {
        let page = desk.currentLayout.sheets[0]
        let shadow = try #require(desk.shadows[page.id])
        let paper = desk.ledPlace(of: desk.ledSheet(page).frame)
        let larger = desk.lead?.larger ?? 1
        let frame = desk.overlay.measures
        let mark = page.onDesk(box.frame)
        return [
          paper.minX - shadow.frame.minX, shadow.frame.maxY - paper.maxY, shadow.contentsScale, frame.line * larger,
          (mark.minX - frame.area.minX) * larger, frame.dot * larger,
        ]
      }
      let before = try measures()
      #expect(abs(before[0] - 110) < 0.01 && before[3] == 1 && abs(before[4] - 4.5) < 0.01)
      #expect(abs(before[5] - 8) < 0.01, "\(before[5])")
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      for amount in [0.04, -0.06] as [CGFloat] {
        hand.magnify(.began, at: fingers)
        for _ in 0..<16 {
          move(hand, by: amount, at: fingers)
          for (now, was) in zip(try measures(), before) { #expect(abs(now - was) < 0.01, "\(now), not \(was)") }
        }
        #expect(abs((desk.lead?.larger ?? 1) - 1) > 0.4)
        hand.magnify(.ended, at: fingers)
        #expect(hand.wait { !desk.leads })
        for (now, was) in zip(try measures(), before) { #expect(abs(now - was) < 0.01, "\(now), not \(was)") }
      }
    }
  }

  @Test("After a pinch the caret stands where the letters are, as fine as before, and the next letter goes there")
  func caretAfterAPinch() async throws {
    try await form { hand in
      let (model, desk) = (hand.model, hand.desk)
      let line = DenseForm.line(8)
      hand.click(hand.onPage(0, line.minX + 30, line.midY))
      hand.type("Nora")
      #expect(model.activeBlank?.blank == "row 8" && model.typedText == "Nora")
      let fingers = hand.onPage(0, line.minX + 60, line.midY)
      hand.magnify(.began, at: fingers)
      for _ in 0..<15 { move(hand, by: 0.03, at: fingers) }
      hand.settle(0.06)
      let seen = desk.overlay.caretSeen.width * (desk.lead?.larger ?? 1)
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
      let caret = try #require(desk.typedCaret)
      #expect(abs(caret.width - seen) < 0.01 && caret.width <= 3, "\(caret.width), and \(seen) on the way")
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
