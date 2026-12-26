import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  // MARK: Opening

  @Test("A file that is open already comes to the front, also by way of a link")
  func sameFile() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let hand = Hand(windows)
      #expect(hand.open(files.form))
      let link = files.folder.appending(path: "Link.pdf")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: files.form)
      #expect(hand.controller.shows(files.form) && hand.controller.shows(link))
      #expect(!hand.controller.shows(files.agreement))
      // A copy is another file, however alike they are.
      let copy = files.folder.appending(path: "Copy.pdf")
      try FileManager.default.copyItem(at: files.form, to: copy)
      #expect(!hand.controller.shows(copy))
      hand.close()
      #expect(windows.all.isEmpty)
    }
  }

  @Test("A locked PDF asks for its password in the window")
  func locked() async throws {
    try await Desk.work(.nothing) { desk in
      let state = desk.hand.controller.state
      let file = try desk.files.add(
        Papers.locked(Papers.form(), password: "sesame"), named: "Locked.pdf")
      desk.hand.controller.open(file)
      #expect(desk.hand.wait { state.phase == .locked(file, isWrong: false, isOpening: false) })
      desk.hand.settle(0.5)
      desk.hand.type("wrong")
      desk.hand.press(.enter)
      #expect(desk.hand.wait { state.phase == .locked(file, isWrong: true, isOpening: false) })
      desk.hand.settle(0.3)
      desk.hand.type("sesame")
      desk.hand.press(.enter)
      #expect(desk.hand.wait { desk.hand.controller.model != nil })
      #expect(desk.hand.model.packet.pages.count == 1)
    }
  }

  @Test("Something that isn't a PDF or a photo is refused in the window, which stays usable")
  func rubbish() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(Data("Hello".utf8), named: "Letter.pdf")
      let state = desk.hand.controller.state
      desk.hand.controller.open(file)
      #expect(desk.hand.wait { state.shown != nil })
      #expect(state.shown?.title == "“Letter” can’t be opened." && state.phase == .empty)
      #expect(desk.hand.open(desk.files.form))
      #expect(state.shown == nil, "that was about the other file")
    }
  }

  @Test("A photo opens as a page")
  func photo() async throws {
    try await Desk.work(.nothing) { desk in
      let file = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      #expect(desk.hand.open(file))
      #expect(desk.pages.count == 1 && desk.pages[0].picture != nil)
      desk.model.send()
      #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
    }
  }

  // MARK: Keeping

  @Test("Work comes back when the document is opened again, and is gone once it is forgotten")
  func keeping() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let first = Hand(windows)
      first.open(files.agreement)
      let photo = try files.add(try #require(Papers.photo()), named: "Photo.jpg")
      first.model.insert([files.form, photo], at: 3)
      #expect(first.wait { first.model.packet.pages.count == 5 })
      first.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "x"),
        to: first.model.packet.pages[0].id)
      first.model.holdBack([first.model.packet.pages[2].id])
      let work = first.model.packet.savedWork
      first.settle(0.1)
      first.close()
      first.settle(0.5)

      let second = Hand(windows)
      #expect(second.open(files.agreement))
      #expect(second.model.packet.savedWork == work)
      #expect(!second.model.packet.canUndo)
      Task { await windows.recentsAreUpToDate() }
      #expect(second.wait { second.controller.state.recents.count == 1 })
      #expect(second.controller.state.recents.first?.image != nil)

      second.command("z")
      second.model.askToForget()
      second.controller.forget()
      #expect(second.wait { second.controller.model == nil })
      second.settle(1)
      let third = Hand(windows)
      third.open(files.agreement)
      #expect(third.model.packet.heldBack.isEmpty && third.model.packet.pages.count == 3)
      second.close()
      third.close()
    }
  }

  @Test("How a document stands, for the list of recent ones")
  func statuses() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func status(_ glance: WorkGlance?) -> String {
      Recents.status(glance, changedAt: now, now: now)
    }
    var glance = WorkGlance()
    (glance.waiting, glance.heldDetails) = (1, 2)
    #expect(status(glance) == "One thing left, opened today")
    glance.waiting = 0
    #expect(status(glance) == "Two areas blacked out, opened today")
    glance.heldDetails = 0
    #expect(status(glance) == "Opened today" && status(nil) == "Opened today")
    let time = Recents.status(glance, changedAt: now, saysTime: true, now: now)
    #expect(time.hasPrefix("Opened today at ") && time.contains(":"), "two of the same name")
    glance.sentAt = now.addingTimeInterval(-3 * 86_400)
    let weekday = now.addingTimeInterval(-3 * 86_400).formatted(
      .dateTime.weekday(.wide).locale(Locale(identifier: "en_CA")))
    #expect(status(glance) == "Sent on \(weekday)")
  }

  @Test("Undo takes typing back in words, not in letters")
  func pace() {
    var pace = TypingPace()
    let now = Date()
    let first = pace.gesture(from: "", to: "a", now: now)
    #expect(pace.gesture(from: "a", to: "ab", now: now) == first)
    #expect(pace.gesture(from: "ab", to: "ab ", now: now) == first)
    let second = pace.gesture(from: "ab ", to: "ab c", now: now)
    #expect(second != first, "a new word")
    #expect(pace.gesture(from: "ab c", to: "ab ", now: now) != second, "deleting")
    let third = pace.gesture(from: "ab ", to: "ab", now: now)
    #expect(pace.gesture(from: "ab", to: "a", now: now.addingTimeInterval(3)) != third, "a pause")
  }

  @Test("What is written in the settings is offered on the page, and forgotten when asked")
  func settings() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.standIns()
      let person = Person(engines.keeper)
      let windows = Windows(engines: engines, person: person)
      let hand = Hand(windows)
      hand.open(files.form)
      let city = BlankPlace(page: hand.model.packet.pages[0].id, blank: "city")
      let blank = try #require(hand.model.blank(at: city))
      #expect(hand.model.suggestion(for: blank, at: city) == nil)
      person.set([.city: "Port Ellery", .name: ""])
      person.add(Writing.signature.strokes)
      #expect(hand.model.suggestion(for: blank, at: city) == "Port Ellery")
      #expect(person.details == [.city: "Port Ellery"], "what is empty isn't kept")
      hand.settle(1)

      let settings = SettingsWindow(engines: engines, person: person, windows: windows)
      _ = settings.make()
      Task { await settings.update() }
      #expect(hand.wait { settings.state.documents.map(\.name) == ["New patient"] })
      settings.forget(nil)
      #expect(hand.wait { person.details.isEmpty && person.signatures.isEmpty })
      #expect(hand.wait { hand.controller.model == nil }, "its window is empty again")
      hand.settle(1)
      Task { await settings.update() }
      hand.settle(0.2)
      #expect(settings.state.documents.isEmpty)
      hand.close()
    }
  }

  // MARK: The window

  @Test("What lies over the pages takes only the clicks that are for it")
  func clicksThrough() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.settle(0.3)
      let frame = try #require(desk.hand.window.contentView?.superview)
      @MainActor func hits(_ x: CGFloat, _ y: CGFloat) -> NSView? {
        frame.hitTest(CGPoint(x: x, y: Hand.usualSize.height - y))
      }
      let draw = try #require(desk.hand.frame(of: "Draw"))
      #expect(hits(draw.midX, draw.midY) is OverlayHost<ToolbarPart>)
      #expect(hits(1400, draw.midY) is BarHandle, "beside the tools the window can be taken hold of")
      #expect(hits(200, draw.maxY + 25) is BarHandle, "there are no options")
      desk.take("d")
      desk.hand.settle(0.4)
      let thick = try #require(desk.hand.frame(of: "Thick"))
      #expect(hits(thick.midX, thick.midY) is OverlayHost<ToolbarPart>)
      #expect(hits(638, 960) === desk.desk.view, "nothing lies over the foot of the paper")
      #expect(hits(1100, 400) is OverlayHost<MarginPart>)
      #expect(hits(978, 400) === desk.desk.view, "arrows let clicks through to the paper")
      #expect(hits(420, 26) is BarHandle, "between the name and the controls the window can be taken hold of")
      #expect(hits(1374, 26) is OverlayHost<BarPart>)
      #expect(hits(638, desk.hand.underBar + 18) === desk.desk.view, "there is no message")
    }
  }

  @Test("The toolbar works with the pointer")
  func toolbar() async throws {
    try await Desk.work(.agreement) { desk in
      #expect(desk.hand.press("Shapes"))
      #expect(desk.model.tool == .draw && desk.model.litTool == .shapes)
      #expect(desk.hand.press("Circle"))
      #expect(desk.model.options.draw.shape == .circle)
      desk.hand.settle(NSEvent.doubleClickInterval)
      #expect(desk.hand.press("Shapes"))
      #expect(desk.model.tool == nil, "a second press puts it down")
    }
  }

  @Test("Finding goes from one place to the next, and closing leaves nothing behind")
  func finding() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("f")
      desk.hand.settle(0.4)
      desk.hand.type("whitlock")
      #expect(desk.hand.wait { desk.model.foundPlaces.count == 7 })
      #expect(desk.model.find.result == .found(current: 1, total: 7))
      desk.hand.command("g")
      #expect(desk.model.find.result == .found(current: 2, total: 7))
      desk.hand.command("g", .shift)
      desk.hand.command("g", .shift)
      #expect(desk.model.find.result == .found(current: 7, total: 7))
      desk.hand.settle(0.6)
      #expect(desk.model.currentPage == desk.pages[1].id)
      desk.hand.press(.escape)
      #expect(desk.model.foundPlaces.isEmpty && !desk.model.find.isOpen)
    }
  }

  @Test("Everything in the menu bar leads somewhere, and no two items share a key")
  func menus() async throws {
    try await Desk.work(.agreement) { desk in
      let items = desk.hand.menuItems.filter { !$0.isSeparatorItem && $0.submenu == nil }
      #expect(items.count > 50)
      for item in items { #expect(item.action != nil, "\(item.title) does nothing") }
      let keys = items.filter { !$0.keyEquivalent.isEmpty }.map {
        "\($0.keyEquivalentModifierMask.rawValue) \($0.keyEquivalent)"
      }
      #expect(Set(keys).count == keys.count)
      for name in ["Send a Copy…", "Find…", "Zoom In", "Next Page", "Leave Out Page", "Turn Page Right"] {
        let item = try #require(items.first { $0.title == name })
        #expect(desk.hand.isEnabled(item), "\(name) can't be chosen")
      }
      desk.take("d")
      desk.hand.drag(from: desk.hand.onPage(0, 100, 200), to: desk.hand.onPage(0, 260, 220))
      let undo = try #require(items.first { $0.title == "Undo" })
      #expect(desk.hand.isEnabled(undo) && undo.title == "Undo Draw")
      // Under a sheet the document stays as it is.
      desk.model.send()
      #expect(!desk.hand.isEnabled(undo))
      #expect(!items.filter { $0.title == "Turn Page Right" }.contains(where: desk.hand.isEnabled))
    }
  }

  // MARK: VoiceOver

  @Test("Pages, blanks and marks can be found by name, and used")
  func accessibility() async throws {
    try await Desk.work(.form) { desk in
      let pages = desk.desk.accessibility.elements
      #expect(pages.map { $0.accessibilityLabel() } == ["Page 1 of 1"])
      #expect((pages[0].accessibilityValue() as? String)?.contains("Foundry Lane") == true)
      @MainActor func parts() -> [NSAccessibilityElement] {
        (pages[0].accessibilityChildren() ?? []).compactMap { $0 as? NSAccessibilityElement }
      }
      @MainActor func part(_ name: String) throws -> NSAccessibilityElement {
        try #require(parts().first { $0.accessibilityLabel() == name })
      }
      let name = try part("Your name")
      #expect(name.accessibilityRole() == .textField)
      #expect(name.accessibilityHelp() == "Your details have Nora Ellis")
      #expect(desk.hand.window.frame.contains(name.accessibilityFrame()))
      name.setAccessibilityValue("Nora")
      #expect(try part("Your name").accessibilityValue() as? String == "Nora")
      #expect(name.accessibilityPerformPress() && desk.model.activeBlank?.blank == "name")

      let cat = try part("Cat or dog, Cat")
      #expect(cat.accessibilityRole() == .checkBox && cat.accessibilityValue() as? Int == 0)
      #expect(cat.accessibilityPerformPress())
      #expect(try part("Cat or dog, Cat").accessibilityValue() as? Int == 1)

      desk.model.add(.box(CGRect(x: 100, y: 200, width: 80, height: 40)), to: desk.pages[0].id)
      let box = try part("Box")
      let before = desk.marks().last?.frame
      #expect(box.accessibilityPerformPress() && desk.model.selectedMark != nil)
      let right = box.accessibilityCustomActions()?.first { $0.name == "Move right" }
      #expect(right?.handler?() == true)
      #expect(desk.marks().last?.frame == before?.offsetBy(dx: 10, dy: 0))
      #expect(box.accessibilityPerformDelete())
      #expect(!parts().contains { $0.accessibilityLabel() == "Box" })
    }
  }

  @Test("The keyboard alone reaches and signs a line")
  func keyboardSigning() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      desk.hand.press(.tab)
      #expect(desk.model.activeBlank?.blank == "tenant")
      desk.hand.wait { !desk.desk.isMoving }
      #expect(desk.model.currentPage == desk.pages[1].id, "the page went there")
      desk.hand.press(.enter)
      #expect(desk.marks(1).isEmpty, "Return only goes on")
      desk.hand.press(.tab)
      desk.hand.key(" ", code: 49)
      #expect(desk.marks(1).first?.isSignature == true)
    }
  }
}
