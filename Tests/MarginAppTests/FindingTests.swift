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
    try await Desk.report(12) { desk in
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
      #expect(desk.isInField)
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
    try await Desk.work(.agreement) { desk in
      let box = Mark.box(CGRect(x: 60, y: 60, width: 90, height: 60))
      desk.model.add(box, to: desk.pages[0].id)
      self.find("whitlock", desk)
      #expect(desk.isInField)
      desk.hand.click(CGPoint(x: 160, y: 400))
      #expect(desk.isOnPaper)
      desk.hand.command("g")
      desk.hand.settle(0.4)
      #expect(desk.model.find.result == .found(current: 2, total: 7) && desk.isOnPaper)
      desk.model.select(box.id)
      desk.hand.press(.delete)
      #expect(desk.model.find.text == "whitlock" && desk.marks().isEmpty)
      desk.hand.command("f")
      #expect(desk.isInField)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(!desk.model.find.isOpen && desk.isOnPaper)
    }
  }

  @Test("Whoever goes to another page while Find still looks stays there")
  func goingElsewhere() async throws {
    try await Desk.report(6) { desk in
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("part")
      #expect(desk.model.find.result == .looking)
      desk.hand.click(Desk.small(3))
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 6 })
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.settle(0.5)
      #expect(desk.model.currentPage == desk.pages[3].id)
      #expect(desk.model.find.result == .found(current: 4, total: 6))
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

  @Test("Escape on the page closes Find after everything else, and then the message")
  func escapeClosesFind() async throws {
    try await Desk.work(.agreement) { desk in
      self.find("heating", desk)
      desk.take("d")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 300, 250))
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 300, 250))
      desk.model.choose(.draw)
      desk.model.say("Something went wrong.", kind: .problem)
      desk.hand.press(.escape)
      #expect(desk.model.tool == nil && desk.model.find.isOpen)
      desk.hand.press(.escape)
      #expect(!desk.model.find.isOpen && desk.desk.foundAreas.isEmpty)
      desk.hand.settle(0.3)
      #expect(desk.model.message != nil)
      desk.model.select(nil)
      desk.hand.press(.escape)
      #expect(desk.model.message == nil)
    }
  }

  @Test("What was found follows the pages when they are turned or held back, and the paper stays")
  func pagesChangeDuringFind() async throws {
    try await Desk.work(.agreement) { desk in
      self.find("whitlock", desk)
      let count = desk.model.foundPlaces.count
      let before = try #require(desk.model.currentFound)
      let place = desk.desk.scrolledTo
      desk.model.turnPages([before.page])
      #expect(!desk.model.foundPlaces.contains(before), "nothing is lit in a wrong place")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == count })
      #expect(desk.model.find.result == .found(current: 1, total: count))
      let area = try #require(desk.model.currentFound?.areas.first)
      #expect(area.height > area.width, "the words lie on their side now")
      #expect(desk.desk.scrolledTo == place)
      let onFirst = desk.model.foundPlaces.count { $0.page == before.page }
      desk.model.holdBack([before.page])
      #expect(desk.hand.wait { desk.model.foundPlaces.count == count - onFirst })
      desk.hand.command("g")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(self.isLit(desk))
    }
  }

  @Test(
    "What was written on the page is found too, and words on pictures as well, and it is said where one can be missed")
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
      // The new page is out of sight, so a message says where it is. That has nothing to do with Find.
      #expect(desk.hand.wait { desk.model.message?.title == "1 page added after page 1." })
      #expect(desk.model.message?.action == "Show")
      desk.hand.press(.escape)
      try #require(desk.model.message == nil)
      self.find("rent", desk)
      #expect(desk.model.find.result == .found(current: 1, total: 1))
      #expect(desk.model.message == nil)
      desk.hand.press(.escape)
      self.find("photographed", desk)
      #expect(desk.hand.wait { desk.model.foundPlaces.map(\.page) == [desk.pages[1].id] })
      desk.hand.press(.escape)
      self.find("zebra", desk)
      #expect(desk.hand.wait { desk.model.message?.title == "Page 2 is a scan." })
      desk.hand.press(.escape)
      #expect(desk.model.message == nil, "it is only about Find")
    }
  }

  @Test("What was found out of sight isn't covered or marked when a tool is picked up")
  func foundOutOfSight() async throws {
    try await Desk.work(.agreement) { desk in
      for key in ["b", "h"] {
        for isSeen in [false, true] {
          self.find("heating", desk)
          desk.hand.press(.escape)
          #expect(desk.hand.wait { desk.model.selectedText == "heating" })
          if !isSeen {
            desk.hand.scroll(1_000)
            desk.hand.settle(0.3)
          }
          desk.take(key)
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
      for tool in [HandTool.text, .sign] {
        desk.model.choose(tool)
        desk.model.sheet = nil
        desk.readWords()
        let menu = desk.hand.menu(at: desk.hand.onPage(0, 70, 48))
        #expect(menu?.items.map(\.title).contains("Copy") == true, "\(tool)")
        #expect(desk.model.selectedText == "patient" || desk.model.selectedText == "New")
        desk.model.select(nil)
      }
    }
  }

  @Test("A press beside the paper is a place to stay as well, also while Find still looks")
  func pressBesideThePaper() async throws {
    try await Desk.report(6) { desk in
      let beside = CGPoint(x: 160, y: 500)
      let paper = desk.desk.currentLayout.sheets[0].frame
      #expect(beside.x < PagesSize.usual.strip + paper.minX)
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("part 4")
      #expect(desk.model.find.result == .looking)
      desk.hand.click(beside)
      #expect(desk.hand.wait { desk.model.find.result == .found(current: 1, total: 1) })
      desk.hand.settle(0.5)
      #expect(desk.desk.scrolledTo.y == 0 && desk.model.currentPage == desk.pages[0].id)

      // What was found is where the person is then, and the next word is looked for from there.
      desk.hand.command("f")
      desk.hand.press(.enter)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[3].id)
      desk.hand.command("a")
      desk.hand.type("part 3")
      #expect(desk.hand.wait { desk.model.foundPlaces.first?.page == desk.pages[2].id })
      desk.hand.settle(0.2)
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[2].id)
      desk.hand.click(beside)
      desk.hand.command("f")
      desk.hand.type("part")
      #expect(desk.hand.wait { desk.model.find.result == .found(current: 3, total: 6) })
    }
  }

  @Test("What is blacked out isn't found, and isn't selected either")
  func findingUnderBlack() async throws {
    try await Desk.work(.statement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 72, 290), to: desk.hand.onPage(0, 190, 290))
      #expect(desk.marks().first?.blackout?.text == "4471 0092 8835")
      desk.hand.press(.escape)
      self.find("0092", desk)
      #expect(desk.model.find.result == .nothing && desk.desk.foundAreas.isEmpty)
      // It can be read again as soon as the black has gone.
      desk.model.putBack(try #require(desk.marks().first).id)
      #expect(desk.model.find.result == .found(current: 1, total: 1))
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(desk.model.hasSelectedWords)
      desk.model.select(nil)
      desk.hand.command("z")
      self.find("0092", desk)
      desk.hand.press(.escape)
      desk.hand.settle(0.3)
      #expect(!desk.model.hasSelection)
    }
  }

  @Test("The last word goes on with the keys for the next place, and stands in the field again")
  func lastWordAgain() async throws {
    try await Desk.report(6) { desk in
      #expect(!desk.hand.choose("Find Next"), "nothing was looked for yet")
      self.find("part", desk)
      #expect(desk.model.find.result == .found(current: 1, total: 6))
      desk.hand.press(.escape)
      desk.hand.settle(0.2)
      #expect(!desk.model.find.isOpen && desk.model.selectedText == "Part")
      desk.hand.command("g")
      #expect(desk.hand.wait { desk.model.find.result == .found(current: 2, total: 6) })
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[1].id)
      desk.hand.press(.escape)
      desk.hand.settle(0.2)

      // Opening the field shows the same, and leaves the paper where the person has gone meanwhile.
      desk.hand.click(Desk.small(3))
      desk.hand.wait { !desk.desk.isMoving }
      desk.hand.wheel(6)
      desk.hand.wait { !desk.desk.isMoving }
      let place = desk.desk.scrolledTo
      desk.hand.command("f")
      #expect(desk.hand.wait { !desk.model.foundPlaces.isEmpty })
      desk.hand.settle(0.5)
      #expect(desk.model.find.text == "part" && desk.desk.scrolledTo == place)
      // It is all selected, so that another word takes its place.
      desk.hand.type("Part 2")
      #expect(desk.hand.wait { desk.model.find.result == .found(current: 1, total: 1) })
      #expect(desk.model.find.text == "Part 2")
    }
  }
}
