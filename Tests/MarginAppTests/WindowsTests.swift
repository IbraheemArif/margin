import AppKit
import CryptoKit
import DeskKit
import MarginCore
import MarginUI
import PrivateStore
import Testing

@testable import MarginApp

// Windows as a whole: the sheets over them, which one takes a file, and what is left when one goes.

extension Desk {
  /// Two quick clicks, with as much time between them as a hand needs.
  func doubleClick(_ place: CGPoint, pause: Double = 0.12) {
    for count in 1...2 {
      hand.mouse(.leftMouseDown, place, clicks: count)
      hand.mouse(.leftMouseUp, place, clicks: count)
      hand.settle(pause)
    }
  }
}

extension WindowTests {
  // MARK: Sheets

  @Test("A double click opens something, and its second half doesn't close it again")
  func doubleClicks() async throws {
    try await Desk.work(.agreement) { desk in
      let send = try #require(desk.hand.frame(of: "Send a copy"))
      let frame = desk.hand.window.frame
      desk.doubleClick(CGPoint(x: send.midX, y: send.midY))
      #expect(desk.model.sheet != nil && desk.hand.window.frame == frame)
      // A click beside the last look that is meant as one closes it.
      let beside = CGPoint(x: 300, y: 700)
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(beside)
      #expect(desk.model.sheet == nil)
      // A note in the margin or anything else may open a sheet under the pointer as well.
      desk.hand.click(beside)
      desk.model.askForPage()
      desk.hand.settle(0.1)
      desk.hand.mouse(.leftMouseDown, beside, clicks: 2)
      desk.hand.mouse(.leftMouseUp, beside, clicks: 2)
      desk.hand.settle(0.1)
      #expect(desk.model.sheet == .goToPage)
      desk.hand.press(.escape)

      desk.hand.settle(0.5)
      let draw = try #require(desk.hand.frame(of: "Draw"))
      let middle = CGPoint(x: draw.midX, y: draw.midY)
      desk.hand.click(middle, clicks: 2)
      #expect(desk.model.tool == .draw)
      desk.hand.settle(NSEvent.doubleClickInterval)
      desk.hand.click(middle)
      #expect(desk.model.tool == nil)
    }
  }

  @Test("The second half of a double click does nothing to what lies there by now")
  func secondPress() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let hand = shelf.sit().hand
      // On one of the recent documents, which is open before the hand is done.
      let place = try #require(hand.frame(of: "Rental agreement"))
      // Its left edge, where the paper will be.
      let spot = CGPoint(x: place.minX + 50, y: place.midY)
      hand.click(spot)
      #expect(hand.wait { hand.controller.model != nil })
      hand.settle(0.1)
      hand.mouse(.leftMouseDown, spot, clicks: 2)
      #expect(hand.desk.gesture == nil)
      hand.mouse(.leftMouseUp, spot, clicks: 2)
      // The next press is meant, and so is the second one on the paper itself.
      for clicks in 1...2 {
        hand.mouse(.leftMouseDown, spot, clicks: clicks)
        #expect(hand.desk.gesture != nil)
        hand.mouse(.leftMouseUp, spot, clicks: clicks)
      }
      // The first one may have been on a panel, or on another window.
      hand.settle(NSEvent.doubleClickInterval)
      hand.mouse(.leftMouseDown, spot, clicks: 2, after: 3 * NSEvent.doubleClickInterval)
      #expect(hand.desk.gesture == nil)
      hand.mouse(.leftMouseUp, spot, clicks: 2)
      hand.press(.escape)

      // On a button that opens a sheet over itself, it isn't a second press of that button.
      hand.settle(0.3)
      let send = try #require(hand.frame(of: "Send a copy"))
      let there = CGPoint(x: send.midX, y: send.midY)
      hand.click(there)
      let copy = try #require(hand.model.sending)
      hand.mouse(.leftMouseDown, there, clicks: 2)
      hand.mouse(.leftMouseUp, there, clicks: 2)
      hand.settle(0.02)
      #expect(hand.model.sending == nil || hand.model.sending == copy)
      hand.press(.escape)
    }
  }

  @Test("A name that was written stays on the pad when one clicks beside it, and an empty pad goes")
  func clickBesideThePad() async throws {
    try await Desk.work(.agreement) { desk in
      let beside = CGPoint(x: 100, y: 920)
      @MainActor func open() {
        desk.model.choose(.sign)
        desk.hand.settle(0.3 + NSEvent.doubleClickInterval)
        #expect(desk.model.sheet == .signature(nil))
      }
      open()
      desk.hand.drag(from: CGPoint(x: 600, y: 420), to: CGPoint(x: 800, y: 450))
      desk.hand.click(beside)
      desk.hand.settle(0.2)
      #expect(desk.model.sheet == .signature(nil))
      desk.hand.press(.escape)
      #expect(desk.model.sheet == nil, "there is a way out all the same")
      desk.hand.settle(0.4)
      open()
      desk.hand.press("Clear")
      desk.hand.click(beside)
      desk.hand.settle(0.2)
      #expect(desk.model.sheet == nil)
    }
  }

  @Test("The window can be moved by its bar while a sheet is open, and that doesn't close it")
  func movingUnderASheet() async throws {
    try await Desk.work(.agreement) { desk in
      let frame = try #require(desk.hand.window.contentView?.superview)
      desk.model.askForPage()
      desk.hand.settle(0.5)
      for x in [400.0, 1374] {
        #expect(frame.hitTest(CGPoint(x: x, y: Hand.usualSize.height - 26)) is BarHandle)
      }
      #expect(frame.hitTest(CGPoint(x: 400, y: Hand.usualSize.height - 400)) is OverlayHost<SheetPart>)
    }
  }

  @Test("Closing the window or the app asks first while a name is on the pad that isn't kept yet")
  func leavingThePad() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let app = AppDelegate(engines: .samples())
      let hand = Hand(app.windows)
      defer { hand.close() }
      var asked: [String] = []
      var answer = false
      Asking.answer = { saying in
        asked.append(saying.title)
        return answer
      }
      defer { Asking.answer = nil }
      #expect(hand.open(files.agreement))
      hand.command("3")
      hand.settle(0.5)
      hand.drag(from: CGPoint(x: 600, y: 420), to: CGPoint(x: 800, y: 450))
      hand.settle(0.2)
      hand.window.performClose(nil)
      hand.settle(0.3)
      #expect(asked.count == 1 && app.windows.all.count == 1)
      #expect(hand.model.sheet == .signature(nil))
      var mayQuit: Bool?
      Task { mayQuit = await app.prepareToQuit() }
      #expect(hand.wait { mayQuit != nil })
      #expect(mayQuit == false && asked.count == 2)
      // With an empty pad there is nothing to ask about.
      #expect(hand.press("Clear"))
      hand.settle(0.2)
      hand.window.performClose(nil)
      #expect(hand.wait { app.windows.all.isEmpty } && asked.count == 2)
      answer = true
    }
  }

  // MARK: Which window

  /// Two windows or more of one app, all of them out of sight.
  private func inWindows(
    _ work: @escaping @MainActor (Windows, SampleFiles, _ made: () -> [Hand]) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let engines = Engines.samples()
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      var made: [Hand] = []
      // The app shows windows by itself here, and nobody should see them.
      windows.onMake = { made.append(Hand($0)) }
      defer {
        windows.onMake = nil
        // Each has a moment afterwards. AppKit may stop the run loop after a window has gone, and
        // must not find the one that all tests run on.
        for hand in made { hand.close() }
      }
      try work(windows, files) { made }
    }
  }

  @Test("A file opens in the empty window that is in front")
  func emptyWindowInFront() async throws {
    try await inWindows { windows, files, made in
      _ = (windows.make(), windows.make())
      let (old, new) = (made()[0], made()[1])
      old.window.orderBack(nil)
      #expect(windows.front === new.controller)
      windows.open([files.form])
      #expect(new.wait { new.controller.model != nil })
      #expect(old.controller.isFree && windows.all.count == 2)
      // Where there is only one left, that takes the next one.
      windows.open([files.agreement])
      #expect(old.wait { old.controller.model != nil } && windows.all.count == 2)
    }
  }

  @Test("A window that was made for a file goes if there is nothing to show, and another says why")
  func windowsForNothing() async throws {
    try await inWindows { windows, files, made in
      let first = windows.make()
      let hand = made()[0]
      #expect(hand.open(files.agreement))
      let broken = try ["One.pdf", "Two.pdf"].map {
        try files.add(Data("no".utf8), named: $0)
      }
      windows.open(broken)
      #expect(hand.wait { windows.all.count == 1 && first.state.messages.all.count == 2 })
      // They are opened at the same time, so either can be the first to say so.
      #expect(
        Set(first.state.messages.all.map(\.message.title))
          == Set(["One.pdf", "Two.pdf"].map { "“\($0)” can’t be opened." }))

      let locked = try files.add(Papers.locked(Papers.form(), password: "x"), named: "Locked.pdf")
      windows.open([locked])
      #expect(windows.all.count == 2)
      let asking = try #require(made().last)
      #expect(
        asking.wait {
          asking.controller.state.phase == .locked(locked, isWrong: false, isOpening: false)
        })
      asking.settle(0.5)
      asking.press(.escape)
      #expect(hand.wait { windows.all.count == 1 })
      // The only window there is stays, and says it itself.
      hand.close()
      windows.open([broken[0]])
      let only = try #require(made().last)
      #expect(only.wait { only.controller.state.shown != nil })
      #expect(windows.all.count == 1 && only.controller.isFree)
    }
  }

  @Test("What takes long to open can be left, by button and by Escape, and nothing of it comes later")
  func leavingWhatOpens() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      for isButton in [true, false] {
        let place = StorePlace(in: files.folder, keys: SlowKeys())
        let engines = Engines.standIns(Keeper(at: place.folder, keys: place.keys, options: place.options))
        let windows = Windows(engines: engines, person: Person(engines.keeper))
        var made: [Hand] = []
        windows.onMake = { made.append(Hand($0)) }
        defer { for hand in made { hand.close() } }
        engines.keeper.start()
        _ = windows.make()
        let first = made[0]
        windows.open([files.agreement])
        first.settle(0.6)
        #expect(first.controller.state.phase == .opening("Rental agreement.pdf"))
        if isButton { #expect(first.press("Cancel")) } else { first.press(.escape) }
        #expect(first.controller.isFree && windows.all.count == 1)
        // Another one is opened meanwhile, and a window that is made for a second one goes again.
        windows.open([files.form, files.agreement])
        #expect(windows.all.count == 2)
        let second = made[1]
        second.settle(0.1)
        second.press(.escape)
        #expect(windows.all.count == 1)
        #expect(first.wait { first.controller.model != nil })
        first.settle(0.3)
        #expect(first.model.name == "New patient" && windows.all.count == 1)
        windows.onMake = nil
      }
    }
  }

  /// A Keychain that takes its time, as a disk would that has gone to sleep.
  private struct SlowKeys: KeyKeeper {
    let keys = KeyInMemory()
    var isOnlyMadeByAStore: Bool { true }
    func load() throws -> SymmetricKey? {
      usleep(3_000_000)
      return keys.load()
    }
    func create() throws -> SymmetricKey { keys.create() }
    func delete() throws { keys.delete() }
    func putBack(_ key: SymmetricKey) throws -> Bool { try keys.putBack(key) }
    func exchange(with key: SymmetricKey) throws { keys.exchange(for: key.withUnsafeBytes { Data($0) }) }
  }

  @Test("The icon in the Dock makes a window only if there is none")
  func dockIcon() async throws {
    try await Desk.onRunLoop {
      let app = AppDelegate(engines: .samples())
      // They are kept, as a window's own hand would be.
      var made: [Hand] = []
      app.windows.onMake = { made.append(Hand($0)) }
      let hand = Hand(app.windows)
      // This is what macOS asks while the only window is in the Dock.
      _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
      #expect(app.windows.all.count == 1)
      hand.close()
      _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
      #expect(app.windows.all.count == 1)
      for hand in made { hand.close() }
    }
  }

  @Test("While a panel asks for a file, nothing asks for another")
  func onePanel() async throws {
    try await Desk.work(.agreement) { desk in
      var panels = 0
      desk.hand.controller.onPanel = { _ in panels += 1 }
      desk.hand.command("i", .shift)
      desk.hand.command("i", .shift)
      desk.hand.controller.chooseFile()
      #expect(panels == 1)
      desk.hand.controller.panel = nil
      desk.hand.command("i", .shift)
      #expect(panels == 2)
      // The one for printing is one as well, whichever comes first.
      desk.hand.command("p")
      desk.hand.settle(2)
      #expect(desk.hand.printed.isEmpty && desk.model.sheet == nil)
      desk.hand.controller.panel = nil
      desk.hand.command("p")
      #expect(desk.hand.wait(40) { desk.hand.printed.count == 1 })
      desk.hand.command("p")
      desk.hand.command("i", .shift)
      desk.hand.settle(2)
      #expect(desk.hand.printed.count == 1 && panels == 2)
      desk.hand.controller.printing = nil
      desk.hand.command("p")
      // It is asked for while the copy is still being made.
      desk.hand.controller.chooseFile()
      desk.hand.settle(2)
      #expect(desk.hand.printed.count == 1 && panels == 3)
    }
  }

  // MARK: Quitting

  @Test("Pages that were only moved are work too, also after the document was opened again")
  func movedPagesAreWork() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let app = AppDelegate(engines: .samples())
      var asked: [String] = []
      Asking.answer = {
        asked.append($0.title)
        return false
      }
      defer { Asking.answer = nil }
      for _ in 0..<2 {
        let hand = Hand(app.windows)
        hand.open(files.agreement)
        if hand.model.packet.pages[0].source?.index == 0 {
          hand.model.movePages([hand.model.packet.pages[0].id], to: 2)
        }
        hand.settle(0.2)
        hand.close()
        hand.settle(0.5)
      }
      var isQuitting: Bool?
      Task { isQuitting = await app.prepareToQuit() }
      while isQuitting == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      #expect(isQuitting == false && asked == [Words.current.keeping.quitLoses.title])
    }
  }

  @Test("Escape answers the question before quitting with Go Back, and Return with nothing")
  func keysOfTheAlert() {
    let alert = Asking.alert(Words.current.keeping.quitLoses, Words.current.keeping.quit)
    #expect(alert.buttons.map(\.title) == ["Go back", Words.current.keeping.quit])
    #expect(alert.buttons.map(\.keyEquivalent) == ["\u{1B}", ""])
  }

  // MARK: Settings

  @Test("Closing the settings answers what was asked in them with no")
  func settingsStartClean() async throws {
    try await Desk.onRunLoop {
      NSApplication.shared.setActivationPolicy(.prohibited)
      NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
      let engines = Engines.samples(hasSignature: true)
      let person = Person(engines.keeper)
      let settings = SettingsWindow(
        engines: engines, person: person, windows: Windows(engines: engines, person: person))
      let window = settings.make()
      // Only a window on the screen takes clicks. This one is clear and lies far outside of it.
      window.alphaValue = 0
      window.ignoresMouseEvents = true
      window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
      window.orderBack(nil)
      @MainActor func settle(_ seconds: Double = 0.4) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
      }
      @MainActor func has(_ button: String) -> Bool { Hand.frame(of: button, in: window) != nil }
      settings.state.section = .kept
      Task { await person.load() }
      settle()
      let place = try #require(Hand.frame(of: "Forget everything…", in: window))
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: CGPoint(x: place.midX, y: window.frame.height - place.midY),
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: 1))
        window.sendEvent(event)
      }
      settle()
      #expect(has("Cancel"))
      window.close()
      settle()
      #expect(!has("Cancel") && has("Forget everything…"))
      window.orderBack(nil)
      settings.state.isSigning = true
      settle()
      // A name that isn't kept yet is another matter.
      var answer = false
      Asking.answer = { _ in answer }
      defer { Asking.answer = nil }
      let line = (0...12).map { CGPoint(x: 280 + CGFloat($0) * 15, y: 300) }
      // A window that isn't in front would take the first press for bringing it there.
      let pad = try #require(window.contentView?.superview?.hitTest(line[0]))
      for (index, point) in line.enumerated() {
        let type: NSEvent.EventType =
          index == 0 ? .leftMouseDown : index == 12 ? .leftMouseUp : .leftMouseDragged
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: pad.mouseDown(with: event)
        case .leftMouseUp: pad.mouseUp(with: event)
        default: pad.mouseDragged(with: event)
        }
        settle(0.01)
      }
      settle()
      #expect(settings.state.hasInk)
      window.performClose(nil)
      settle()
      #expect(window.isVisible && settings.state.isSigning)
      answer = true
      window.performClose(nil)
      settle()
      #expect(!window.isVisible && !settings.state.isSigning && !settings.state.hasInk)
    }
  }

  @Test("What was open before lies in the folder as rows, opens with one press, and scrolls if there is much of it")
  func recentRows() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .samples(), size: Measure.smallestWindow)
      defer { hand.close() }
      var opened: [String] = []
      hand.controller.onOpenRecent = { id, _ in opened.append(id) }
      hand.controller.state.recents = (1...10).map {
        RecentDocument(id: "\($0)", name: "Letter \($0)", status: "Opened today", image: nil)
      }
      hand.settle(0.4)
      let first = try #require(hand.frame(of: "Letter 1"))
      let second = try #require(hand.frame(of: "Letter 2"))
      let open = try #require(hand.frame(of: Words.current.empty.open))
      #expect(first.minX > open.maxX && second.minY == first.maxY && first.height >= 44)
      hand.click(CGPoint(x: second.maxX - 20, y: second.midY))
      #expect(hand.wait { opened == ["2"] })
      // The last one is there as well, and comes into view.
      let before = first.minY
      hand.wheel(40, at: CGPoint(x: first.midX, y: first.midY))
      hand.settle(0.5)
      let last = try #require(hand.frame(of: "Letter 10"))
      #expect(last.maxY < Measure.smallestWindow.height - 28 && last.minY > before, "\(last)")
      hand.click(CGPoint(x: last.midX, y: last.midY))
      #expect(hand.wait { opened == ["2", "10"] })
    }
  }
}

extension WindowTests {
  @Test("A file that is open and a new one, opened together, leave no empty window, and nothing is lost that one said")
  func openedTogetherWithAnOpenOne() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(shelf.files.agreement)
      let empty = sitting.window()
      windows.open([shelf.files.folder.appending(path: "Gone.pdf")], in: empty.controller)
      #expect(empty.wait { empty.controller.state.shown?.title == "“Gone.pdf” can’t be opened." })
      windows.open([shelf.files.agreement], in: empty.controller)
      #expect(hand.wait { windows.front === hand.controller && windows.all.count == 2 })
      #expect(empty.controller.isFree && empty.controller.state.shown?.title == "“Gone.pdf” can’t be opened.")

      windows.open([shelf.files.agreement, shelf.files.form])
      #expect(hand.wait { empty.controller.model?.name == "New patient" })
      hand.settle(0.3)
      #expect(windows.all.count == 2 && windows.all.allSatisfy { $0.model != nil })
    }
  }

  @Test("A window that has stayed empty because it was the only one doesn't go later by itself")
  func lastWindowStays() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.window.close()
      hand.settle(0.3)
      windows.open([shelf.files.folder.appending(path: "Gone.pdf")])
      #expect(hand.wait { windows.front?.state.shown != nil })
      let left = try #require(windows.all.first)
      sitting.window().open(shelf.files.agreement)
      // By a link, so that nobody knows before that it is the same file.
      let link = shelf.files.folder.appending(path: "Link.pdf")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: shelf.files.agreement)
      windows.open([link], in: left)
      hand.settle(0.6)
      #expect(windows.all.count == 2 && windows.all.contains { $0 === left } && left.isFree)
    }
  }
}
