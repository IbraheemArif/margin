import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// Looking at what is private, and putting down what was saved, without a pointer.
extension WindowTests {
  private func withPrivateDetails(_ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "places-\(UUID().uuidString).pdf")
      let lines = ["Write to nora.ellis@example.com today", "and to olive@example.org as well"]
      try Scans.file([lines, ["Nothing here"], [lines[1]]]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      try work(hand)
    }
  }

  @Test("Tab goes from one private place to the next, Space leaves one as it is, and Return blacks out the others")
  func privatePlacesByKeyboard() async throws {
    try await withPrivateDetails { hand in
      let (model, desk) = (hand.model, hand.desk)
      // It may have been in the small pages.
      hand.command("p", .control)
      model.beginHiding()
      #expect(hand.window.firstResponder === desk.view)
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      #expect(desk.accessibility.said == "2 details in 3 places. Tab goes from one place to the next.")
      #expect(model.hiding?.inHand == nil && desk.overlay.placeInHand.isEmpty)
      hand.press(.tab)
      #expect(model.hiding?.inHand == 0 && desk.accessibility.said.hasPrefix("Email address, nora.ellis@example.com"))
      let place = try #require(model.hiding?.found[0].place)
      let sheet = try #require(desk.sheet(of: place.page))
      #expect(desk.overlay.placeInHand.first?.contains(sheet.onDesk(place.areas[0])) == true)
      let top = desk.origin.y
      hand.key(" ", code: 49)
      hand.key(" ", code: 49, isHeld: true)
      #expect(model.hiding?.covered.count == 2 && desk.accessibility.said.hasSuffix("stays as it is"))
      #expect(desk.origin.y == top, "the paper stays")
      hand.press(.tab)
      hand.press(.tab)
      #expect(model.hiding?.inHand == 2)
      hand.wait { !desk.isMoving }
      #expect(model.currentPage == model.packet.pages[2].id && desk.origin.y > top, "the paper follows")
      // A page that comes into view is drawn a moment later.
      #expect(hand.wait { desk.overlay.placeInHand.count == 1 && desk.overlay.foundAreas.count >= 1 })
      hand.press(.backTab)
      #expect(model.hiding?.inHand == 1)
      // After the last one it goes on to the next part of the window.
      hand.press(.tab)
      hand.press(.tab)
      #expect(hand.window.firstResponder !== desk.view && model.hiding != nil && model.hiding?.inHand == nil)
      desk.takeKeyboard()
      hand.press(.tab)
      hand.press(.enter)
      #expect(hand.wait(20) { model.packet.pages.map(\.blackoutCount) == [1, 0, 1] } && model.hiding == nil)
      #expect(desk.overlay.placeInHand.isEmpty)
    }
  }

  @Test("VoiceOver finds a check box for each private place, and nothing else on a page until that is decided")
  func privatePlacesByName() async throws {
    try await withPrivateDetails { hand in
      let (model, desk) = (hand.model, hand.desk)
      model.add(.box(CGRect(x: 100, y: 200, width: 80, height: 40)), to: model.packet.pages[0].id)
      @MainActor func parts(_ page: Int) -> [NSAccessibilityElement] {
        (desk.accessibility.elements[page].accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
      }
      #expect(parts(0).map { $0.accessibilityLabel() } == ["Box"])
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      #expect(parts(0).map { $0.accessibilityRole() } == [.checkBox, .checkBox] && parts(1).isEmpty)
      let first = try #require(parts(0).first)
      #expect(first.accessibilityLabel()?.hasPrefix("Email address, nora.ellis@example.com") == true)
      #expect(first.accessibilityValue() as? Int == 1 && hand.window.frame.contains(first.accessibilityFrame()))
      #expect(first.accessibilityPerformPress() && model.hiding?.covered.count == 2)
      #expect(parts(0).first?.accessibilityValue() as? Int == 0)
      parts(0).last?.setAccessibilityFocused(true)
      #expect(model.hiding?.inHand == 1 && parts(0).last?.isAccessibilityFocused() == true)
      // A kind that isn't wanted isn't there to be covered, and the keys pass over it. A part of it was left, so the first
      // press takes all of it.
      model.toggleHiding(.email)
      model.toggleHiding(.email)
      #expect(parts(0).isEmpty && model.hiding?.inHand == nil && desk.overlay.placeInHand.isEmpty)
      hand.press(.escape)
      #expect(model.hiding == nil && parts(0).map { $0.accessibilityLabel() } == ["Box"])
      #expect(!first.accessibilityPerformPress(), "it is gone")
    }
  }

  @Test("What was saved is put down without a pointer: in a blank, on a page, and with Return")
  func savedThingsWithoutAPointer() async throws {
    try await Desk.work(.form, hasSignature: true) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let spoken = desk.desk.accessibility
      let lines = model.allBlanks.filter { $0.blank.kind == .line }
      let thing = try #require(model.savedThings.first { $0.kind == .detail })
      @MainActor func element(_ blank: FormBlank) throws -> NSAccessibilityElement {
        let parts = (spoken.elements[0].accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
        return try #require(parts.first { $0.accessibilityLabel() == blank.name })
      }
      model.takeSaved(thing.id)
      #expect(model.carried == thing.id)
      #expect(try element(lines[1].blank).accessibilityPerformPress())
      #expect(model.carried == nil && model.answer(in: lines[1].place)?.answer?.value == thing.value)

      // Return on the blank in hand, which goes on as it does after a press on the row.
      model.takeSaved(thing.id)
      model.goToBlank(lines[2].place)
      #expect(model.carried == thing.id)
      hand.press(.enter)
      #expect(model.carried == nil && model.answer(in: lines[2].place)?.answer?.value == thing.value)
      #expect(model.activeBlank != lines[2].place)

      // On a page, where it can be seen.
      model.endTyping()
      let before = desk.marks().count
      model.takeSaved("stamp PAID")
      #expect(spoken.elements[0].accessibilityPerformPress())
      #expect(desk.marks().count == before + 1 && model.carried == nil)
      let sheet = try #require(desk.desk.sheet(of: desk.pages[0].id))
      let stamp = try #require(desk.marks().last)
      #expect(desk.desk.visible.contains(sheet.onDesk(stamp.frame)))

      // A signature isn't words, and takes none away.
      model.goToBlank(lines[2].place)
      let signature = try #require(model.savedThings.first { $0.isSignature })
      model.takeSaved(signature.id)
      #expect(model.carried == signature.id && model.answer(in: lines[2].place)?.answer?.value == thing.value)
      if let line = model.allBlanks.first(where: { $0.blank.kind == .signature }) {
        model.goToBlank(line.place)
        hand.press(.enter)
        #expect(model.signature(on: line.place) != nil && model.carried == nil)
      }
    }
  }
}
