import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp
@testable import PrivateStore

// Everything that can go wrong with the store, and that the app stays usable meanwhile.

extension WindowTests {
  // MARK: It doesn't open

  @Test("In the settings it is said once that nothing can be kept, and again the next time they open")
  func storeInTheSettings() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let keys = shelf.place.keys
      shelf.place.keys = KeyInMemory()
      let second = shelf.sit()
      #expect(!second.keeper.lasts)
      let settings = SettingsWindow(
        engines: second.app.engines, person: second.app.person, windows: second.windows)
      let window = settings.make()
      @MainActor func click() {
        // This is what the Mac says when one clicks the window.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        second.hand.settle(0.3)
      }
      click()
      #expect(settings.state.notice?.message.id == Notice.store)
      settings.state.notice = nil
      click()
      #expect(settings.state.notice == nil, "it was read")
      NotificationCenter.default.post(name: NSWindow.willCloseNotification, object: window)
      click()
      #expect(settings.state.notice?.message.id == Notice.store)
      shelf.place.keys = keys
    }
  }

  @Test("If the Keychain says no, work is kept in memory and moves into the store once it opens")
  func keyRefused() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let earlier = first.drawBox()
      first.app.person.set([.name: "Nora Ellis", .phone: "555-0104"])
      #expect(first.quit())

      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      // The empty window says it where the work would be, with nothing over it, and calls nobody new.
      #expect(second.state.messages.shownBesideStore == nil && second.state.messages.store != nil)
      #expect(second.hand.wait { second.hand.frame(of: "Try again") != nil })
      #expect(second.hand.frame(of: Words.current.empty.practice) == nil)
      second.hand.settle(0.4)
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { !second.state.messages.storeIsTried }, "it was tried, and can be again")
      second.hand.press(.escape)
      #expect(second.hand.wait { second.hand.frame(of: "Try again") != nil }, "it is still so")
      second.hand.open(shelf.files.agreement)
      let windows = second.windows
      second.state.messages.say(try #require(second.state.messages.store))
      #expect(second.state.shown?.title == "Your earlier work can’t be opened right now." && !windows.all.isEmpty)
      #expect(second.state.shown?.detail?.hasPrefix("It’s still on this Mac.") == true)
      #expect(second.state.shown?.action == "Try again")
      #expect(second.bar == "Only until you quit")
      #expect(second.hand.boxes().isEmpty)
      second.app.person.set([.city: "Port Ellery"])
      // One that was only looked at, one that was worked on, and one whose window is closed by now.
      let form = second.window()
      form.open(shelf.files.form)
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      form.model.insert([photo], at: 1)
      #expect(form.wait { form.model.packet.pages.count == 2 })
      let statement = second.window()
      statement.open(shelf.files.statement)
      let closed = second.drawBox(on: statement)
      statement.settle(1)
      statement.close()
      // Quitting would lose it, so it asks.
      var asked: [String] = []
      Asking.answer = { saying in
        asked.append(saying.title)
        return false
      }
      #expect(!second.quit() && asked == ["Quit and lose your work?"])

      keys.agree()
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { second.keeper.lasts })
      #expect(second.hand.wait { second.hand.boxes() == [earlier] }, "the earlier work is there")
      #expect(second.waitUntilKept() && second.bar == "Saved")
      #expect(form.model.packet.pages.count == 2)
      #expect(second.hand.wait { second.app.person.details.count == 3 })
      // One of them may still be moving, and quitting waits for it.
      #expect(second.quit() && asked.count == 1)

      let third = shelf.sit()
      #expect(
        third.app.person.details
          == [.name: "Nora Ellis", .phone: "555-0104", .city: "Port Ellery"])
      third.hand.open(shelf.files.statement)
      #expect(third.hand.boxes() == [closed])
      let again = third.window()
      again.open(shelf.files.form)
      #expect(
        again.model.packet.pages.count == 2 && again.model.question == nil,
        "\(again.model.question?.message().title ?? "") \(third.said.map(\.title))")
    }
  }

  @Test("Work that was done before the store opened is kept beside earlier work on the same file")
  func openedLate() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let earlier = first.drawBox()
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      let own = second.drawBox(300)
      keys.agree()
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { second.model.question != nil })
      #expect(second.model.question?.message().title == "You worked on this PDF today.")
      #expect(second.hand.boxes() == [own] && second.waitUntilKept())
      #expect(second.hand.press("Continue"))
      #expect(second.hand.wait { second.hand.boxes() == [earlier] })
      let both = try second.documents
      #expect(both.count == 2)
    }
  }

  /// The work of a closed window goes into the store first, and that takes a moment. Meanwhile the one that is open saves
  /// by itself.
  @Test("Work that saves itself just when the store opens is there once")
  func savedWhileItOpens() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let earlier = first.drawBox()
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      let closed = second.window()
      closed.open(shelf.files.statement)
      second.drawBox(on: closed)
      closed.settle(1)
      closed.close()
      second.hand.open(shelf.files.agreement)
      second.hand.settle(1)
      keys.agree()
      shelf.writes.slowDown(by: 250_000)
      second.keeper.openStore(.explain)
      let own = second.drawBox(300)
      #expect(second.hand.wait { second.model.question != nil })
      shelf.writes.slowDown(by: 0)
      #expect(second.waitUntilKept() && second.bar == "Saved")
      #expect(second.hand.boxes() == [own])
      let names = try second.documents.map(\.name).sorted()
      #expect(names == ["Rental agreement.pdf", "Rental agreement.pdf", "Statement.pdf"])
      #expect(second.quit())
      #expect(try shelf.inStore { try await $0.documents().count } == 3, "nor does quitting add another one")
      #expect(try shelf.isKept(own))
      #expect(try shelf.isKept(earlier))
    }
  }

  enum EarlierWork: CaseIterable, Sendable { case damaged, openInAnotherCopy }

  /// The document was opened while the store was closed. Then the store opens, and the earlier work on it can't be shown.
  @Test("What is only in memory is never called saved", arguments: EarlierWork.allCases)
  func memoryCalledKept(_ earlier: EarlierWork) async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let first = shelf.sit()
      first.hand.open(file)
      first.drawBox()
      first.waitUntilKept()
      let document = try #require(first.model.saver.document)
      #expect(first.quit())
      var other: DocumentWork<WorkState>?
      switch earlier {
      case .damaged:
        let record = shelf.place.folder.appending(path: "records/\(document.description)")
        var bytes = try Data(contentsOf: record)
        bytes[bytes.count - 40] ^= 1
        try bytes.write(to: record)
      case .openInAnotherCopy:
        other = try shelf.inStore {
          try await $0.resume(
            document, in: try OpenedFile(url: file, contents: Data(contentsOf: file)), as: WorkState.self)
        }
      }

      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(file)
      second.hand.settle(1)
      #expect(second.bar == "Only until you quit")
      keys.agree()
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { second.keeper.lasts && second.model.message != nil })
      let own = second.drawBox(300)
      #expect(second.waitUntilKept() && second.bar == "Saved")
      #expect(second.quit(), "without a question")
      if other != nil { try shelf.inStore { _ in try await other?.close() } }
      #expect(try shelf.isKept(own))
    }
  }

  enum ClosedWork: CaseIterable, Sendable {
    /// With an added photo. The disk has room again before the app quits.
    case withPhoto
    /// Without one. The disk is still full when the app quits.
    case quitWhileFull
  }

  /// The store opens just when the disk is full.
  @Test(
    "Work of a closed window is tried again until it is kept, and quitting asks before that",
    arguments: ClosedWork.allCases)
  func closedWindowAndFullDisk(_ kind: ClosedWork) async throws {
    try await Shelf.work { shelf in
      // The store has something in it, or it wouldn't need its key to open.
      let zero = shelf.sit()
      zero.hand.open(shelf.files.statement)
      zero.drawBox()
      #expect(zero.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys

      let sitting = shelf.sit()
      #expect(!sitting.keeper.lasts)
      let hand = sitting.window()
      hand.open(shelf.files.agreement)
      let box = sitting.drawBox(on: hand)
      let form = sitting.window()
      form.open(shelf.files.form)
      let other = sitting.drawBox(on: form)
      form.settle(1)
      form.close()
      if kind == .withPhoto {
        let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
        hand.model.insert([photo], at: 3)
        #expect(hand.wait { hand.model.packet.pages.count == 4 })
      }
      hand.settle(1.5)
      hand.close()
      shelf.writes.fail(with: .diskFull)
      keys.agree()
      #expect(sitting.hand.press("Try again"))
      #expect(sitting.hand.wait { sitting.keeper.lasts && !sitting.said.isEmpty })
      #expect(sitting.said.map(\.title) == ["Your last changes aren’t saved yet."])
      var asked: [String] = []
      Asking.answer = { saying in
        asked.append(saying.title)
        return kind == .quitWhileFull
      }
      #expect(sitting.quit() == (kind == .quitWhileFull))
      #expect(asked == ["Quit without your last changes?"])
      shelf.writes.fail(with: nil)
      guard kind == .withPhoto else { return #expect(try !shelf.isKept(box), "as was agreed") }
      #expect(sitting.hand.wait(25) { sitting.said.isEmpty }, "by itself, and then it isn't said any more")
      #expect(sitting.quit() && asked.count == 1)
      #expect(try shelf.isKept(box))
      #expect(try shelf.isKept(other))
      let later = shelf.sit()
      later.hand.open(shelf.files.agreement)
      #expect(later.hand.boxes() == [box] && later.model.packet.pages.count == 4)
    }
  }

  /// While the work of one window moves into the store, another window is closed.
  @Test("A window that is closed while the store opens loses nothing", arguments: [0.0, 0.03])
  func closedWhileTheStoreOpens(_ pause: Double) async throws {
    try await Shelf.work { shelf in
      let zero = shelf.sit()
      zero.hand.open(shelf.files.agreement)
      zero.drawBox()
      #expect(zero.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      let other = sitting.window()
      other.open(shelf.files.form)
      let box = sitting.drawBox(on: other)
      other.settle(1.5)
      keys.agree()
      sitting.keeper.openStore(.explain)
      #expect(sitting.hand.wait { sitting.keeper.lasts })
      if pause > 0 { other.settle(pause) }
      other.window.performClose(nil)
      #expect(sitting.hand.wait { !other.window.isVisible })
      #expect(sitting.quit())
      let isKept = try shelf.isKept(box)
      #expect(isKept)
    }
  }

  /// The first time the app is used, on a Mac whose Keychain is locked.
  @Test("A Keychain that said no is asked again only when someone presses the button")
  func keychainThatRefuses() async throws {
    try await Shelf.work { shelf in
      let keys = LateKeys(KeyInMemory())
      shelf.place.keys = keys
      let sitting = shelf.sit()
      #expect(sitting.keeper.lasts, "an empty store opens without its key")
      sitting.hand.open(shelf.files.agreement)
      sitting.hand.settle(1.5)
      #expect(sitting.said.isEmpty && sitting.bar.isEmpty, "nothing was done that could be lost")
      sitting.drawBox()
      sitting.app.person.set([.name: "Nora Ellis"])
      sitting.hand.settle(5)
      #expect(keys.asked == 1 && sitting.bar == "Not saved")
      let said = try #require(sitting.model.message)
      #expect(said.title == "Your last changes aren’t saved yet." && said.action == "Try again")
      #expect(said.detail == "This Mac’s Keychain didn’t hand over its key.")

      // Once more, and it is said once more.
      #expect(sitting.hand.press("Try again"))
      #expect(sitting.hand.wait { sitting.model.message != nil })
      #expect((2...3).contains(keys.asked), "\(keys.asked)")
      keys.agree()
      // Two presses soon after each other would be a double click.
      sitting.hand.settle(NSEvent.doubleClickInterval)
      #expect(sitting.hand.press("Try again"))
      #expect(sitting.waitUntilKept() && sitting.bar == "Saved")
      #expect(sitting.hand.wait { sitting.said.isEmpty })
      #expect(sitting.quit())
      let later = shelf.sit()
      #expect(later.app.person.details == [.name: "Nora Ellis"] && later.state.recents.count == 1)
    }
  }

  /// Other software, or a Keychain that was put back, leaves another key under the same name. The app still has its own.
  @Test("While another key is in the place of its own, nothing is called kept, and it can be put back")
  func keyExchanged() async throws {
    try await Shelf.work { shelf in
      let keys = KeyInMemory()
      shelf.place.keys = keys
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      let first = sitting.drawBox()
      #expect(sitting.waitUntilKept())
      keys.exchange(for: Data(repeating: 9, count: 32))
      let second = sitting.drawBox(300)
      sitting.app.person.set([.name: "Nora Ellis"])
      #expect(sitting.hand.wait { sitting.bar == "Not saved" && sitting.model.message != nil })
      let said = try #require(sitting.model.message)
      #expect(said.title == "Your last changes aren’t saved yet." && said.action == "Put the key back")
      #expect(said.detail?.contains("deletes the other") == true)
      var asked: [Words.Saying] = []
      Asking.answer = { saying in
        asked.append(saying)
        return false
      }
      #expect(!sitting.quit() && asked.map(\.title) == ["Quit without your last changes?"])
      #expect(asked.first?.detail?.contains("Start again") == false, "there is no such button")

      #expect(sitting.hand.press("Put the key back"))
      #expect(sitting.waitUntilKept() && sitting.bar == "Saved")
      #expect(sitting.hand.wait { sitting.said.isEmpty })
      #expect(sitting.quit() && asked.count == 1)
      let later = shelf.sit()
      #expect(later.keeper.lasts && later.app.person.details == [.name: "Nora Ellis"])
      later.hand.open(shelf.files.agreement)
      #expect(later.hand.boxes() == [first, second])
    }
  }

  // MARK: Something in it is older

  /// Somebody put back the record of a document from before something was blacked out, and deleted the list, which is the
  /// only thing that shows it.
  @Test("Work that may be older than the last says so when it is opened, until something is changed in it")
  func mayBeOlder() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      first.waitUntilKept()
      let document = try #require(first.model.saver.document)
      let record = shelf.place.folder.appending(path: "records/\(document.description)")
      let old = try Data(contentsOf: record)
      first.model.add(
        .blackout(CGRect(x: 60, y: 100, width: 90, height: 20), text: "5550104728"),
        to: first.model.packet.pages[0].id)
      #expect(first.quit())
      try old.write(to: record)
      try FileManager.default.removeItem(at: shelf.place.folder.appending(path: "index"))

      let second = shelf.sit()
      #expect(second.hand.wait { second.state.shown != nil })
      #expect(second.state.shown?.title == "Some of your saved work may be older than you left it.")
      #expect(second.state.shown?.detail?.contains("Work you forgot may be back") == true)
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.boxes() == [box])
      let said = try #require(second.model.message)
      #expect(said.title == "This may be an older state of your work.")
      #expect(said.detail?.contains("what should be black") == true)
      second.drawBox(300)
      #expect(second.waitUntilKept() && second.quit())
      let third = shelf.sit()
      third.hand.open(shelf.files.agreement)
      #expect(third.said.isEmpty && third.hand.boxes().count == 2)
    }
  }

  /// The same while the document is open. Its window has the last state.
  @Test("What a window shows is kept again when its record was exchanged for an older one")
  func exchangedWhileOpen() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      let first = sitting.drawBox()
      sitting.waitUntilKept()
      let document = try #require(sitting.model.saver.document)
      let record = shelf.place.folder.appending(path: "records/\(document.description)")
      let old = try Data(contentsOf: record)
      let second = sitting.drawBox(300)
      sitting.hand.settle(0.1)
      #expect(sitting.waitUntilKept())
      try old.write(to: record)
      try FileManager.default.removeItem(at: shelf.place.folder.appending(path: "index"))
      // Anything that looks at the store notices it.
      _ = try sitting.documents
      #expect(sitting.hand.wait { shelf.names("aside").count == 1 && shelf.names("records").count == 1 })
      #expect(sitting.waitUntilKept() && sitting.quit())
      let later = shelf.sit()
      later.hand.open(shelf.files.agreement)
      #expect(later.hand.boxes() == [first, second] && later.model.message == nil)
    }
  }

  @Test("Without its key the old work is left alone until someone agrees to start again")
  func keyMissing() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let records = shelf.place.folder.appending(path: "records")
      let before = try FileManager.default.contentsOfDirectory(atPath: records.path).sorted()
      shelf.place.keys = KeyInMemory()

      let second = shelf.sit()
      let message = try #require(second.state.shown)
      #expect(message.action == "Put it aside…" && message.detail?.contains("Its key is gone") == true)
      second.hand.open(shelf.files.agreement)
      let own = second.drawBox(300)
      second.hand.settle(1)
      #expect(second.bar == "Only until you quit" && second.hand.boxes() == [own])
      #expect(
        try FileManager.default.contentsOfDirectory(atPath: records.path).sorted() == before)

      // Nothing brings it back, so it is asked, and somebody can think better of it.
      var asked: [Words.Saying] = []
      var agrees = false
      Asking.answer = { saying in
        asked.append(saying)
        return agrees
      }
      defer { Asking.answer = nil }
      #expect(second.hand.press("Put it aside…"))
      #expect(asked.last?.detail?.contains("can’t be opened here any more") == true)
      second.hand.settle(0.6)
      #expect(!second.keeper.lasts && second.state.shown?.action == "Put it aside…")
      agrees = true
      #expect(second.hand.press("Put it aside…"))
      #expect(second.hand.wait { second.keeper.lasts } && second.waitUntilKept())
      #expect(try second.documents.count == 1)
      let aside = shelf.place.folder.appending(path: "aside")
      #expect(try FileManager.default.contentsOfDirectory(atPath: aside.path).count >= before.count)
      #expect(second.quit())
      let third = shelf.sit()
      third.hand.open(shelf.files.agreement)
      #expect(third.hand.boxes() == [own])
    }
  }

  @Test("A store that a newer version made is left alone")
  func newerStore() async throws {
    try await Shelf.work { shelf in
      shelf.place.options.format = Format(current: 2, upgrades: [:])
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      let index = shelf.place.folder.appending(path: "index")
      let before = try Data(contentsOf: index)
      shelf.place.options.format = .released
      let second = shelf.sit()
      #expect(second.state.shown?.detail?.contains("newer version") == true)
      #expect(second.state.shown?.action == nil)
      second.hand.open(shelf.files.agreement)
      second.drawBox()
      second.hand.settle(1)
      #expect(second.bar == "Only until you quit")
      #expect(try Data(contentsOf: index) == before)
    }
  }

  // MARK: It is open, and something in it is wrong

  @Test("Work that a newer version saved is refused and left alone")
  func newerState() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      #expect(first.quit())
      // The same document, with a state from the future.
      struct Newer: Codable, Sendable {
        var version = 2
        var somethingElse = "that this one doesn’t know"
      }
      let file = shelf.files.agreement
      try shelf.inStore { store in
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        // This version can't write it over its own, so that goes first.
        for document in try await store.documents() { try await store.forget(document.id) }
        let work = try await store.begin(opened, as: Newer.self)
        work.update(Newer())
        try await work.close()
      }

      let second = shelf.sit()
      #expect(second.state.recents.map(\.name) == ["Rental agreement"], "it is still there")
      second.hand.open(file)
      #expect(second.model.message?.title == "Your earlier work on this PDF can’t be shown.")
      #expect(second.model.message?.detail?.contains("newer version") == true)
      #expect(second.hand.boxes().isEmpty && second.bar.isEmpty)
      second.drawBox()
      #expect(second.waitUntilKept(), "what is done now is kept apart")
      #expect(try second.documents.count == 2)
      #expect(second.quit())
      let left = try shelf.inStore { store -> Newer? in
        for document in try await store.documents() {
          if let state = try? await store.glance(at: document.id, as: Newer.self) { return state }
        }
        return nil
      }
      #expect(left?.somethingElse == Newer().somethingElse, "and that is as it was")
    }
  }

  @Test("Damaged work is said, and the PDF opens without it")
  func damaged() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      let other = first.window()
      other.open(shelf.files.statement)
      let box = first.drawBox(on: other)
      other.settle(1)
      first.waitUntilKept()
      let document = try #require(first.model.saver.document)
      #expect(first.quit())
      let record = shelf.place.folder.appending(path: "records/\(document.description)")
      var bytes = try Data(contentsOf: record)
      bytes[bytes.count - 40] ^= 1
      try bytes.write(to: record)

      let second = shelf.sit()
      #expect(second.hand.wait { second.state.shown != nil })
      let message = try #require(second.state.shown)
      #expect(message.title == "Some of your saved work can’t be opened any more.")
      #expect(message.detail?.contains("set aside, not deleted") == true)
      #expect(second.hand.wait { second.state.recents.map(\.name) == ["Statement"] })
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.boxes().isEmpty)
      let third = second.window()
      third.open(shelf.files.statement)
      #expect(third.boxes() == [box], "the others are as they were")
    }
  }

  // MARK: It can't be written to

  @Test(
    "While nothing can be saved, the bar says so, it is tried again, and quitting asks",
    arguments: [StoreProblem.diskFull, .readOnly, .diskFailed(5)])
  func cannotSave(_ problem: StoreProblem) async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.hand.settle(1)
      #expect(sitting.waitUntilKept())
      shelf.writes.fail(with: problem)
      let box = sitting.drawBox()
      #expect(sitting.hand.wait { sitting.bar == "Not saved" })
      #expect(sitting.model.message?.title == "Your last changes aren’t saved yet.")
      #expect(sitting.model.message?.detail?.hasPrefix(Notice.reason(for: problem)) == true)
      // Everything goes on, and nothing more is said about it.
      sitting.model.messages.endShown(nil)
      let second = sitting.drawBox(300)
      sitting.hand.settle(1.5)
      #expect(sitting.model.message == nil && sitting.bar == "Not saved")

      var asked: [String] = []
      Asking.answer = { saying in
        asked.append(saying.title)
        return false
      }
      #expect(!sitting.quit() && asked == ["Quit without your last changes?"])
      sitting.hand.window.performClose(nil)
      #expect(sitting.hand.wait { asked.count == 2 })
      #expect(asked.last == "Close it without your last changes?")
      #expect(sitting.hand.window.isVisible && sitting.hand.boxes() == [box, second])

      shelf.writes.fail(with: nil)
      #expect(sitting.waitUntilKept(25), "by itself")
      #expect(sitting.quit() && asked.count == 2)
      let later = shelf.sit()
      later.hand.open(shelf.files.agreement)
      #expect(later.hand.boxes() == [box, second])
    }
  }

  /// Nothing was done, so nothing is lost.
  @Test("On a full disk a PDF can be read, closed and opened again without a word")
  func readOnAFullDisk() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let box = first.drawBox()
      #expect(first.quit())
      let second = shelf.sit()
      shelf.writes.fail(with: .diskFull)
      for file in [shelf.files.agreement, shelf.files.statement] {
        for _ in 0..<2 {
          let hand = second.window()
          hand.open(file)
          #expect(hand.boxes() == (file == shelf.files.agreement ? [box] : []))
          hand.settle(1.5)
          hand.window.performClose(nil)
          #expect(!hand.window.isVisible, "there is nothing to wait for")
        }
      }
      #expect(second.said.isEmpty && second.quit())
    }
  }

  @Test("Closing a document that another copy of the app forgot says so, and doesn't blame the disk")
  func forgottenElsewhere() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.drawBox()
      sitting.waitUntilKept()
      try shelf.inStore { try await $0.forgetEverything() }
      let box = sitting.drawBox(300)
      #expect(sitting.hand.wait { sitting.bar == "Not saved" })
      #expect(sitting.model.message?.title == "This document was forgotten.")
      var asked: [Words.Saying] = []
      Asking.answer = { saying in
        asked.append(saying)
        return false
      }
      sitting.hand.window.performClose(nil)
      #expect(sitting.hand.wait { !asked.isEmpty })
      #expect(!sitting.quit())
      #expect(asked.map(\.title) == ["Close it without your last changes?", "Quit without your last changes?"])
      #expect(
        asked.allSatisfy {
          $0.detail == "This document was forgotten. What you do in this window isn’t saved any more."
        })
      #expect(sitting.hand.press("Save it again"))
      #expect(sitting.waitUntilKept() && sitting.quit())
      #expect(try shelf.isKept(box))
    }
  }

  @Test("A disk that never answers can't keep the app from quitting")
  func hangingDisk() async throws {
    try await Shelf.work { shelf in
      let hang = DispatchSemaphore(value: 0)
      let hangs = Guarded(false)
      shelf.place.options.step = { _, _ in if hangs.use({ $0 }) { hang.wait() } }
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.hand.settle(1)
      sitting.waitUntilKept()
      hangs.use { $0 = true }
      sitting.drawBox()
      var asked: [Words.Saying] = []
      Asking.answer = { saying in
        asked.append(saying)
        return true
      }
      var mayQuit: Bool?
      let start = ContinuousClock.now
      Task { mayQuit = await sitting.app.prepareToQuit(within: .seconds(1)) }
      #expect(sitting.hand.wait(6) { mayQuit != nil })
      #expect(mayQuit == true && ContinuousClock.now - start < .seconds(5))
      #expect(asked.map(\.detail) == ["The disk is taking very long."])
      hangs.use { $0 = false }
      for _ in 0..<50 { hang.signal() }
    }
  }

  @Test("If the store is deleted while the app runs, what is open goes into a new one")
  func deletedWhileOpen() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.app.person.set([.name: "Nora Ellis"])
      sitting.hand.open(shelf.files.agreement)
      sitting.model.insert([shelf.files.form], at: 3)
      #expect(sitting.hand.wait { sitting.model.packet.pages.count == 4 })
      let other = sitting.window()
      other.open(shelf.files.statement)
      let untouched = sitting.drawBox(on: other)
      other.settle(1.2)
      sitting.waitUntilKept()

      try FileManager.default.removeItem(at: shelf.place.folder)
      let box = sitting.drawBox()
      #expect(sitting.hand.wait { other.controller.state.shown != nil || sitting.state.shown != nil })
      let message = sitting.state.shown ?? other.controller.state.shown
      #expect(message?.title == "Something else deleted or replaced your saved work.")
      sitting.hand.settle(2.5)
      #expect(sitting.waitUntilKept() && other.model.saver.standing == .kept)
      #expect(sitting.quit())

      let second = shelf.sit()
      #expect(second.app.person.details == [.name: "Nora Ellis"])
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.boxes() == [box] && second.model.packet.pages.count == 4, "its added file too")
      let third = second.window()
      third.open(shelf.files.statement)
      #expect(third.boxes() == [untouched])
    }
  }
}

/// The same without a window.
@MainActor
@Suite("Saving one document")
struct SaverTests {
  private func state(_ file: URL, waiting: Int) -> WorkState? {
    guard let read = try? ReadFile(file) else { return nil }
    var glance = WorkGlance()
    glance.waiting = waiting
    return WorkState(document: read.digest, work: read.packet.savedWork, glance: glance)
  }

  /// Another copy of the app may hold the store for ten seconds, and someone goes on typing meanwhile.
  @Test("What is done while forgetting fails is kept")
  func changedWhileForgettingFails() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let memory = WorkInMemory()
    let saver = Saver(try ReadFile(files.form).opened, in: Keeper(memory))
    var done = 1
    saver.content = { self.state(files.form, waiting: done).map { Saver.Content(state: $0, added: []) } }
    saver.changed()
    try await saver.settle()
    _ = try? await Saver.stop([saver]) {
      done = 2
      saver.changed()
      throw StoreProblem.busy
    }
    #expect(!saver.isSettled && saver.standing == .keeping)
    let document = try #require(saver.document)
    // It is saved by itself, and nobody asks for it here: `settle` would save it as well.
    #expect(try await isSoon { try await memory.glance(at: document).waiting == 2 })
    // And once something was deleted there is nothing left to do, whether or not all of it was.
    let left = try await Saver.stop([saver]) {
      done = 3
      saver.changed()
      await memory.forget([document])
      throw StoreProblem.partlyForgotten(.busy, goesOn: true)
    }
    #expect(left == .partlyForgotten(.busy, goesOn: true))
    #expect(saver.isSettled)
    try await saver.settle()
    #expect(await memory.documents().isEmpty)
  }

  /// Photos are put in, taken back with Undo, and others put in instead, all day.
  @Test("Files that nothing names any more make room for others, and come back with Undo")
  func manyAddedFiles() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let store = try await PrivateStore.open(at: files.folder.appending(path: "Private"), keys: KeyInMemory())
    let saver = Saver(try ReadFile(files.form).opened, in: Keeper(WorkInStore(store)))
    func photos(_ range: Range<Int>) -> [(digest: ContentDigest, name: String, contents: Data)] {
      range.map { number in
        let contents = Data("photo \(number)".utf8)
        return (ContentDigest(of: contents), "\(number).jpg", contents)
      }
    }
    var added = photos(0..<150)
    saver.content = { self.state(files.form, waiting: added.count).map { Saver.Content(state: $0, added: added) } }
    for round in 0..<4 {
      added = photos(round * 150..<(round + 1) * 150)
      saver.changed()
      try await saver.settle()
      let document = try #require(saver.document)
      let state = try await store.glance(at: document, as: WorkState.self)
      #expect(state.added.map(\.name) == added.map(\.name))
      for item in state.added {
        #expect(
          try await store.attachment(item.id, of: document).contents == Data("photo \(item.name.dropLast(4))".utf8))
      }
      let records = try FileManager.default.contentsOfDirectory(
        atPath: files.folder.appending(path: "Private/records").path)
      #expect(records.count <= 150 + Saver.spareFiles + 1, "round \(round): \(records.count)")
    }
    added = photos(0..<150)
    saver.changed()
    try await saver.settle()
    try await saver.close()
  }
}
