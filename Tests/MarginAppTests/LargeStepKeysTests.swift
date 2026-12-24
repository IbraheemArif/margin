import AppKit
import DeskKit
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// Keys and commands that come one right after the other, before the window gets to do anything else: a quick hand, or a
/// Mac that is busy. Whatever they do has to come after a large step that is still being worked out.
@MainActor
private struct QuickHand {
  let hand: Hand
  private var window: NSWindow { hand.window }

  private func key(_ letters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber, context: nil, characters: letters, charactersIgnoringModifiers: letters,
        isARepeat: false, keyCode: code))
  }

  func type(_ text: String) throws { for letter in text { window.sendEvent(try key(String(letter), 0)) } }
  func enter() throws { window.sendEvent(try key("\r", 36)) }

  /// As the Mac does it: the window first, and then the menu, which asks whether it can. False if it can't.
  func command(_ letter: String, _ more: NSEvent.ModifierFlags = []) throws -> Bool {
    let flags = more.union(.command)
    if window.performKeyEquivalent(with: try key(letter, 0, flags)) { return true }
    let item = try #require(
      hand.menuItems.first {
        $0.action != nil && $0.keyEquivalent.lowercased() == letter
          && $0.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]) == flags
      })
    return choose(item)
  }

  /// With the mouse, from the menu bar. No key and no press reaches the window then.
  func choose(_ item: NSMenuItem) -> Bool {
    guard hand.isEnabled(item), let action = item.action else { return false }
    var next = window.firstResponder
    while let responder = next {
      if responder.responds(to: action) { return responder.tryToPerform(action, with: item) }
      next = responder === window ? hand.controller : responder.nextResponder
    }
    return false
  }

  func item(_ action: Selector) throws -> NSMenuItem { try #require(hand.menuItems.first { $0.action == action }) }
}

extension WindowTests {
  nonisolated private static let many = 600

  /// Six hundred small black areas on the first page, in one step, all of them there.
  private func cover(_ desk: Desk) throws {
    let covers = (0..<Self.many).map { index in
      Cover(area: CGRect(x: 20 + (index % 60) * 3, y: 8 + (index / 60) * 3, width: 2, height: 2), text: "a")
    }
    desk.model.blackOut(covers, on: desk.pages[0].id)
    try #require(desk.hand.wait(60) { desk.model.heldDetailCount == Self.many })
    desk.hand.settle(0.5)
  }

  /// The same, asked for and still being worked out.
  private func beginCovering(_ model: DocumentModel) {
    let page = model.packet.pages[0].id
    model.change(many: Self.many) { packet in
      let gesture = Packet.Gesture()
      for index in 0..<Self.many {
        try packet.add(
          .blackout(CGRect(x: 20 + (index % 60) * 3, y: 8 + (index / 60) * 3, width: 2, height: 2), text: "a"),
          to: page,
          during: gesture)
      }
    } then: { _ in
    }
    #expect(model.largeStep != nil && model.heldDetailCount == 0)
  }

  @Test("What is typed right after a large Undo stands there, all of it", arguments: ["", "Ellis"])
  func typingAfterALargeUndo(_ before: String) async throws {
    try await Desk.work(.form) { desk in
      let (hand, model, quick) = (desk.hand, desk.model, QuickHand(hand: desk.hand))
      try #require(hand.wait { !model.allBlanks.isEmpty })
      let blank = try #require(model.allBlanks.first { $0.blank.kind != .signature && $0.blank.choice == nil }?.blank)
      desk.take("f")
      let place = hand.onPage(0, blank.area.midX, 792 - blank.area.midY)
      if !before.isEmpty {
        hand.click(place)
        hand.type(before)
        hand.press(.escape)
        hand.settle(0.5)
      }
      try cover(desk)
      desk.take("f")
      hand.click(place)
      try #require(model.typing != nil && model.typedText == before)
      let view = try #require(hand.window.firstResponder as? TypingView)
      view.setSelectedRange(NSRange(location: before.utf16.count, length: 0))
      #expect(try quick.command("z"))
      #expect(model.largeStep != nil && model.heldDetailCount == Self.many)
      try quick.type(" Nora")
      hand.settle(0.5)
      #expect(model.heldDetailCount == 0 && model.typedText == before + " Nora" && view.string == before + " Nora")
    }
  }

  @Test("A blank page right after a large Undo that takes pages away", arguments: [false, true])
  func blankPageAfterALargeUndo(isPressed: Bool) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, quick) = (desk.hand, desk.model, QuickHand(hand: desk.hand))
      let page = StrangeFiles.rawPages(1).data
      let files = try (0..<Self.many).map { try desk.files.add(page, named: "Invoice \($0).pdf") }
      let count = model.packet.pages.count
      _ = model.insert(files, at: count, goesThere: true)
      try #require(hand.wait(120) { model.packet.pages.count == count + Self.many })
      hand.settle(1)
      let last = model.packet.pages.last?.id
      #expect(try quick.command("z"))
      #expect(model.largeStep != nil && model.packet.pages.count == count + Self.many)
      // The button under the small pages speaks of the last one. VoiceOver presses it without a press on the window.
      if isPressed { model.insertBlankPage(after: last) } else { #expect(try quick.command("n", .option)) }
      hand.settle(0.5)
      #expect(model.packet.pages.count == count + 1 && model.largeStep == nil)
    }
  }

  @Test(
    "Undo right after a large step takes it back, Redo brings it again, by key and from the menu",
    arguments: [true, false])
  func stepsRightAfterEachOther(byKey: Bool) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, quick) = (desk.hand, desk.model, QuickHand(hand: desk.hand))
      beginCovering(model)
      // The button in the bar only says that there is something to take back, and waits for nothing.
      hand.controller.showSteps()
      #expect(model.largeStep != nil && hand.controller.state.undo.isEnabled)
      let undo = try byKey ? quick.command("z") : quick.choose(quick.item(#selector(DocumentWindow.undo(_:))))
      #expect(undo)
      let redo = try byKey ? quick.command("z", .shift) : quick.choose(quick.item(#selector(DocumentWindow.redo(_:))))
      #expect(redo)
      #expect(hand.wait(20) { model.largeStep == nil } && model.heldDetailCount == Self.many)
    }
  }

  @Test("What only looks at the document waits for nothing")
  func lookingWaitsForNothing() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      beginCovering(model)
      let window = hand.window
      let middle = CGPoint(x: window.frame.width / 2, y: window.frame.height / 2)
      for type in [NSEvent.EventType.mouseMoved, .leftMouseDragged, .leftMouseUp] {
        let event = NSEvent.mouseEvent(
          with: type, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
        window.sendEvent(try #require(event))
      }
      let wheel = try #require(
        CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0))
      window.sendEvent(try #require(NSEvent(cgEvent: wheel)))
      #expect(model.largeStep != nil && model.heldDetailCount == 0)
      // And a key does.
      try QuickHand(hand: hand).type("t")
      #expect(model.largeStep == nil && model.heldDetailCount == Self.many && model.tool == .text)
    }
  }
}
