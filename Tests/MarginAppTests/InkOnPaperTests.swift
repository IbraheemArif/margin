import AppKit
import DeskKit
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// What lies on the print like ink, as the window shows it.
extension WindowTests {
  @Test("The highlighter leaves the print as dark as it is, while it is drawn and afterwards")
  func highlightInTheWindow() async throws {
    let file = try CoverDesk.drawn([{ $0.fill(CGRect(x: 200, y: 560, width: 60, height: 40)) }])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Print.pdf")))
      hand.waitUntilSharp()
      @MainActor func check(_ moment: Comment) throws {
        let picture = try Snapshot().picture(of: hand.window, scale: 1)
        func colour(_ x: CGFloat) throws -> (red: Int, green: Int, blue: Int) {
          let place = hand.onPage(0, x, 212)
          return try #require(picture.colour(x: Int(place.x), y: Int(place.y)))
        }
        let (print, paper) = (try colour(230), try colour(300))
        #expect(print.red < 12 && print.green < 12 && print.blue < 12, moment)
        #expect(paper.red > 240 && paper.blue < 175, moment)
      }
      desk.take("d")
      desk.set { $0.draw.shape = .highlighter }
      let way = (0...20).map { hand.onPage(0, 180 + CGFloat($0) * 8, 212) }
      hand.mouse(.leftMouseDown, way[0], flags: .option)
      for place in way.dropFirst() { hand.mouse(.leftMouseDragged, place, flags: .option) }
      try check("while it is drawn")
      hand.mouse(.leftMouseUp, way[20], flags: .option)
      hand.settle(0.4)
      #expect(desk.marks().count == 1)
      try check("afterwards")
      // On dark paper the letters are the light ones, and it lies over them as before.
      let ink = try #require(
        hand.desk.pageLayers[desk.pages[0].id]?.paper.sublayers?.first?.sublayers?
          .compactMap { $0 as? StillGroup }.flatMap { $0.sublayers ?? [] }.first)
      #expect(ink.compositingFilter != nil)
      defer { DarkPaper.isOn = false }
      for isDark in [true, false] {
        DarkPaper.isOn = isDark
        hand.desk.showPaper()
        #expect((ink.compositingFilter == nil) == isDark)
      }
    }
  }

  @Test("The frame round a text stays as long as somebody types in it, and is never in the copy")
  func frameWhileTyping() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, overlay) = (desk.hand, desk.hand.desk.overlay)
      desk.take("t")
      hand.click(hand.onPage(0, 380, 700))
      let empty = try #require(overlay.typingFrame)
      let scale = hand.desk.currentLayout.sheets[0].frame.width / desk.pages[0].size.width
      #expect(abs(empty.width - 8 - 120 * scale) < 1 && empty.height < 40 * scale)
      hand.type("Ada")
      let first = try #require(overlay.typingFrame)
      #expect(first.width == empty.width && abs(first.minY - empty.minY) < 1, "it doesn't jump with the first letter")
      hand.type(" Whitlock lives beside the harbour")
      #expect(overlay.typingFrame?.width ?? 0 > empty.width)
      hand.press(.escape)
      #expect(overlay.typingFrame == nil && desk.marks().count == 1)
    }
  }

  @Test("What is in hand is seen under the pointer as it will stand there")
  func inHand() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, overlay) = (desk.hand, desk.hand.desk.overlay)
      let live = try #require(hand.desk.pageLayers[desk.pages[0].id]?.live)
      hand.mouse(.mouseMoved, hand.onPage(0, 300, 300))
      #expect(overlay.markInHand == nil && live.sublayers?.isEmpty != false, "nothing in hand, nothing drawn")
      desk.model.takeSaved("stamp PAID")
      for x in [250.0, 280, 300] { hand.mouse(.mouseMoved, hand.onPage(0, x, 300)) }
      let shown = try #require(overlay.markInHand)
      let layer = try #require(live.sublayers?.first)
      #expect(live.sublayers?.count == 1 && layer.opacity == 0.4)
      hand.click(hand.onPage(0, 300, 300))
      let put = try #require(desk.marks().first)
      // It went the last way with the pointer, and wasn't worked out anew.
      #expect(put.frame.size == shown.frame.size && put.stampedText == "PAID")
      #expect(abs(layer.position.x - put.frame.midX) < 1 && abs(layer.position.y - (792 - put.frame.midY)) < 1)
      #expect(overlay.markInHand == nil && live.sublayers?.isEmpty != false, "it was put down")
    }
  }

  @Test("A mark that comes or goes by itself doesn't fade, and those that overlap keep their order")
  func marksDontAnimateByThemselves() async throws {
    let group = StillGroup()
    CATransaction.begin()
    defer { CATransaction.commit() }
    for key in ["sublayers", "position", "bounds", kCAOnOrderIn, kCAOnOrderOut] {
      #expect(group.action(forKey: key) == nil, "\(key)")
    }
    let layer = StillLayer()
    group.addSublayer(layer)
    layer.removeFromSuperlayer()
    #expect(group.animationKeys()?.isEmpty != false && layer.animationKeys()?.isEmpty != false)
  }

  @Test("White covers what was highlighted before it, and what is highlighted after it is seen on the white")
  func orderOfInkAndWhite() async throws {
    let file = try CoverDesk.drawn([{ $0.fill(CGRect(x: 200, y: 560, width: 60, height: 40)) }])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Print.pdf")))
      let page = desk.pages[0].id
      let area = CGRect(x: 190, y: 550, width: 80, height: 60)
      @MainActor func colour() throws -> (red: Int, green: Int, blue: Int) {
        hand.settle(0.4)
        hand.waitUntilSharp()
        let place = hand.onPage(0, 230, 212)
        return try #require(
          Snapshot().picture(of: hand.window, scale: 1).colour(x: Int(place.x), y: Int(place.y)))
      }
      desk.model.add(Mark(.highlight(Highlight([area]))), to: page)
      #expect(try colour().blue < 12, "black print stays black")
      desk.model.add(.whiteOut(area.insetBy(dx: 10, dy: 10), paper: .white), to: page)
      let covered = try colour()
      #expect(covered.red > 250 && covered.blue > 250)
      desk.model.add(Mark(.highlight(Highlight([area.insetBy(dx: 5, dy: 5)])), ink: .blue), to: page)
      let marked = try colour()
      #expect(marked.blue > marked.red + 20 && marked.red > 150)
    }
  }
}
