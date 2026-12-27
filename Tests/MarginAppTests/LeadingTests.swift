import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Two fingers change the size of the pages: the paper stays under them, and the desk is laid out once they rest.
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
      let y = sheet.onDesk(CGPoint(x: 0, y: blank.area.midY)).y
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
            hand.magnify(.changed, by: amount, at: fingers)
            let off = self.furthestOff(hand)
            let what = "report \(report) by \(amount) on page \(page + 1)"
            #expect(desk.lead != nil && off < 0.5, "\(what): \(off) points off")
            #expect(desk.margin.isLevel, "the arrow goes along as well")
            guard report % 4 == 3 else { continue }
            let drawn = try self.drawnOff(hand, row: 10, on: page)
            #expect(drawn <= 0.76, "\(what), as it is drawn: \(drawn) points off")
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
      for _ in 0..<12 { hand.magnify(.changed, by: 0.03, at: fingers) }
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
      hand.magnify(.changed, by: 0.02, at: fingers)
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
        hand.magnify(.changed, by: 0.03, at: fingers)
        let off = self.furthestOff(hand)
        // Of the pages above and below, the gaps are rounded once the desk is laid out, and the paper goes there then.
        #expect(desk.lead != nil && off < 1, "\(off) points off")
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
        hand.magnify(.changed, by: size(more) / desk.zoomNow - 1, at: fingers)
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
        hand.magnify(.changed, by: 0.02, at: fingers)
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

/// Whether something that is watched was told to be different.
private final class Told: @unchecked Sendable {
  var isTold = false
}
