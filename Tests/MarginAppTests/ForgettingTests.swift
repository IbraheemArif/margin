import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp
@testable import PrivateStore

// Deleting, and being stopped in the middle.

extension WindowTests {
  /// Every file of the store that says something about a person.
  @MainActor
  private func records(_ shelf: Shelf) -> Set<String> {
    let files = FileManager.default
    let folder = shelf.place.folder
    return Set(
      ["records", "aside", "incoming"].flatMap {
        (try? files.contentsOfDirectory(atPath: folder.appending(path: $0).path)) ?? []
      })
  }

  @Test("A document that is open can be forgotten in its window, which is empty afterwards")
  func forgetInWindow() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.statement)
      sitting.hand.settle(1)
      sitting.waitUntilKept()
      let left = self.records(shelf)
      let other = sitting.window()
      other.open(shelf.files.agreement)
      other.model.insert([shelf.files.form], at: 1)
      #expect(other.wait { other.model.packet.pages.count == 4 })
      other.settle(1.2)
      #expect(self.records(shelf).count == left.count + 2)
      sitting.drawBox(on: other)
      #expect(other.choose("Forget This Document…"))
      other.settle(0.4)
      #expect(other.press("Forget"))
      #expect(other.wait { other.controller.model == nil })
      #expect(other.controller.state.shown == nil)
      // Nor does anything that was still on its way bring it back.
      other.settle(1.5)
      #expect(self.records(shelf) == left)
      #expect(sitting.hand.controller.model != nil)
      #expect(sitting.state.recents.map(\.name) == ["Statement"])
    }
  }

  @Test("With a document goes the work that its marks were brought from, and the sheet says so")
  func forgetWhatWasBrought() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "5550104728"),
        to: first.model.packet.pages[0].id)
      let other = first.window()
      other.open(shelf.files.statement)
      other.settle(1)
      #expect(first.quit())
      try Papers.report(4).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.model.heldDetailCount == 1 })
      second.waitUntilKept()
      #expect(second.hand.choose("Forget This Document…"))
      #expect(second.hand.wait { second.model.otherWork == 1 })
      second.hand.settle(0.4)
      #expect(second.hand.press("Forget"))
      #expect(second.hand.wait { second.hand.controller.model == nil })
      #expect(second.hand.wait { second.state.recents.map(\.name) == ["Statement"] })
      #expect(shelf.names("records").count == 1)
    }
  }

  /// Two works on one file, because something was done before *Continue* was pressed.
  @Test("What is forgotten doesn't come back by itself, and work on a copy stays", arguments: [false, true])
  func forgetOneOfSeveral(inSettings: Bool) async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      second.drawBox(300)
      second.waitUntilKept()
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      second.waitUntilKept()
      let document = try #require(second.model.saver.document)
      if inSettings {
        let settings = SettingsWindow(
          engines: second.app.engines, person: second.app.person, windows: second.windows)
        settings.forget(document.description)
      } else {
        #expect(second.finish { try await second.windows.forget(document) } == nil)
      }
      #expect(second.hand.wait { second.hand.controller.model == nil })
      #expect(second.hand.wait { second.state.recents.map(\.name) == ["Rental agreement"] })
      second.hand.open(copy)
      #expect(second.hand.boxes().isEmpty)
      #expect(second.model.question?.works.count == 1, "only the one on the other file is left")
    }
  }

  /// The sheet is open when earlier work comes back, and asks about what isn't there any more.
  @Test("A sheet that asks about forgetting isn't left open over other work")
  func forgetSheetOutlivesItsWork() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      second.hand.settle(1.2)
      second.model.askToForget()
      #expect(second.model.sheet == .forget)
      keys.agree()
      second.keeper.openStore(.explain)
      #expect(second.hand.wait { second.hand.boxes() == [box] })
      #expect(second.model.sheet == nil)
    }
  }

  @Test("While it is asked whose work it is, there is nothing to forget")
  func forgetWhileAsked() async throws {
    try await Shelf.work { shelf in
      let copy = try shelf.copy(shelf.files.agreement, to: "Copy.pdf")
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      second.hand.open(copy)
      let item = try #require(
        second.hand.menuItems.first { $0.title == "Forget This Document…" })
      #expect(!second.hand.isEnabled(item))
      // Forgotten in the settings, it can't be carried on with.
      let document = try #require(try second.documents.first)
      Task { try await second.windows.forget(document.id) }
      #expect(second.hand.wait { second.model.question == nil })
      #expect(try second.documents.isEmpty)
    }
  }

  @Test("Forgetting everything says what it closes, and leaves nothing")
  func forgetEverything() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.app.person.set([.name: "Nora Ellis"])
      sitting.app.person.add(Writing.signature.strokes)
      sitting.hand.open(shelf.files.agreement)
      sitting.model.insert([shelf.files.form], at: 1)
      sitting.hand.settle(1.5)
      let other = sitting.window()
      other.open(shelf.files.statement)
      other.settle(1.2)
      other.close()
      let settings = SettingsWindow(
        engines: sitting.app.engines, person: sitting.app.person, windows: sitting.windows)
      _ = settings.make()
      Task { await settings.update() }
      #expect(sitting.hand.wait { settings.state.documents.count == 2 })
      #expect(settings.state.documents.filter(\.isOpen).map(\.name) == ["Rental agreement"])
      #expect(
        Words.current.settings.everythingStays(1).contains("The document that is open is closed."))

      // If it can't be done, nothing is closed and it says so.
      shelf.writes.fail(with: .readOnly)
      settings.forget(nil)
      #expect(sitting.hand.wait { settings.state.notice != nil })
      #expect(settings.state.notice?.message.title == "It couldn’t be forgotten. Nothing was deleted.")
      #expect(sitting.hand.controller.model != nil && !sitting.app.person.details.isEmpty)
      shelf.writes.fail(with: nil)

      sitting.drawBox()
      settings.forget(nil)
      #expect(sitting.hand.wait { settings.state.documents.isEmpty })
      #expect(sitting.hand.controller.model == nil && settings.state.notice == nil)
      #expect(sitting.app.person.details.isEmpty && sitting.app.person.signatures.isEmpty)
      #expect(sitting.hand.wait { sitting.state.recents.isEmpty })
      sitting.hand.settle(1.5)
      #expect(self.records(shelf).isEmpty)
      #expect(sitting.quit())
      let second = shelf.sit()
      #expect(second.state.recents.isEmpty && second.app.person.details.isEmpty)
      #expect(second.state.shown == nil)
    }
  }

  @Test("Everything can be forgotten too while its key is gone")
  func forgetWithoutKey() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      shelf.place.keys = KeyInMemory()
      let second = shelf.sit()
      #expect(!second.keeper.lasts && !self.records(shelf).isEmpty)
      var isDone = false
      Task {
        try await second.windows.forgetEverything()
        isDone = true
      }
      #expect(second.hand.wait { isDone })
      #expect(self.records(shelf).isEmpty && second.keeper.lasts)
    }
  }

  @Test(
    "Everything can be forgotten too while the Keychain refuses its key, or after going back to an older app",
    arguments: [false, true])
  func forgetWithoutOpening(isNewer: Bool) async throws {
    try await Shelf.work { shelf in
      if isNewer { shelf.place.options.format = Format(current: 2, upgrades: [:]) }
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      if isNewer { shelf.place.options.format = .released } else { shelf.place.keys = keys }
      let second = shelf.sit()
      #expect(!second.keeper.lasts && !self.records(shelf).isEmpty)
      let asked = keys.asked
      let settings = SettingsWindow(
        engines: second.app.engines, person: second.app.person, windows: second.windows)
      settings.forget(nil)
      #expect(second.hand.wait { second.keeper.lasts })
      #expect(self.records(shelf).isEmpty && settings.state.notice == nil && second.said.isEmpty)
      #expect(keys.asked == asked, "macOS would put the same question on the screen again")
      // And it goes on from there.
      keys.agree()
      second.hand.open(shelf.files.agreement)
      let box = second.drawBox()
      #expect(second.waitUntilKept() && second.bar == "Saved")
      #expect(second.quit())
      let isKept = try shelf.isKept(box)
      #expect(isKept)
    }
  }

  /// Its key can't be deleted, and everything else was.
  @Test("What was begun and not finished is said, and nothing of it is shown any more")
  func partlyForgotten() async throws {
    try await Shelf.work { shelf in
      let keys = LateKeys(shelf.place.keys, holdsOn: true)
      keys.agree()
      let real = shelf.place.keys
      shelf.place.keys = keys
      let sitting = shelf.sit()
      sitting.app.person.set([.name: "Nora Ellis"])
      sitting.hand.open(shelf.files.agreement)
      sitting.drawBox()
      sitting.waitUntilKept()
      let settings = SettingsWindow(
        engines: sitting.app.engines, person: sitting.app.person, windows: sitting.windows)
      _ = sitting.finish { await settings.update() }
      #expect(settings.state.documents.count == 1)
      settings.forget(nil)
      #expect(sitting.hand.wait { settings.state.notice != nil })
      let said = try #require(settings.state.notice?.message)
      #expect(said.title == "Not everything could be deleted." && said.action == "Try again")
      #expect(said.detail?.contains("The rest goes when the app is next opened.") == true)
      #expect(self.records(shelf).isEmpty && settings.state.documents.isEmpty)
      #expect(sitting.hand.controller.model == nil && sitting.state.recents.isEmpty)
      #expect(sitting.app.person.details.isEmpty)
      #expect(sitting.quit())
      #expect(try real.load() != nil)
      shelf.place.keys = real
      let second = shelf.sit()
      #expect(second.keeper.lasts && second.said.isEmpty)
      #expect(try real.load() == nil)
    }
  }

  @Test("What was set aside is listed in the settings, and can be deleted by itself")
  func setAsideInTheSettings() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      shelf.place.keys = KeyInMemory()
      let second = shelf.sit()
      let settings = SettingsWindow(
        engines: second.app.engines, person: second.app.person, windows: second.windows)
      Asking.answer = { _ in true }
      defer { Asking.answer = nil }
      #expect(second.hand.press("Put it aside…"))
      #expect(second.hand.wait { second.keeper.lasts })
      second.hand.open(shelf.files.statement)
      let box = second.drawBox()
      second.waitUntilKept()
      _ = second.finish { await settings.update() }
      #expect(settings.state.hasSetAside && settings.state.documents.map(\.name) == ["Statement"])
      #expect(!shelf.names("aside").isEmpty)
      settings.forgetSetAside()
      #expect(second.hand.wait { !settings.state.hasSetAside })
      #expect(shelf.names("aside").isEmpty && settings.state.notice == nil)
      #expect(second.hand.boxes() == [box] && settings.state.documents.count == 1)
      #expect(second.quit())
      let isKept = try shelf.isKept(box)
      #expect(isKept)
    }
  }

  @Test("A copy that was handed to Mail goes at once with its document, also after its window was closed")
  func handedOverAndForgotten() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let packet = Packet(try SourceFile(opening: shelf.files.form))
      let copy = try CheckedCopy.make(of: packet.pages, hidden: .now(in: packet))
      @MainActor func handOver(_ file: URL) throws -> (hand: Hand, copy: URL, document: DocumentID) {
        let hand = sitting.window()
        hand.open(file)
        sitting.drawBox(on: hand)
        #expect(hand.wait { hand.model.saver.standing == .kept })
        let place = try hand.model.outbox.file(for: copy, named: copy.hidden.name("Copy"))
        hand.model.outbox.delete(place, after: Outbox.patience)
        return (hand, place, try #require(hand.model.saver.document))
      }
      @MainActor func isThere(_ file: URL) -> Bool { FileManager.default.fileExists(atPath: file.path) }
      let open = try handOver(shelf.files.agreement)
      let closed = try handOver(shelf.files.statement)
      let last = try handOver(shelf.files.form)
      for hand in [closed.hand, last.hand] {
        hand.window.performClose(nil)
        hand.settle(0.5)
      }
      #expect([open.copy, closed.copy, last.copy].allSatisfy(isThere), "whoever took them may still be reading")
      #expect(sitting.finish { try await sitting.windows.forget(open.document) } == nil)
      #expect(!isThere(open.copy) && isThere(closed.copy))
      #expect(sitting.finish { try await sitting.windows.forget(closed.document) } == nil)
      #expect(!isThere(closed.copy) && isThere(last.copy))
      #expect(sitting.finish { try await sitting.windows.forgetEverything() } == nil)
      #expect(!isThere(last.copy))
    }
  }

  @Test("Nothing that can be read from outside says anything about the work")
  func nothingPrivateOutside() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.app.person.set([.name: "Nora Ellis"])
      sitting.hand.open(shelf.files.agreement)
      sitting.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "Passport 5550104728"),
        to: sitting.model.packet.pages[0].id)
      sitting.waitUntilKept()
      #expect(sitting.hand.window.isRestorable == false)
      #expect(sitting.hand.window.representedURL == nil)
      let files = FileManager.default.enumerator(at: shelf.place.folder, includingPropertiesForKeys: nil)
      var count = 0
      for case let file as URL in files ?? .init() {
        let said = Data(file.lastPathComponent.utf8) + ((try? Data(contentsOf: file)) ?? Data())
        for secret in ["Rental", "agreement", "Nora", "5550104728", "Passport"] {
          #expect(said.range(of: Data(secret.utf8)) == nil)
        }
        count += 1
      }
      #expect(count > 5)
    }
  }

  // MARK: Killed

  @Test("What the bar said was kept is there after the app was killed")
  func killed() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let key = "only for this test"
    let place = StorePlace(in: files.folder, key: key)
    var last = 0
    for round in 0..<4 {
      let process = Process()
      let output = Pipe()
      process.executableURL = Bundle(for: Shelf.self).bundleURL.deletingLastPathComponent()
        .appending(path: "desk-check")
      process.arguments = ["keep", files.folder.path, key, files.agreement.path]
      process.standardOutput = output
      try process.run()
      let end = process.processIdentifier
      let patience = Task.detached {
        try await Task.sleep(for: .seconds(40))
        kill(end, SIGKILL)
      }
      var promised = 0
      var isDoomed = false
      for try await line in output.fileHandleForReading.bytes.lines {
        promised = Int(line) ?? promised
        guard promised > last, !isDoomed else { continue }
        isDoomed = true
        // In the middle of whatever it does by then.
        Task.detached {
          try await Task.sleep(for: .milliseconds(130 + round * 290))
          kill(end, SIGKILL)
        }
      }
      patience.cancel()
      #expect(promised > last, "it was stopped before it had done anything")

      try await Desk.onRunLoop {
        let sitting = Sitting(at: place)
        defer { sitting.quit() }
        #expect(sitting.hand.open(files.agreement))
        #expect(sitting.model.question == nil && sitting.state.shown == nil)
        last = sitting.hand.boxes().count
        #expect(last >= promised, "round \(round)")
      }
    }
  }
}

extension WindowTests {
  @Test(
    "A copy that is still being written when its document is forgotten is waited for, and somebody hears if it fails",
    arguments: [false, true], [false, true])
  func forgottenWhileWriting(isEverything: Bool, fails: Bool) async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(shelf.files.agreement)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      let model = hand.model
      let document = try #require(model.saver.document)
      hand.command("s")
      #expect(hand.wait(20) { model.copyToSend != nil })
      let stick = shelf.files.folder.appending(path: "Stick")
      try FileManager.default.createDirectory(at: stick, withIntermediateDirectories: true)
      let place = stick.appending(path: "Slow.pdf")
      let gate = DispatchSemaphore(value: 0)
      model.waitForDisk = { gate.wait() }
      model.save(to: place)
      hand.settle(0.3)
      let problem = sitting.finish {
        if isEverything { try await windows.forgetEverything() } else { try await windows.forget(document) }
      }
      #expect(problem == nil && hand.controller.isFree && windows.areWriting)

      var asked: [String] = []
      Asking.answer = {
        asked.append($0.title)
        return false
      }
      defer { Asking.answer = nil }
      @MainActor func quit(within limit: Duration) -> Bool? {
        var answer: Bool?
        Task { answer = await sitting.app.prepareToQuit(within: limit) }
        hand.wait(20) { answer != nil }
        return answer
      }
      #expect(quit(within: .milliseconds(300)) == false)
      #expect(asked == [Words.current.keeping.quitWhileWriting.title])
      if fails { try FileManager.default.removeItem(at: stick) }
      let writers = windows.writers
      gate.signal()
      #expect(hand.wait(20) { !windows.areWriting })
      var areWritten: Bool?
      Task { areWritten = await windows.haveWritten(writers) }
      #expect(hand.wait(20) { areWritten != nil } && areWritten == !fails, "also if it failed before anybody waited")
      #expect(FileManager.default.fileExists(atPath: place.path) != fails)
      hand.settle(0.3)
      let said = hand.controller.state.shown
      #expect(said?.title == (fails ? "“Slow” wasn’t saved." : nil))
      #expect(said?.action == nil && (said?.detail?.isEmpty == false) == fails, "there is nothing to try again")
      #expect(quit(within: .seconds(10)) == true && asked.count == 1)
    }
  }
}
