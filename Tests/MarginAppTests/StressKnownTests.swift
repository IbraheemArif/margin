import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// What the window has to know about thousands of pages, and how long the main thread is held for it. See `Stress` for
// how to run it.

extension WindowTests {
  @Test(
    "What is known of each page: gliding, moving, typing, blacking out everything and picking pages",
    .enabled(if: Stress.isAsked), arguments: Stress.pages ?? (Stress.isFull ? [1_000, 5_000] : [60, 240]))
  func stressKnown(pages: Int) async throws {
    let file = Stress.file("Text \(pages).pdf") { StrangeFiles.text(pages) }
    try await Desk.onRunLoop {
      _ = Stress.closing { hand in
        if let outcome = hand.tryOpen(file) { return Stress.note("Known", outcome) }
        hand.waitUntilSharp()
        Self.measureKnown(hand, name: "Known, \(pages.formatted()) pages")
      }
    }
  }

  @MainActor
  static func measureKnown(_ hand: Hand, name: String) {
    let model = hand.model
    let pages = model.packet.pages
    // Right after opening, while the pages are still looked through for blanks, and then once more when they are.
    let fresh = Stress.glide(hand, by: 900, frames: 1_200, until: Self.after(60))
    Stress.note(name, "gliding while the pages are read \(fresh)")
    let reading = Stress.measure(hand, most: 300, {}, until: { model.lookedThrough.isEmpty })
    Stress.note(name, "all are read \(Stress.ms(reading.time)) later, held \(Stress.ms(reading.held))")
    hand.settle(1)
    model.desk?.reveal(pages[0].id, nil, isGentle: false)
    hand.waitUntilSharp()
    Stress.note(name, "gliding when they are read \(Stress.glide(hand, by: 900, frames: 600, until: Self.after(60)))")
    // The same as fast as a hand throws the paper, which is still seventeen pages a second.
    model.desk?.reveal(pages[pages.count / 2].id, nil, isGentle: false)
    hand.waitUntilSharp()
    Stress.note(name, "gliding as a hand does it \(Stress.glide(hand, by: 120, frames: 600, until: Self.after(60)))")
    Self.measureSteps(hand, name: name)

    let grid = Stress.measure(
      hand, { model.press(ToolbarPlace.pickPages) },
      until: {
        hand.settle(0.5); return true
      })
    let one = Stress.measure(
      hand, { model.pickPage(pages[3].id) },
      until: {
        hand.settle(0.3); return true
      })
    let all = Stress.measure(
      hand, { model.pickAll() },
      until: {
        hand.settle(0.5); return true
      })
    let none = Stress.measure(
      hand, { model.leaveGrid() },
      until: {
        hand.settle(0.5); return true
      })
    Stress.note(
      name,
      "Pick pages held \(Stress.ms(grid.held)), picking one \(Stress.ms(one.held)), all \(Stress.ms(all.held)), "
        + "closing \(Stress.ms(none.held))")

    // Three places on each page, as Find private finds them.
    var places: [PrivatePlace] = []
    for (number, page) in pages.enumerated() {
      for (index, kind) in [PrivateKind.name, .phone, .email].enumerated() {
        let area = CGRect(x: 72 + CGFloat(index) * 110, y: 46, width: 90, height: 12)
        places.append(
          PrivatePlace(kind: kind, place: FoundPlace(page: page.id, areas: [area], text: "\(kind) \(number)")))
      }
    }
    let hiding = Hiding.showing(places, in: model)
    model.hidingPages = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
    model.hiding = hiding
    hand.settle(0.5)
    let count = hiding.found.count
    let hidingAll = Stress.measure(hand, most: 600, { model.hideWhatWasFound() }) {
      hand.settle(0.02)
      return model.heldDetailCount == count
    }
    let after = Stress.measure(
      hand, {},
      until: {
        hand.settle(0.5); return true
      })
    Stress.note(
      name,
      "blacking out \(model.heldDetailCount) places \(Stress.ms(hidingAll.time)), held \(Stress.ms(hidingAll.held)), "
        + "and \(Stress.ms(after.held)) after it")
    model.desk?.reveal(pages[pages.count / 2].id, nil, isGentle: false)
    hand.waitUntilSharp()
    Stress.note(name, "gliding with them \(Stress.glide(hand, by: 120, frames: 600, until: Self.after(30)))")
    Self.measureSteps(hand, name: name + ", all with black areas")
    for (what, step) in [
      ("undoing", { model.undo() }), ("doing again", { model.redo() }), ("undoing", { model.undo() }),
    ]
      as [(String, () -> Void)]
    {
      let goal = model.heldDetailCount == 0 ? count : 0
      let time = Stress.measure(hand, most: 600, step) {
        hand.settle(0.02)
        return model.heldDetailCount == goal
      }
      let after = Stress.measure(
        hand, {},
        until: {
          hand.settle(0.5); return true
        })
      Stress.note(name, "\(what) that \(Stress.ms(time.time)), held \(Stress.ms(max(time.held, after.held)))")
    }
  }

  /// Nobody waits longer than this for frames that take a second each.
  private static func after(_ seconds: Double) -> () -> Bool {
    let end = Date().addingTimeInterval(seconds)
    return { Date() > end }
  }

  /// Moving a box with the pointer and typing, each on the last page.
  @MainActor
  private static func measureSteps(_ hand: Hand, name: String) {
    let model = hand.model
    let last = model.packet.pages.count - 1
    let page = model.packet.pages[last]
    let before = page.marks
    model.desk?.reveal(page.id, nil, isGentle: false)
    hand.waitUntilSharp()
    model.choose(nil)
    model.add(.box(CGRect(x: 100, y: 300, width: 200, height: 120)), to: page.id)
    hand.settle(0.3)
    hand.mouse(.leftMouseDown, hand.onPage(last, 100, 450))
    let moving = (0..<60).map { step in
      Stress.step(hand) { hand.mouse(.leftMouseDragged, hand.onPage(last, 100 + Double(step), 450)) }
    }
    let end = Stress.step(hand) { hand.mouse(.leftMouseUp, hand.onPage(last, 200, 450)) }
    Stress.note(name, "moving a box \(Stress.Frames(moving)), letting go of it \(Stress.ms(end))")
    model.undo()
    model.undo()
    model.beginText(at: CGPoint(x: 100, y: 500), on: page)
    hand.settle(0.3)
    // Waiting for the next letter is a part of each, so only what holds the main thread counts.
    let typing = "The tenant pays the rent on.".map { letter in
      Stress.measure(
        hand, { hand.type(String(letter)) },
        until: {
          hand.settle(0.01); return true
        }
      ).held
    }
    Stress.note(name, "typing a letter, held: \(Stress.Frames(typing))")
    model.endTyping()
    while model.packet.pages[last].marks != before { model.undo() }
    // One that is saved meanwhile shows what collecting it costs.
    let saving = Stress.measure(
      hand, {},
      until: {
        hand.settle(1.5); return true
      })
    Stress.note(name, "resting afterwards, held \(Stress.ms(saving.held))")
  }
}

extension Stress {
  /// Everything the main thread does about one event, until the next picture could be on the screen.
  @MainActor
  static func step(_ hand: Hand, _ work: () -> Void) -> Double {
    let start = ContinuousClock.now
    autoreleasepool {
      work()
      for _ in 0..<3 { CFRunLoopRunInMode(.defaultMode, 0, true) }
      hand.window.contentView?.layoutSubtreeIfNeeded()
      CATransaction.flush()
    }
    return milliseconds(ContinuousClock.now - start)
  }
}
