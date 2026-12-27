import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension DeskController {
  /// Whether a hand leads, and all that it said so far has been seen.
  var showsNewest: Bool { leader != nil && leader?.shown == reports.newest }
}

/// Two fingers change the size of the pages: the paper stays under them, and the desk is laid out once they are lifted.
extension WindowTests {
  private func form(pages: Int = 2, _ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "led-\(UUID().uuidString).pdf")
      try Papers.denseForm(pages).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .dense(DenseForm(pages)), size: CGSize(width: 1_280, height: 800))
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

  /// The same, and waits until the screen has shown it.
  private func step(_ hand: Hand, by amount: CGFloat, at place: CGPoint) {
    hand.magnify(.changed, by: amount, at: place)
    #expect(hand.wait { hand.desk.showsNewest })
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

  /// How far a note is at most from the height at which its blank is seen, now that the desk is still this far behind. Of
  /// blanks out of sight nobody could say.
  private func furthestOff(_ hand: Hand, behind: Behind = Behind()) -> CGFloat {
    let (desk, model) = (hand.desk, hand.model)
    let (margin, layout, origin) = (desk.margin, desk.currentLayout, desk.scrolledTo)
    guard margin.levels.count == margin.shown.count else { return .infinity }
    return zip(margin.shown, margin.levels).compactMap { note, level -> CGFloat? in
      guard case .blank(let place) = margin.targets[note.id], let blank = model.blank(at: place),
        let sheet = layout.index(of: place.page).map({ layout.sheets[$0] })
      else { return nil }
      let y = desk.ledSheet(sheet).onDesk(CGPoint(x: 0, y: blank.area.midY)).y
      let seen =
        desk.lead.map { $0.larger * y + $0.shift.dy } ?? ((1 + behind.scale) * y + behind.shift.dy)
      guard (0...desk.viewport.height).contains(seen - origin.y) else { return nil }
      // Both from the top of what is seen of the desk.
      return abs(level.anchor - desk.place.scroll - (seen - origin.y))
    }.max() ?? .infinity
  }

  /// The same for one note as it is drawn. At these sizes it has room beside its blank and lies nowhere else.
  private func drawnOff(_ hand: Hand, row: Int, on page: Int) throws -> CGFloat {
    let blank = hand.onPage(page, 300, DenseForm.line(row).midY)
    hand.window.contentView?.layoutSubtreeIfNeeded()
    let near = hand.frames(of: DenseForm.names[row].name).map { abs($0.midY - blank.y) }.min()
    return try #require(near, "it is made")
  }

  @Test("While fingers change the size each note stays level with its blank, and lies where it stays when they rest")
  func notesGoAlong() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      // On the first pages, and far down, where the gaps between eleven pages were rounded.
      for page in [0, 11] {
        desk.setZoom(1.9)
        let line = DenseForm.line(10)
        desk.reveal(
          hand.model.packet.pages[page].id, CGRect(x: line.minX, y: 792 - line.maxY, width: line.width, height: 18),
          isGentle: false)
        hand.settle(0.3)
        #expect(self.furthestOff(hand) < 0.5 && desk.margin.isLevel)
        let fingers = hand.onPage(page, 300, line.midY - 30)
        let before = desk.margin.levels
        for amount in [0.031, -0.029] as [CGFloat] {
          hand.magnify(.began, at: fingers)
          for report in 0..<12 {
            step(hand, by: amount, at: fingers)
            let off = self.furthestOff(hand)
            let what = "report \(report) by \(amount) on page \(page + 1)"
            #expect(desk.lead != nil && off < 0.5, "\(what): \(off) points off")
            #expect(desk.margin.isLevel, "the arrow goes along as well")
            guard report % 4 == 3 else { continue }
            // It is laid on whole pixels, and a screen may have only one of them for a point.
            let drawn = try self.drawnOff(hand, row: 10, on: page)
            let most = 0.51 + 0.5 / hand.window.backingScaleFactor
            #expect(drawn <= most, "\(what), as it is drawn: \(drawn) points off")
          }
          #expect(desk.margin.levels != before)
          // Nothing is left to happen: the notes are where they stay.
          let last = (desk.margin.levels, desk.margin.shown, desk.place.scroll, desk.place.marginLeft, desk.place.zoom)
          hand.magnify(.ended, at: fingers)
          #expect(hand.wait { desk.lead == nil } && self.furthestOff(hand) < 0.5)
          #expect(desk.margin.levels == last.0 && desk.margin.shown == last.1 && desk.place.scroll == last.2)
          #expect(desk.place.marginLeft == last.3 && desk.place.zoom == last.4)
          #expect(desk.margin.notes.map(\.level) == last.0, "and that is what the margin says of them")
        }
      }
    }
  }

  @Test("When the fingers rest and are lifted, nobody tells the margin anything, because nothing in it is different")
  func marginHearsNothing() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      let fingers = hand.onPage(0, 300, 500)
      hand.magnify(.began, at: fingers)
      for _ in 0..<12 { step(hand, by: 0.03, at: fingers) }
      #expect(desk.lead != nil)
      let told = Told()
      withObservationTracking {
        _ = (desk.margin.shown, desk.margin.levels, desk.margin.head, desk.margin.active, desk.margin.isLevel)
        _ = (desk.place.scroll, desk.place.zoom, desk.place.marginLeft, desk.place.marginStands, desk.place.paperTop)
      } onChange: {
        told.isTold = true
      }
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { desk.lead == nil })
      hand.settle(0.3)
      #expect(!told.isTold)
    }
  }

  @Test("A step to another size takes the notes along with the paper as it is seen, all the way")
  func notesGoAlongWithAStep() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      desk.reveal(hand.model.packet.pages[6].id, nil, isGentle: false)
      hand.settle(0.3)
      Flight.times = 6
      defer { Flight.times = 1 }
      for step in [ZoomChoice.smaller, .larger, .larger] {
        let before = desk.margin.levels
        desk.show(step)
        var looks = 0
        while desk.isMoving, looks < 200 {
          // The paper goes on while this looks at it, so the notes are level with it either before or after.
          let first = desk.behind
          desk.updatePlace()
          let then = desk.behind
          let off = min(self.furthestOff(hand, behind: first), self.furthestOff(hand, behind: then))
          let way = abs(self.furthestOff(hand, behind: first) - self.furthestOff(hand, behind: then))
          #expect(off < 0.5 + way, "\(off) points off, \(looks)")
          #expect(desk.margin.isLevel)
          looks += 1
          hand.settle(0.02)
        }
        #expect(looks > 10 && !desk.isMoving && desk.margin.levels != before)
        #expect(self.furthestOff(hand) < 0.5 && desk.margin.levels == desk.margin.notes.map(\.level))
      }
    }
  }

  @Test("Fingers that take over a step find the notes level, and so does whoever scrolls on the way")
  func notesOfAStepThatIsStopped() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      Flight.times = 6
      defer { Flight.times = 1 }
      desk.show(.smaller)
      hand.settle(0.1)
      let fingers = hand.onPage(0, 300, 500)
      hand.magnify(.began, at: fingers)
      step(hand, by: 0.02, at: fingers)
      #expect(desk.lead != nil && self.furthestOff(hand) < 0.5)
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { desk.lead == nil && !desk.isMoving } && self.furthestOff(hand) < 0.5)
      desk.show(.larger)
      hand.settle(0.1)
      hand.scroll(30)
      #expect(hand.wait { !desk.isMoving } && self.furthestOff(hand) < 0.5)
    }
  }

  @Test("Beside two pages that lie side by side the notes go along as well")
  func notesBesideTwoPages() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      desk.show(columns: 2)
      hand.settle(0.3)
      let fingers = hand.onPage(1, 300, 300)
      hand.magnify(.began, at: fingers)
      for _ in 0..<16 {
        step(hand, by: 0.03, at: fingers)
        let off = self.furthestOff(hand)
        #expect(desk.lead != nil && off < 0.5, "\(off) points off")
      }
      let last = desk.margin.levels
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { desk.lead == nil } && desk.margin.levels == last)
    }
  }

  @Test("The margin stands alone as soon as the paper reaches it, under the hand, and doesn't flutter at that size")
  func formOfTheMargin() async throws {
    try await form { hand in
      let (desk, model) = (hand.desk, hand.model)
      // The size at which the paper has this much less than all of its room, or more than that.
      @MainActor func size(_ more: CGFloat) -> CGFloat {
        (desk.wholeRoom.width - desk.marginRoom + more) / model.usualWidth
      }
      desk.setZoom(Double(size(-30)))
      hand.settle(0.2)
      let fingers = hand.onPage(0, 300, 200)
      hand.magnify(.began, at: fingers)
      @MainActor func stands(at more: CGFloat) -> Bool {
        step(hand, by: size(more) / desk.zoomNow - 1, at: fingers)
        #expect(desk.lead != nil && desk.shown.layout.marginStands == (more > 0))
        return desk.place.marginStands
      }
      #expect(!stands(at: -20) && !stands(at: -2) && stands(at: 2))
      #expect(stands(at: -2) && stands(at: 3) && stands(at: -6), "it hovers there, and nothing turns over")
      #expect(!stands(at: -10) && !stands(at: -4), "far enough back, and it is beside the paper again")
      #expect(stands(at: 1) && stands(at: -5))
      // It keeps the form that it had under the hand.
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { desk.lead == nil } && desk.place.marginStands && !desk.currentLayout.marginStands)
      // A size that goes with the window decides by itself.
      desk.show(.width)
      #expect(hand.wait { !desk.isMoving } && !desk.place.marginStands)
    }
  }

  @Test("Notes that go by under a pointer that rests aren't pointed at, and the one that it is on in the end is")
  func pointerWhileTheSizeChanges() async throws {
    try await form { hand in
      let (desk, model) = (hand.desk, hand.model)
      let notes = desk.margin.shown.compactMap { desk.margin.targets[$0.id] }
      desk.point(to: notes[3])
      #expect(model.pointedNote == notes[3])
      let fingers = hand.onPage(0, 300, 500)
      hand.magnify(.began, at: fingers)
      for note in 4..<9 {
        step(hand, by: 0.02, at: fingers)
        desk.point(to: nil)
        desk.point(to: notes[note])
        #expect(model.pointedNote == notes[3])
      }
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { model.pointedNote == notes[8] })
      desk.point(to: nil)
      #expect(model.pointedNote == nil)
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
      #expect(hand.wait { desk.showsNewest })
      let size = desk.zoomNow
      hand.magnify(.ended, at: fingers)
      hand.scroll(0, phase: 1, at: fingers)
      hand.scroll(30, phase: 2, at: fingers)
      hand.settle(0.05)
      #expect(!desk.leads && desk.layoutChange == laidOut + 1 && abs(desk.currentLayout.zoom - size) < size * 0.001)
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

  @Test("If the Mac forgets to say that the fingers were lifted, the desk is laid out all the same after a while")
  func liftThatIsNeverSaid() async throws {
    try await form { hand in
      let desk = hand.desk
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      hand.magnify(.began, at: fingers)
      for _ in 0..<5 { step(hand, by: 0.02, at: fingers) }
      let size = desk.zoomNow
      desk.leader?.heardAt -= Leader.patience - 0.2
      hand.settle(0.1)
      #expect(desk.leads && desk.lead != nil)
      #expect(hand.wait { !desk.leads } && !desk.leadBeat.isGoing && desk.currentLayout.zoom == size)
      // They were there after all, and go on.
      step(hand, by: 0.02, at: fingers)
      #expect(desk.lead != nil && abs(desk.zoomNow / size - 1.02) < 0.001)
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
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

  @Test("Fingers that pinch while pages still close a gap take page and shadow along together")
  func pinchWhilePagesMove() async throws {
    try await form(pages: 4) { hand in
      let (model, desk) = (hand.model, hand.desk)
      desk.setZoom(0.8)
      hand.scroll(-2_000)
      hand.waitUntilSharp()
      let next = model.packet.pages[1].id
      let fingers = inWindow(hand, CGPoint(x: 300, y: 300))
      model.delete(pages: [model.packet.pages[0].id])
      #expect(desk.pageLayers[next]?.paper.animation(forKey: "glide") != nil)
      #expect(desk.shadows[next]?.animation(forKey: "glide") != nil)
      hand.magnify(.began, at: fingers)
      step(hand, by: 0.02, at: fingers)
      #expect(desk.lead != nil)
      let paper = desk.pageLayers[next]?.paper.animation(forKey: "glide") as? CABasicAnimation
      let shadow = desk.shadows[next]?.animation(forKey: "glide") as? CABasicAnimation
      #expect(paper != nil && shadow != nil, "both are still on their way, and neither jumps")
      #expect(paper?.isAdditive == true && shadow?.isAdditive == true, "wherever the hand has led the pages")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
    }
  }

  @Test("Fingers that take the size while the view still flies back from filling in keep it when that is over")
  func pinchWhileFlyingBack() async throws {
    try await Desk.work(.form) { made in
      let (hand, desk) = (made.hand, made.desk)
      made.model.useTheRest()
      #expect(hand.wait(20) { desk.closeUp?.isReturning == true } && !made.model.isWalking)
      let fingers = CGPoint(x: 500, y: 400)
      hand.magnify(.began, at: fingers)
      for _ in 0..<5 {
        hand.magnify(.changed, by: 0.04, at: fingers)
        hand.settle(0.01)
      }
      // The fingers rest until the view would have been back.
      #expect(hand.wait(5) { desk.closeUp == nil })
      hand.settle(0.1)
      let lead = try #require(desk.lead)
      #expect(abs(desk.view.pages.transform.m11 - lead.larger) < 0.0001, "the pages are seen as large as the bar says")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
    }
  }

  @Test("A key while the fingers pull beyond the largest size doesn't let the paper go")
  func keyBeyondTheLargestSize() async throws {
    try await form { hand in
      let desk = hand.desk
      desk.setZoom(8)
      hand.settle(0.1)
      let fingers = CGPoint(x: 400, y: 400)
      hand.magnify(.began, at: fingers)
      step(hand, by: 1, at: fingers)
      let size = desk.zoomNow
      #expect(size > 8.5)
      // What every key and every press does first.
      desk.settleLead()
      #expect(abs(desk.currentLayout.zoom - size) < 0.001)
      step(hand, by: 0.001, at: fingers)
      #expect(abs(desk.zoomNow / size - 1) < 0.005, "\(desk.zoomNow) after \(size)")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads && !desk.isMoving } && desk.currentLayout.zoom == 8)
    }
  }

  @Test("What is dropped while the fingers rest goes where the paper is seen")
  func dropWhileTheFingersRest() async throws {
    try await form { hand in
      let desk = hand.desk
      let fingers = inWindow(hand, CGPoint(x: 300, y: 500))
      hand.magnify(.began, at: fingers)
      for _ in 0..<20 { move(hand, by: 0.03, at: fingers) }
      #expect(hand.wait { desk.showsNewest } && desk.lead != nil)
      // In the points of the window, from its foot, as a drag says it.
      let pointer = CGPoint(x: fingers.x + 150, y: hand.window.frame.height - fingers.y - 150)
      let dropped = try #require(desk.paper(at: pointer))
      desk.settleLead()
      let seen = try #require(desk.paper(at: pointer))
      #expect(dropped.page.id == seen.page.id)
      #expect(
        abs(dropped.point.x - seen.point.x) < 1 && abs(dropped.point.y - seen.point.y) < 1,
        "\(dropped.point), not \(seen.point)")
      hand.magnify(.ended, at: fingers)
    }
  }

  @Test("Pages that arrive while the fingers rest push the others aside, and nothing jumps")
  func pagesArriveWhileTheFingersRest() async throws {
    try await form(pages: 3) { hand in
      let (model, desk) = (hand.model, hand.desk)
      // The page that makes room stays in sight at this size.
      desk.setZoom(0.5)
      hand.scroll(-2_000)
      hand.waitUntilSharp()
      let second = model.packet.pages[1].id
      let fingers = inWindow(hand, CGPoint(x: 300, y: 300))
      hand.magnify(.began, at: fingers)
      for _ in 0..<4 { step(hand, by: 0.02, at: fingers) }
      let size = desk.zoomNow
      // As when a file has been read: neither a key nor a press comes before it.
      #expect(model.change(moves: true) { try $0.insert(.blank($0.pages[0].size), at: 1) })
      #expect(desk.lead == nil && abs(desk.currentLayout.zoom - size) < 0.001)
      #expect(desk.pageLayers[second]?.paper.animation(forKey: "glide") != nil, "it makes room and is seen doing so")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
    }
  }

  @Test("Pages that go while fingers pinch under the magnifier can't be pointed at, and the others can")
  func pagesGoUnderTheMagnifier() async throws {
    try await form(pages: 6) { hand in
      let (model, desk) = (hand.model, hand.desk)
      hand.scroll(100_000)
      hand.waitUntilSharp()
      let first = model.packet.pages[0].id
      let fingers = CGPoint(x: 400, y: 400)
      desk.toggleLens()
      hand.point(at: fingers)
      let pointed = try #require(desk.pointed)
      #expect(desk.seenPoint(pointed)?.page.id == model.packet.pages[5].id && desk.lens?.layer.isHidden == false)
      hand.magnify(.began, at: fingers)
      for _ in 0..<6 { step(hand, by: -0.03, at: fingers) }
      #expect(desk.lead != nil)
      // As when a revert has been kept apart on disk: neither a key nor a press comes before it.
      #expect(model.change(moves: true) { packet in try packet.delete(pages: packet.pages.dropFirst().map(\.id)) })
      #expect(desk.lead == nil && desk.currentLayout.sheets.map(\.id) == [first])
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads && !desk.isMoving })
      // The pointer has rested there all the time.
      let now = desk.seenPoint(pointed)?.page.id
      #expect(now == first && desk.lens?.layer.isHidden == false, "the magnifier shows the page that is there now")
      desk.toggleLens()
    }
  }

  @Test(
    "Pages that are in sight when the fingers are lifted stay the same and stay sharp, also if the desk gets narrower")
  func nothingIsMadeAgainAtTheLift() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      hand.scroll(1_700)
      hand.waitUntilSharp()
      #expect(desk.scrolledTo.x > 0 && desk.scrolledTo.y > 1_500)
      /// The pages that are seen, and the layers that show them.
      @MainActor func inSight() -> [Page.ID: ObjectIdentifier] {
        let (layout, origin) = desk.shown
        let view = CGRect(origin: origin, size: layout.viewport)
        let ids = layout.sheets.filter { $0.frame.intersects(view) }.map(\.id)
        return Dictionary(
          uniqueKeysWithValues: ids.compactMap { id in
            desk.pageLayers[id].map { (id, ObjectIdentifier($0)) }
          })
      }
      let fingers = CGPoint(x: 400, y: 400)
      hand.magnify(.began, at: fingers)
      for _ in 0..<26 { move(hand, by: -0.05, at: fingers) }
      #expect(hand.wait { desk.showsNewest && desk.isSharp })
      let before = inSight()
      #expect(before.count > 1)
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
      #expect(inSight() == before, "no page is made again")
      #expect(before.keys.allSatisfy { desk.pageLayers[$0]?.isSharp == true }, "and none of them is coarse")
    }
  }

  @Test(
    "A scroll bar that is still there goes along while fingers change the size, and doesn't jump when they are lifted")
  func barGoesAlong() async throws {
    try await form(pages: 12) { hand in
      let desk = hand.desk
      let bar = try #require(desk.scrollView.verticalScroller)
      #expect(desk.scrollView.scrollerStyle == .overlay)
      hand.scroll(1_700)
      let fingers = CGPoint(x: 400, y: 400)
      hand.magnify(.began, at: fingers)
      for _ in 0..<16 { move(hand, by: -0.05, at: fingers) }
      #expect(hand.wait { desk.showsNewest })
      let (layout, origin) = desk.shown
      let place = Double(origin.y / (layout.size.height - layout.viewport.height))
      let length = layout.viewport.height / layout.size.height
      #expect(abs(bar.doubleValue - place) < 0.002, "\(bar.doubleValue), not \(place)")
      #expect(abs(bar.knobProportion - length) < 0.002, "\(bar.knobProportion), not \(length)")
      hand.magnify(.ended, at: fingers)
      #expect(hand.wait { !desk.leads })
      #expect(abs(bar.doubleValue - place) < 0.002 && abs(bar.knobProportion - length) < 0.002)
    }
  }

  @Test("Found words out of sight are marked as finely as before once a drag of the number is called off")
  func foundWordsAfterEscape() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("whitlock")
      #expect(desk.hand.wait { desk.model.currentFound != nil })
      desk.hand.settle(0.5)
      let (before, start) = (desk.desk.foundAreas, desk.desk.place.zoom)
      #expect(before.contains { !$0.intersects(desk.desk.visible) }, "some are out of sight")
      for share in [0.8, 0.5, 0.3] {
        desk.desk.dragNumber(to: start * share)
        #expect(desk.hand.wait { desk.desk.showsNewest })
      }
      #expect(desk.desk.callOffSizeDrag())
      desk.desk.letGoOfNumber()
      #expect(desk.desk.place.zoom == start)
      let after = desk.desk.foundAreas
      for area in before {
        #expect(
          after.contains { now in
            [now.minX - area.minX, now.minY - area.minY, now.width - area.width, now.height - area.height]
              .allSatisfy { abs($0) < 0.1 }
          }, "\(area) isn't there any more")
      }
    }
  }
}

/// Whether something that is watched was told to be different.
private final class Told: @unchecked Sendable {
  var isTold = false
}
