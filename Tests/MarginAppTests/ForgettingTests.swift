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
      #expect(other.controller.state.message == nil)
      // Nor does anything that was still on its way bring it back.
      other.settle(1.5)
      #expect(self.records(shelf) == left)
      #expect(sitting.hand.controller.model != nil)
      #expect(sitting.state.recents.map(\.name) == ["Statement"])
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
      #expect(second.state.message == nil)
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
        #expect(sitting.model.question == nil && sitting.state.message == nil)
        last = sitting.hand.boxes().count
        #expect(last >= promised, "round \(round)")
      }
    }
  }
}
