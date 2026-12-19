import AppKit
import CryptoKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp
@testable import PrivateStore

// Everything that can go wrong with the store, and that the app stays usable meanwhile.

extension WindowTests {
  /// A Keychain that says no until it is asked nicely.
  private final class Refusing: KeyKeeper, @unchecked Sendable {
    let real: any KeyKeeper
    var refuses = true
    init(_ real: any KeyKeeper) { self.real = real }
    private func ask() throws { if refuses { throw StoreProblem.keyRefused } }
    func load() throws -> SymmetricKey? {
      try ask()
      return try real.load()
    }
    func create() throws -> SymmetricKey {
      try ask()
      return try real.create()
    }
    func delete() throws { try real.delete() }
    func putBack(_ key: SymmetricKey) throws -> Bool { try real.putBack(key) }
  }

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

      let keys = Refusing(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      #expect(second.state.message?.title == "Your saved work can’t be opened.")
      #expect(second.state.message?.action == "Try again")
      second.hand.open(shelf.files.agreement)
      #expect(second.bar == "Kept until you quit")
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

      keys.refuses = false
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { second.keeper.lasts })
      #expect(second.hand.wait { second.hand.boxes() == [earlier] }, "the earlier work is there")
      #expect(second.waitUntilKept() && second.bar == "Kept on this Mac")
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
      #expect(again.model.packet.pages.count == 2 && again.model.question == nil)
    }
  }

  @Test("Earlier work that is found under the slip waits until it is closed")
  func foundUnderTheSlip() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.hand.type("b")
      first.hand.wait { !first.hand.desk.wordsAreMissing }
      first.hand.drag(from: first.hand.onPage(0, 75, 675), to: first.hand.onPage(0, 200, 675))
      let black = first.hand.boxes()
      #expect(black.count == 1 && first.quit())

      let keys = Refusing(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      second.hand.command("s", .shift)
      #expect(second.hand.wait(20) { second.model.copyToSend != nil })
      let copy = second.model.copyToSend?.id
      keys.refuses = false
      second.keeper.openStore(.explain)
      #expect(second.hand.wait { second.keeper.lasts })
      second.hand.settle(1)
      #expect(second.hand.boxes().isEmpty, "what is on the slip is what goes out")
      #expect(second.model.copyToSend?.id == copy)
      second.hand.press(.escape)
      #expect(second.hand.wait { second.hand.boxes() == black })

      // The same for work that was asked for a moment before.
      second.hand.command("s", .shift)
      #expect(second.hand.wait(40) { second.model.copyToSend != nil })
      #expect(second.model.copyToSend?.report.blackAreas == 1)
    }
  }

  @Test("Work that was done before the store opened is kept beside earlier work on the same file")
  func openedLate() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      let earlier = first.drawBox()
      #expect(first.quit())
      let keys = Refusing(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      let own = second.drawBox(300)
      keys.refuses = false
      #expect(second.hand.press("Try again"))
      #expect(second.hand.wait { second.model.question != nil })
      #expect(second.model.question?.message().title == "You worked on this PDF today.")
      #expect(second.hand.boxes() == [own] && second.waitUntilKept())
      #expect(second.hand.press("Carry on"))
      #expect(second.hand.wait { second.hand.boxes() == [earlier] })
      let both = try second.documents
      #expect(both.count == 2)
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
      let message = try #require(second.state.message)
      #expect(message.title == "Your saved work can’t be opened." && message.action == "Start again")
      #expect(message.detail?.contains("set aside, not deleted") == true)
      second.hand.open(shelf.files.agreement)
      let own = second.drawBox(300)
      second.hand.settle(1)
      #expect(second.bar == "Kept until you quit" && second.hand.boxes() == [own])
      #expect(
        try FileManager.default.contentsOfDirectory(atPath: records.path).sorted() == before)

      #expect(second.hand.press("Start again"))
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
      #expect(second.state.message?.detail?.contains("newer version") == true)
      #expect(second.state.message?.action == nil)
      second.hand.open(shelf.files.agreement)
      second.drawBox()
      second.hand.settle(1)
      #expect(second.bar == "Kept until you quit")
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
      #expect(second.hand.wait { second.state.message != nil })
      let message = try #require(second.state.message)
      #expect(message.title == "The work on one document was damaged and can’t be opened.")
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
      #expect(sitting.hand.wait { sitting.bar == "Not kept yet" })
      #expect(sitting.model.message?.title == "Your last changes aren’t kept yet.")
      #expect(sitting.model.message?.detail?.hasPrefix(Notice.reason(for: problem)) == true)
      // Everything goes on, and nothing more is said about it.
      sitting.model.message = nil
      let second = sitting.drawBox(300)
      sitting.hand.settle(1.5)
      #expect(sitting.model.message == nil && sitting.bar == "Not kept yet")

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
      #expect(sitting.hand.wait { other.controller.state.message != nil || sitting.state.message != nil })
      let message = sitting.state.message ?? other.controller.state.message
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
