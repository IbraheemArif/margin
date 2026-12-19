import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// Find, and where the keyboard and the paper are meanwhile.
extension WindowTests {
  private func find(_ text: String, _ desk: Desk) {
    desk.hand.command("f")
    desk.hand.settle(0.4)
    desk.hand.type(text)
    desk.hand.wait {
      if case .found = desk.model.find.result { true } else { desk.model.find.result == .nothing }
    }
    desk.hand.wait { !desk.desk.isMoving }
  }

  /// Whether the place that was found is lit in the part of the window that can be seen.
  private func isLit(_ desk: Desk) -> Bool {
    guard let place = desk.model.currentFound, let sheet = desk.desk.sheet(of: place.page),
      let area = place.areas.first.map(sheet.onDesk)
    else { return false }
    return desk.desk.visible.contains(area)
      && desk.desk.foundAreas.contains { $0.insetBy(dx: -1, dy: -1).contains(area) }
  }

  @Test("What was found is lit when one gets there, and so is the rest while scrolling")
  func foundIsLit() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(Papers.report(12), named: "Report.pdf")
      #expect(desk.hand.open(file))
      self.find("Part 9", desk)
      #expect(desk.model.currentPage == desk.pages[8].id && self.isLit(desk))
      desk.hand.press(.escape)
      self.find("Part", desk)
      #expect(desk.model.foundPlaces.count == 12)
      desk.hand.scroll(-3_000)
      desk.hand.settle(0.3)
      let seen = desk.desk.foundAreas.filter { $0.intersects(desk.desk.visible) }
      #expect(!seen.isEmpty, "the places one scrolls past are lit")
    }
  }

  @Test("After Find the caret is where it was, and the paper stays at what was found")
  func backToTyping() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      desk.hand.type("Nora")
      desk.hand.press(.left)
      self.find("anything", desk)
      #expect(desk.desk.typedCaret == nil, "the keys go to the field")
      desk.hand.press(.escape)
      desk.hand.settle(0.2)
      #expect(desk.desk.typedCaret != nil)
      desk.hand.type("SS")
      #expect(desk.model.typedText == "NorSSa" && desk.model.sheet == nil)
      // The same with the pointer alone.
      #expect(desk.hand.press("Find"))
      desk.hand.settle(0.4)
      desk.hand.type("city")
      #expect(desk.model.find.text == "city" && desk.model.typedText == "NorSSa")
      #expect(desk.hand.press("Close find"))
      desk.hand.settle(0.3)
      desk.hand.type("!")
      #expect(desk.model.typedText == "NorSS!a")
    }
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("ab")
      self.find("tenant may paint", desk)
      let there = desk.desk.scrolledTo.y
      #expect(there > 300)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(desk.desk.scrolledTo.y == there && desk.model.typing != nil)
      desk.hand.type("c")
      #expect(desk.model.typedText == "abc" && desk.desk.scrolledTo.y < 200)
    }
  }

  @Test("The keyboard stays where the person puts it while Find is open")
  func keyboardDuringFind() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("know")
      // Still looking.
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      let before = desk.desk.scrolledTo.y
      desk.hand.type("Nora")
      #expect(desk.hand.wait { desk.model.currentFound != nil })
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.type(" Ellis")
      #expect(desk.model.typedText == "Nora Ellis" && desk.desk.scrolledTo.y == before)
      desk.hand.command("g")
      desk.hand.settle(0.3)
      desk.hand.type("!")
      #expect(desk.model.typedText == "Nora Ellis!" && desk.model.find.text == "know")
      // The same key goes back to the field, also while Find is open.
      desk.hand.command("f")
      desk.hand.settle(0.2)
      #expect((desk.hand.window.firstResponder as? NSTextView)?.isFieldEditor == true)
    }
    try await Desk.work(.agreement) { desk in
      desk.take("t")
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("olive")
      desk.hand.click(desk.hand.onPage(0, 320, 180))
      desk.hand.type("Who")
      #expect(desk.hand.wait { desk.model.currentFound != nil })
      desk.hand.settle(0.5)
      #expect(desk.desk.scrolledTo.y == 0 && desk.model.typedText == "Who")
    }
  }

  @Test("A mistyped word doesn't lead away from the places before it")
  func mistyped() async throws {
    try await Desk.work(.agreement) { desk in
      self.find("olive", desk)
      #expect(desk.model.currentPage == desk.pages[1].id)
      for _ in 0..<5 { desk.hand.press(.delete) }
      desk.hand.type("ellis")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 2 })
      #expect(desk.model.find.result == .found(current: 1, total: 2), "it stands on page 1 too")
    }
  }

  @Test("Escape on the page closes Find after everything else")
  func escapeClosesFind() async throws {
    try await Desk.work(.agreement) { desk in
      self.find("heating", desk)
      desk.take("d")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 300, 250))
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 300, 250))
      desk.model.choose(.draw)
      desk.hand.press(.escape)
      #expect(desk.model.tool == nil && desk.model.find.isOpen)
      desk.hand.press(.escape)
      #expect(!desk.model.find.isOpen && desk.desk.foundAreas.isEmpty)
    }
  }

  @Test("What was found follows the pages when they are turned or held back")
  func pagesChangeDuringFind() async throws {
    try await Desk.work(.agreement) { desk in
      self.find("whitlock", desk)
      let count = desk.model.foundPlaces.count
      let before = try #require(desk.model.currentFound)
      desk.model.turnPages([before.page])
      #expect(!desk.model.foundPlaces.contains(before), "nothing is lit in a wrong place")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == count })
      #expect(desk.model.find.result == .found(current: 1, total: count))
      let area = try #require(desk.model.currentFound?.areas.first)
      #expect(area.height > area.width, "the words lie on their side now")
      let onFirst = desk.model.foundPlaces.count { $0.page == before.page }
      desk.model.holdBack([before.page])
      #expect(desk.hand.wait { desk.model.foundPlaces.count == count - onFirst })
      desk.hand.command("g")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(self.isLit(desk))
    }
  }

  @Test("What was written on the page is found too, and pages that are pictures are named")
  func findingWhatWasWritten() async throws {
    try await Desk.work(.form) { desk in
      desk.hand.click(desk.hand.onPage(0, 150, 115))
      desk.hand.type("Nora Ellis")
      desk.take("t")
      desk.model.choose(.text)
      desk.hand.click(desk.hand.onPage(0, 100, 420))
      desk.hand.type("Ask Nora")
      desk.hand.press(.enter)
      desk.hand.type("Ellis")
      desk.hand.press(.escape)
      self.find("nora ellis", desk)
      try #require(desk.model.foundPlaces.map(\.areas.count) == [1, 2])
      #expect(self.isLit(desk))
      #expect((desk.model.foundPlaces[0].areas[0].width) < 80, "only the words are lit")
      #expect(desk.model.message == nil)
    }
    try await Desk.work(.statement) { desk in
      let photo = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      desk.model.insert([photo], at: 1)
      #expect(desk.hand.wait { desk.pages.count == 2 })
      self.find("rent", desk)
      #expect(desk.model.find.result == .found(current: 1, total: 1))
      #expect(desk.model.message?.title == "Find can’t read page 2.")
      desk.hand.press(.escape)
      #expect(desk.model.message == nil, "it is only about Find")
    }
  }

  @Test("What was found out of sight isn't covered or marked when a tool is picked up")
  func foundOutOfSight() async throws {
    try await Desk.work(.agreement) { desk in
      for key in ["5", "1"] {
        if key == "1" {
          desk.model.choose(.highlighter)
          desk.hand.press(.escape)
        }
        for isSeen in [false, true] {
          self.find("heating", desk)
          desk.hand.press(.escape)
          #expect(desk.hand.wait { desk.model.selectedText == "heating" })
          if !isSeen {
            desk.hand.scroll(1_000)
            desk.hand.settle(0.3)
          }
          desk.hand.command(key)
          #expect(!desk.model.hasSelectedWords)
          #expect(desk.marks().count == (isSeen ? 1 : 0), "\(key), \(isSeen)")
          while desk.model.tool != nil { desk.hand.press(.escape) }
          desk.desk.scroll(to: .zero)
          if isSeen { desk.hand.command("z") }
        }
      }
    }
  }

  @Test("On a form what was found stays selected, and the other button offers the word under it")
  func wordsOnAForm() async throws {
    try await Desk.work(.form) { desk in
      #expect(desk.model.tool == .fill)
      self.find("foundry", desk)
      desk.hand.press(.escape)
      #expect(desk.hand.wait { desk.model.selectedText == "Foundry" })
      desk.hand.press(.escape)
      for tool in [TrayTool.text, .sign] {
        desk.model.choose(tool)
        desk.model.sheet = nil
        desk.readWords()
        let menu = desk.menu(at: desk.hand.onPage(0, 70, 48))
        #expect(menu?.items.map(\.title).contains("Copy") == true, "\(tool)")
        #expect(desk.model.selectedText == "patient" || desk.model.selectedText == "New")
        desk.model.select(nil)
      }
    }
  }
}
