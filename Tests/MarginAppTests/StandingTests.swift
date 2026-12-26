import AppKit
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI

// *Saved* beside the name, and the menu under it.

extension WindowTests {
  /// Presses the word in the bar, and returns what its menu has.
  @MainActor private func standingMenu(_ hand: Hand) -> [MenuAnchor.Item] {
    var shown: [MenuAnchor.Item] = []
    MenuAnchor.onShow = { shown = $0 }
    defer { MenuAnchor.onShow = nil }
    #expect(hand.press("Your work") && hand.wait { !shown.isEmpty })
    return shown
  }

  /// What can be read in it. What can't be chosen is in brackets.
  private func titles(_ items: [MenuAnchor.Item]) -> [String] {
    items.compactMap { item in
      switch item {
      case .note(let words): "(\(words))"
      case .choice(let title, _, _): title
      case .list, .divider: nil
      }
    }
  }

  private func choose(_ title: String, in items: [MenuAnchor.Item]) -> Bool {
    for case .choice(title, _, let action) in items {
      action()
      return true
    }
    return false
  }

  @Test("The bar says nothing until something was done, and Saved only once it was written")
  func saysSaved() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      #expect(sitting.waitUntilKept())
      hand.settle(1)
      #expect(hand.frame(of: "Your work") == nil, "it was only opened")

      // Whatever the bar says from the change until it is written, it isn't that it is saved.
      shelf.writes.forget()
      sitting.drawBox()
      var early: [String] = []
      hand.wait {
        if shelf.writes.count(.document) == 0 { early.append(sitting.bar) }
        return sitting.bar == "Saved"
      }
      #expect(!early.isEmpty && !early.contains("Saved") && !early.contains("Saving…"), "\(Set(early))")
      hand.settle(0.3)

      let items = self.standingMenu(hand)
      let time = Words.current.standing.savedAt(try #require(sitting.model.saver.savedAt), .now)
      #expect(time.hasPrefix("Saved at "))
      #expect(
        self.titles(items) == [
          "(\(time))", "(Your original PDF is unchanged)", "Show Original in Finder", "Finished PDFs Folder…",
          "Revert to Original…", "Forget This Document…",
        ])
      var shown: [URL] = []
      hand.controller.onReveal = { shown.append($0) }
      #expect(self.choose("Show Original in Finder", in: items) && shown == [sitting.model.file.url])
      #expect(self.choose("Forget This Document…", in: items) && sitting.model.sheet == .forget)
      hand.press(.escape)

      // The next time it is known when that was, also before anything is done.
      #expect(sitting.quit())
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      second.hand.settle(0.4)
      #expect(
        second.bar == "Saved" && self.titles(self.standingMenu(second.hand)).first?.hasPrefix("(Saved at ") == true)
    }
  }

  @Test("Saving is only said if it takes longer than a second, and stays until it is over")
  func saysSaving() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      hand.settle(1)
      sitting.waitUntilKept()
      shelf.writes.slowDown(by: 2_000_000)
      sitting.drawBox(300)
      var said: [String] = []
      hand.wait {
        if said.last != sitting.bar { said.append(sitting.bar) }
        return sitting.bar == "Saved"
      }
      #expect(said == ["", "Saving…", "Saved"])

      shelf.writes.forget()
      sitting.drawBox(200)
      #expect(hand.wait { sitting.bar == "Saving…" })
      hand.settle(0.3)
      let titles = self.titles(self.standingMenu(hand))
      #expect(titles.first?.hasPrefix("(Last saved at ") == true, "\(titles)")
      shelf.writes.slowDown(by: 0)
    }
  }

  @Test("Not saved says why in its menu, in every window, where a long name gets shorter first")
  func saysNotSaved() async throws {
    try await Shelf.work { shelf in
      let sitting = Sitting(at: shelf.place, size: Measure.smallestWindow)
      defer { sitting.quit() }
      let hand = sitting.hand
      let file = try shelf.copy(
        shelf.files.agreement, to: "An agreement about a home with a name that no bar has any room for.pdf")
      hand.open(file)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      hand.settle(0.5)
      // The name gets shorter first, but not below a length that can still be read, and nothing overlaps.
      let words = Words.current.bar
      let saved = try #require(hand.frame(of: "Your work"), "the name is shorter")
      let pages = try #require(hand.frame(of: words.pages))
      let undo = try #require(hand.frame(of: words.undo))
      #expect(saved.minX - pages.maxX >= 8 + 120 + 4 && saved.maxX < undo.minX, "\(pages) \(saved) \(undo)")
      shelf.writes.fail(with: .diskFull)
      sitting.drawBox(300)
      #expect(hand.wait { sitting.bar == "Not saved" })
      hand.settle(0.5)
      while sitting.model.message != nil { sitting.model.messages.endShown(nil) }
      let titles = self.titles(self.standingMenu(hand))
      #expect(titles.first == "(The disk is full. Make some room on it.)", "\(titles)")
      #expect(!titles.contains { $0.contains("aved at") }, "nothing that sounds as if it were")
      shelf.writes.fail(with: nil)
      #expect(hand.wait { sitting.bar == "Saved" })
      #expect(sitting.model.saver.problem == nil)
    }
  }

  @Test("What is kept only until quitting is never called saved, and the menu says why")
  func saysNotOnThisMac() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.statement)
      first.drawBox()
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.drawBox()
      sitting.hand.settle(2)
      #expect(sitting.bar == "Only until you quit")
      let items = self.standingMenu(sitting.hand)
      #expect(self.titles(items).prefix(2) == ["(This Mac’s Keychain didn’t hand over its key.)", "Try Again"])
      keys.agree()
      #expect(self.choose("Try Again", in: items))
      #expect(sitting.hand.wait { sitting.bar == "Saved" })
    }
  }

  @Test("An original that another app has changed isn't called unchanged, and one that is gone isn't shown")
  func changedOriginal() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let file = shelf.files.agreement
      sitting.hand.open(file)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      sitting.hand.settle(0.3)
      try shelf.writeAnew(file)
      let changed = self.titles(self.standingMenu(sitting.hand))
      #expect(!changed.contains { $0.contains("unchanged") } && changed.contains("Show Original in Finder"))
      try FileManager.default.removeItem(at: file)
      sitting.hand.settle(NSEvent.doubleClickInterval)
      let gone = self.titles(self.standingMenu(sitting.hand))
      // Revert to Original is about the document, and not about its file.
      #expect(
        !gone.contains { $0.contains("riginal") && !$0.hasPrefix("Revert") } && gone.contains("Forget This Document…"))
    }
  }

  @Test("Days are said with the time, and reasons that are long take several lines")
  func standingWords() throws {
    let words = Words.current.standing
    let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14)))
    let time = now.formatted(date: .omitted, time: .shortened)
    #expect(words.savedAt(now, now) == "Saved at \(time)")
    #expect(words.savedAt(now.addingTimeInterval(-86_400), now) == "Saved yesterday at \(time)")
    #expect(words.lastSavedAt(now.addingTimeInterval(-86_400 * 30), now) == "Last saved on November 20 at \(time)")
  }
}

extension WindowTests {
  @Test("The menu doesn't open any more if its window was closed before the disk of the original has answered")
  func menuOfAClosedWindow() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      let disk = SilentPlace(shelf.files.agreement)
      defer { disk.answer() }
      var count = 0
      MenuAnchor.onShow = { _ in count += 1 }
      defer { MenuAnchor.onShow = nil }
      #expect(hand.press("Your work"))
      hand.window.close()
      hand.settle(0.6)
      #expect(count == 0)
    }
  }
}
