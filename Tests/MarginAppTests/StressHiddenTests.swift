import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// What it costs to know what is hidden, in long documents. See `Stress` for how to run it.

extension WindowTests {
  @Test(
    "What is blacked out in a long document, and what a copy has to know about it", .enabled(if: Stress.isAsked),
    arguments: Stress.pages ?? (Stress.isFull ? [1_000, 5_000] : [60]))
  func stressHidden(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      let name = "\(pages.formatted()) pages, what is hidden"
      @MainActor func middle(_ times: Int = 3, _ measure: () -> Double) -> String {
        Stress.ms((0..<times).map { _ in measure() }.sorted()[times / 2])
      }
      let opening = middle(7) {
        var time = 0.0
        _ = Stress.closing { hand in
          time = Stress.measure(hand, { _ = hand.tryOpen(file) }, until: { hand.hasSharpDesk }).time
        }
        return time
      }
      Stress.note(name, "open and sharp in \(opening)")
      _ = Stress.closing { hand in
        #expect(hand.tryOpen(file) == nil)
        let model = hand.model
        let ids = model.packet.pages.map(\.id)
        hand.wait { !hand.desk.wordsAreMissing }
        var held = 0.0
        let cover = Cover(area: CGRect(x: 126, y: 47, width: 100, height: 12), text: "Nora Ellis, 555-0101")
        let covering = middle {
          let time = Stress.measure(hand, { model.blackOut([cover], on: ids[0]) }, until: { true }).time
          // It looks for the same elsewhere, and nobody should feel that.
          let end = ContinuousClock.now + .seconds(2)
          held = max(held, Stress.measure(hand, {}, until: { .now > end }).held)
          model.undo()
          hand.settle(0.3)
          return time
        }
        Stress.note(name, "covering: \(covering), held at most \(Stress.ms(held)) while it looks for the same")
        // One black area from here on, so that every copy has to know about it. The name stands on every page, twice.
        let offering = Stress.measure(
          hand, most: 300, { model.blackOut([cover], on: ids[0]) }, until: { model.isSaid(SameElsewhere.id) })
        Stress.note(
          name, "until all places are offered: \(Stress.ms(offering.time)), held at most \(Stress.ms(offering.held))")
        let part = Array(ids.suffix(20))
        @MainActor func copying(_ pages: [Page.ID]?) -> Double {
          let copy = Stress.measure(
            hand, most: 120, { model.send(aim: .save, only: pages) }, until: { model.sheet != .lastLook(.working) })
          held = max(held, copy.held)
          model.leaveSheet()
          hand.settle(0.2)
          return copy.time
        }
        held = 0
        Stress.note(name, "a copy of 20 pages: \(middle(15) { copying(part) }), held at most \(Stress.ms(held))")
        held = 0
        let first = Array(ids.prefix(20))
        Stress.note(
          name,
          "a copy of 20 pages with the black one: \(middle(5) { copying(first) }), held at most \(Stress.ms(held))")
      }
    }
  }

  @Test("A drag with Black out over a crowded page", .enabled(if: Stress.isAsked))
  func stressDragOverWords() async throws {
    let lines = Stress.isFull ? 360 : 60
    let line = "The flat at the harbour is let to Whitlock Ellis from June on"
    let desk = try CoverDesk(CoverDesk.pdf([(0..<lines).map { (line, 20, 780 - CGFloat($0) * 760 / CGFloat(lines)) }]))
    var reading: [Double] = []
    for _ in 0..<5 {
      let start = ContinuousClock.now
      _ = try await PDFKitReader().words(on: desk.page(0))
      reading.append(Stress.milliseconds(ContinuousClock.now - start))
    }
    let words = try await desk.words()
    let clock = ContinuousClock()
    let from = CGPoint(x: words[0].area.midX, y: words[0].area.midY)
    let drag = try #require(CoveringDrag(from: 0, on: from, among: words))
    let moves = (1...20).map { step in
      Stress.milliseconds(clock.measure { _ = drag.black(to: CGPoint(x: 380, y: 780 - CGFloat(step) * 38)) })
    }.sorted()
    Stress.note(
      "Black out over a page of \(words.count.formatted()) words",
      "read in \(Stress.ms(reading.sorted()[2])); a move of the hand \(Stress.ms(moves[10])), at most \(Stress.ms(moves[19]))"
    )
    await desk.close()
  }

  @Test(
    "Three black areas on every page of a long document, and a copy of a few pages", .enabled(if: Stress.isAsked),
    arguments: Stress.pages ?? (Stress.isFull ? [1_000] : [60]))
  func stressBlackEverywhere(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    // Three on every page, and all of them say something else.
    var packet = Packet(try SourceFile(opening: file))
    for (number, page) in packet.pages.enumerated() {
      for row in 0..<3 {
        let area = CGRect(x: 72, y: 200 + CGFloat(row) * 40, width: 120, height: 14)
        try packet.add(.blackout(area, text: "Nora Ellis 4471 \(100_000 + number * 3 + row)"), to: page.id)
      }
    }
    let black = packet
    try await Desk.onRunLoop {
      let name = "\((pages * 3).formatted()) black areas on \(pages.formatted()) pages"
      _ = Stress.closing { hand in
        #expect(hand.tryOpen(file) == nil)
        let model = hand.model
        _ = model.change { $0 = black }
        hand.settle(1)
        let last = Array(model.packet.pages.map(\.id).suffix(20))
        let copy = Stress.measure(
          hand, most: 300, { model.send(aim: .save, only: last) }, until: { model.sheet != .lastLook(.working) })
        Stress.note(
          name,
          "a copy of 20 pages: \(copy.isDone ? Stress.ms(copy.time) : "over 5 minutes"), held at most \(Stress.ms(copy.held))"
        )
        model.leaveSheet()
      }
    }
  }
}
