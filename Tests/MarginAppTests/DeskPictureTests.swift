import CoreGraphics
import DeskKit
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// What the desk shows after a page was turned or cropped, looked at as somebody sees it.
extension WindowTests {
  private enum Ink: Equatable { case red, green, blue, yellow, black, white, other }

  /// Three pages, each with a colour in every corner: red and green at the top, blue and yellow at the foot.
  private static func corners() throws -> Data {
    let page: (CGContext) -> Void = { context in
      let colours: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 1), (1, 1, 0), (1, 0, 0), (0, 1, 0)]
      for (index, colour) in colours.enumerated() {
        context.setFillColor(red: colour.0, green: colour.1, blue: colour.2, alpha: 1)
        context.fill(CGRect(x: index % 2 * 306, y: index / 2 * 396, width: 306, height: 396))
      }
    }
    return try CoverDesk.drawn(Array(repeating: page, count: 3))
  }

  /// The colours at some places of a page, measured from its top left as it is seen now. Nil for one out of sight.
  private func inks(_ desk: Desk, page index: Int, at places: [CGPoint]) throws -> [Ink?] {
    let hand = desk.hand
    hand.waitUntilSharp()
    hand.settle(0.5)
    let picture = try Snapshot().picture(of: hand.window, scale: 1)
    // Under the toolbar and its hint, beside the small pages, and over what may lie at the foot.
    let seen = CGRect(x: 160, y: 170, width: hand.window.frame.width - 320, height: hand.window.frame.height - 280)
    return places.map { place in
      let point = hand.onPage(index, place.x, place.y)
      guard seen.contains(point), let colour = picture.colour(x: Int(point.x), y: Int(point.y)) else { return nil }
      return switch (colour.red > 128, colour.green > 128, colour.blue > 128) {
      case (true, false, false): .red
      case (false, true, false): .green
      case (false, false, true): .blue
      case (true, true, false): .yellow
      case (true, true, true): .white
      case (false, false, false): .black
      default: .other
      }
    }
  }

  enum Change: CaseIterable, Sendable { case turnedRight, turnedLeft, cropped }

  @Test(
    "A page that is turned or cropped is shown like that at once, wherever the window begins on it",
    arguments: Change.allCases)
  func turnedWhereverItIs(_ change: Change) async throws {
    let file = try Self.corners()
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Corners.pdf")))
      let id = desk.pages[1].id
      var count = 0
      for down in [0.0, 120, 260, 420] {
        desk.model.go(to: id)
        hand.settle(0.6)
        hand.scroll(down, at: CGPoint(x: hand.window.frame.width / 2, y: 500))
        hand.settle(0.4)
        hand.waitUntilSharp()
        switch change {
        case .turnedRight: desk.model.turnPages([id])
        case .turnedLeft: desk.model.turnPages([id], by: QuarterTurn(3))
        case .cropped:
          // Without its lower half.
          desk.model.cropping = CropFrame(page: id, box: .box(CGRect(x: 0, y: 396, width: 612, height: 396)))
          desk.model.crop(isEverywhere: false)
        }
        let size = desk.pages[1].size
        let places = [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)].map {
          CGPoint(x: size.width * $0.0, y: size.height * $0.1)
        }
        let expected: [Ink] =
          switch change {
          case .turnedRight: [.blue, .red, .yellow, .green]
          case .turnedLeft: [.green, .yellow, .red, .blue]
          case .cropped: [.red, .green, .red, .green]
          }
        let shown = try inks(desk, page: 1, at: places)
        for (ink, right) in zip(shown, expected) where ink != nil {
          count += 1
          #expect(ink == right, "\(down) points down: \(shown)")
        }
        // And back, where the window begins on it now.
        desk.hand.command("z")
        let back = try inks(desk, page: 1, at: [(153, 198), (459, 198), (153, 594), (459, 594)].map(CGPoint.init))
        for (ink, right) in zip(back, [Ink.red, .green, .blue, .yellow]) where ink != nil {
          count += 1
          #expect(ink == right, "back, \(down) points down: \(back)")
        }
      }
      #expect(count > 12, "most of it was seen")
    }
  }

  /// What is left of the page, measured from its bottom left.
  @Test(
    "Black lies where it was put when something is cut off a page, and when that is shown again",
    arguments: [
      CGRect(x: 0, y: 0, width: 612, height: 592), CGRect(x: 0, y: 0, width: 500, height: 792),
      CGRect(x: 0, y: 0, width: 500, height: 592), CGRect(x: 60, y: 90, width: 500, height: 520),
    ])
  func blackAfterACrop(_ part: CGRect) async throws {
    let blank: (CGContext) -> Void = { $0.fill(CGRect(x: 300, y: 20, width: 2, height: 2)) }
    let file = try CoverDesk.drawn([blank, blank])
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(try desk.files.add(file, named: "Blank.pdf")))
      let page = desk.pages[0].id
      // One in the middle, and one that is cut in two at the top.
      desk.model.blackOut([Cover(area: CGRect(x: 100, y: 400, width: 200, height: 40), text: nil)], on: page)
      desk.model.blackOut([Cover(area: CGRect(x: 350, y: 500, width: 100, height: 200), text: nil)], on: page)
      #expect(desk.marks().count == 2)
      // Inside each, right over and right under each of them, from the bottom left of the whole page.
      let places: [(CGPoint, Ink)] = [
        (CGPoint(x: 200, y: 420), .black), (CGPoint(x: 200, y: 450), .white), (CGPoint(x: 200, y: 390), .white),
        (CGPoint(x: 400, y: 510), .black), (CGPoint(x: 400, y: 490), .white), (CGPoint(x: 400, y: 580), .black),
        (CGPoint(x: 400, y: 690), .black), (CGPoint(x: 400, y: 710), .white),
      ]
      @MainActor func check(_ part: CGRect, _ when: String) throws {
        let left = places.filter { part.contains($0.0) }
        let shown = try inks(
          desk, page: 0, at: left.map { CGPoint(x: $0.0.x - part.minX, y: part.maxY - $0.0.y) })
        #expect(shown.count { $0 != nil } > 3)
        for (ink, (place, right)) in zip(shown, left) where ink != nil {
          #expect(ink == right, "\(when), at \(place)")
        }
      }
      let whole = CGRect(x: 0, y: 0, width: 612, height: 792)
      try check(whole, "before")
      desk.model.cropping = CropFrame(page: page, box: .box(part))
      desk.model.crop(isEverywhere: false)
      try check(part, "cropped")
      hand.command("z")
      try check(whole, "shown again")
    }
  }
}
