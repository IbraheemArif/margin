import AppKit
import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp
@testable import MarginUI
@testable import PrivateStore

// A PDF that somebody has worked on is opened again: go on with that, or start fresh.

extension WindowTests {
  /// The app, for somebody who hasn't changed the setting.
  @MainActor private func sit(_ shelf: Shelf, asks: Bool = true, size: CGSize? = nil) -> Sitting {
    let sitting = size.map { Sitting(at: shelf.place, size: $0) } ?? shelf.sit()
    Settled.asksAboutWork = asks
    return sitting
  }

  /// Hands a file over the way Finder, the Dock and *Open With* do.
  @MainActor private func fromFinder(_ file: URL, _ sitting: Sitting) {
    sitting.app.application(NSApplication.shared, open: [file])
    sitting.hand.wait {
      !sitting.state.isOpening && sitting.state.phase != .empty || sitting.state.message != nil
    }
    sitting.hand.settle(0.4)
  }

  @MainActor private func offers(_ sitting: Sitting) -> [WorkOffer] {
    if case .offering(let offers, _) = sitting.state.phase { offers } else { [] }
  }

  /// Draws something on the agreement and quits. Returns what was drawn.
  @MainActor private func workedOn(_ shelf: Shelf, _ file: URL) -> Mark.ID {
    let sitting = shelf.sit()
    sitting.hand.open(file)
    let box = sitting.drawBox()
    #expect(sitting.waitUntilKept() && sitting.quit())
    return box
  }

  @MainActor private func records(_ shelf: Shelf) -> [String: Data] {
    let folder = shelf.place.folder.appending(path: "records")
    return Dictionary(
      uniqueKeysWithValues: shelf.names("records").map {
        ($0, (try? Data(contentsOf: folder.appending(path: $0))) ?? Data())
      })
  }

  @Test("A PDF with work on it asks before any of it is shown, and Continue goes on with it")
  func offersWork() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let first = shelf.sit()
      first.hand.open(file)
      let pages = first.model.packet.pages.map(\.id)
      let box = first.drawBox()
      for x in [60.0, 200] {
        first.model.add(.blackout(CGRect(x: x, y: 100, width: 90, height: 20), text: "5550104728"), to: pages[0])
      }
      #expect(first.waitUntilKept() && first.quit())
      let before = self.records(shelf)

      let second = self.sit(shelf)
      self.fromFinder(file, second)
      let offer = try #require(self.offers(second).first)
      #expect(self.offers(second).count == 1 && second.hand.controller.model == nil, "nothing is on the pages")
      #expect(offer.moment.hasPrefix("Today at ") && offer.made == "One mark, two details blacked out")
      #expect(offer.image != nil)
      #expect(self.records(shelf) == before, "asking changes nothing")
      for name in ["Continue", "Start fresh", "Close", "Always continue, and don’t ask"] {
        #expect(second.hand.frame(of: name) != nil, "\(name)")
      }
      #expect(second.hand.frame(of: "Other work…") == nil)
      // The same file once more only shows the question again.
      self.fromFinder(file, second)
      #expect(second.windows.all.count == 1 && self.offers(second).count == 1)

      second.hand.press(.enter)
      try #require(second.hand.wait { second.hand.controller.model != nil })
      #expect(second.hand.boxes().first == box && second.model.heldDetailCount == 2)
      #expect(second.model.question == nil && second.model.message == nil, "never two questions")
      second.hand.settle(0.4)
      // It is open now, and only comes to the front.
      self.fromFinder(file, second)
      #expect(second.windows.all.count == 1 && second.state.phase == .document)
    }
  }

  @Test("A PDF without work, or that was only read, opens at once, and so does work that is chosen from the list")
  func offersNothing() async throws {
    try await Shelf.work { shelf in
      let (file, read) = (shelf.files.agreement, shelf.files.statement)
      let first = self.sit(shelf)
      self.fromFinder(read, first)
      #expect(first.state.phase == .document)
      first.hand.settle(1.5)
      #expect(first.quit())
      let box = self.workedOn(shelf, file)

      let second = self.sit(shelf)
      self.fromFinder(read, second)
      #expect(second.state.phase == .document && second.model.question == nil)
      #expect(second.quit())
      let third = self.sit(shelf)
      third.hand.settle(0.4)
      let recent = try #require(third.state.recents.first { $0.name == "Rental agreement" })
      third.hand.controller.onOpenRecent(recent.id, third.hand.controller)
      try #require(third.hand.wait { third.hand.controller.model != nil })
      #expect(third.hand.boxes() == [box])
    }
  }

  @Test("Escape and the cross put the file away without opening it", arguments: [true, false])
  func leavesTheOffer(byKey: Bool) async throws {
    try await Shelf.work { shelf in
      _ = self.workedOn(shelf, shelf.files.agreement)
      let before = self.records(shelf)
      let sitting = self.sit(shelf)
      self.fromFinder(shelf.files.agreement, sitting)
      if byKey { sitting.hand.press(.escape) } else { #expect(sitting.hand.press("Close")) }
      #expect(sitting.hand.wait { sitting.state.phase == .empty })
      #expect(sitting.hand.controller.model == nil && sitting.hand.controller.file == nil)
      #expect(Settled.asksAboutWork && sitting.state.message == nil)
      sitting.hand.settle(1)
      #expect(sitting.quit() && self.records(shelf) == before)
    }
  }

  @Test("Starting fresh shows the PDF as it is on the disk, and doing nothing then leaves nothing behind")
  func startsFresh() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let box = self.workedOn(shelf, file)
      let before = self.records(shelf)
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      #expect(second.hand.press("Start fresh"))
      try #require(second.hand.wait { second.hand.controller.model != nil })
      #expect(second.hand.boxes().isEmpty && !second.model.hasWork && second.model.question == nil)
      second.hand.settle(1.5)
      #expect(second.bar.isEmpty)
      #expect(second.quit() && self.records(shelf) == before)

      // Something that was taken back is nothing either.
      let third = self.sit(shelf)
      self.fromFinder(file, third)
      try #require(third.hand.press("Start fresh") && third.hand.wait { third.hand.controller.model != nil })
      third.drawBox(300)
      #expect(third.waitUntilKept() && self.records(shelf).count == before.count + 1)
      third.hand.command("z")
      #expect(third.quit() && self.records(shelf) == before)
      let isKept = try shelf.isKept(box)
      #expect(isKept)
    }
  }

  @Test("Quitting right after starting fresh keeps both, and the last one is offered first")
  func quitsAfterStartingFresh() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let earlier = self.workedOn(shelf, file)
      let old = self.records(shelf)
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      try #require(second.hand.press("Start fresh") && second.hand.wait { second.hand.controller.model != nil })
      let own = second.drawBox(300)
      #expect(second.quit())
      let now = self.records(shelf)
      #expect(now.count == 2 && old.allSatisfy { now[$0.key] == $0.value }, "the earlier one wasn't touched")

      let third = self.sit(shelf)
      self.fromFinder(file, third)
      #expect(self.offers(third).count == 2)
      var shown: [MenuAnchor.Item] = []
      MenuAnchor.onShow = { shown = $0 }
      defer { MenuAnchor.onShow = nil }
      #expect(third.hand.press("Other work…") && shown.count == 1)
      guard case .choice(let title, _, let choose)? = shown.first else { return #expect(Bool(false)) }
      #expect(title.hasPrefix("Today at ") && title.hasSuffix(": One mark"))
      // It takes the place of the one that is offered, and nothing is opened yet.
      choose()
      third.hand.settle(0.3)
      #expect(third.hand.controller.model == nil && third.hand.press("Continue"))
      try #require(third.hand.wait { third.hand.controller.model != nil } && third.hand.boxes() == [earlier])
      #expect(third.quit())
      let fourth = self.sit(shelf, asks: false)
      self.fromFinder(file, fourth)
      #expect(fourth.hand.boxes() == [own], "what was worked on last, and not what was looked at last")
    }
  }

  @Test("Earlier work is found under Saved and in the menu bar, there and back, and nothing is lost on the way")
  func goesBackAndForth() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let earlier = self.workedOn(shelf, file)
      let sitting = self.sit(shelf)
      self.fromFinder(file, sitting)
      try #require(sitting.hand.press("Start fresh") && sitting.hand.wait { sitting.hand.controller.model != nil })
      #expect(sitting.hand.wait { sitting.model.earlier.count == 1 })
      let own = sitting.drawBox(300)
      @MainActor func works() -> [StandingLine] {
        for case .list("Go Back to Earlier Work", let lines) in sitting.hand.controller.standingLines() { return lines }
        return []
      }
      for (index, expected) in [earlier, own, earlier].enumerated() {
        let lines = works()
        #expect(lines.count == 1)
        guard case .command(let title, let goBack)? = lines.first else { return }
        #expect(title.hasPrefix("Today at "))
        let menu = NSMenu()
        sitting.hand.controller.fillEarlier(menu)
        #expect(menu.items.map(\.title) == [title])
        if index == 1 { menu.performActionForItem(at: 0) } else { goBack() }
        #expect(sitting.hand.wait { sitting.hand.boxes() == [expected] }, "\(index)")
        #expect(sitting.hand.wait { sitting.model.earlier.allSatisfy { $0.id != sitting.model.saver.document } })
        sitting.hand.settle(0.3)
        #expect(sitting.model.message?.title == "This is your earlier work." && sitting.model.question == nil)
      }
      #expect(sitting.quit())
      let areKept = try [shelf.isKept(earlier), shelf.isKept(own)]
      #expect(areKept == [true, true])
    }
  }

  @Test("The box says that nobody needs to be asked again, and the settings take that back")
  func alwaysContinues() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let box = self.workedOn(shelf, file)
      let second = self.sit(shelf)
      Settled.store.removeObject(forKey: "AsksAboutWork")
      #expect(Settled.asksAboutWork, "that is how it begins")
      self.fromFinder(file, second)
      #expect(second.hand.press("Always continue, and don’t ask") && Settled.asksAboutWork, "not before they choose")
      try #require(second.hand.press("Continue") && second.hand.wait { second.hand.controller.model != nil })
      #expect(!Settled.asksAboutWork && second.hand.boxes() == [box])
      #expect(second.quit())
      let third = self.sit(shelf, asks: false)
      self.fromFinder(file, third)
      #expect(third.state.phase == .document && third.hand.boxes() == [box])

      let settings = SettingsWindow(
        engines: third.app.engines, person: third.app.person, windows: third.windows)
      _ = settings.make()
      Task { await settings.update() }
      #expect(third.hand.wait { !settings.state.asksAboutWork })
      settings.state.asksAboutWork = true
      #expect(Settled.asksAboutWork)
    }
  }

  @Test("A PDF that has changed is asked about as before, and never twice")
  func changedAndOffered() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      _ = self.workedOn(shelf, file)
      try Papers.report(5).write(to: file)
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      #expect(self.offers(second).isEmpty && second.hand.boxes().isEmpty)
      let asked = try #require(second.model.question).message()
      #expect(asked.title == "This PDF has changed since you worked on it.")
      // Something is done without an answer. From then on that question belongs to this work, and comes alone.
      let own = second.drawBox(300)
      #expect(second.waitUntilKept() && second.quit())
      let third = self.sit(shelf)
      self.fromFinder(file, third)
      #expect(self.offers(third).isEmpty && third.hand.boxes() == [own])
      #expect(third.model.question?.message().title == "This PDF has changed since you worked on it.")
    }
  }

  @Test("Work that can't be read says so, and isn't offered")
  func offersOnlyWhatCanBeRead() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      _ = self.workedOn(shelf, file)
      let name = try #require(shelf.names("records").first)
      let record = shelf.place.folder.appending(path: "records/\(name)")
      var bytes = try Data(contentsOf: record)
      bytes[bytes.count - 40] ^= 1
      try bytes.write(to: record)
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      #expect(self.offers(second).isEmpty && second.state.phase == .document)
      #expect(second.hand.wait { !second.said.isEmpty }, "it isn't passed over in silence")
      #expect(second.model.earlier.isEmpty)
    }
  }

  @Test("Forgetting goes for all work on the file and says how much, also while it is being offered")
  func forgetsAllOfIt() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      _ = self.workedOn(shelf, file)
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      try #require(second.hand.press("Start fresh") && second.hand.wait { second.hand.controller.model != nil })
      second.drawBox(300)
      #expect(second.waitUntilKept())
      #expect(second.hand.choose("Forget This Document…"))
      #expect(second.hand.wait { second.model.otherWork == 1 })
      second.hand.press(.escape)
      #expect(second.quit())

      let third = self.sit(shelf)
      self.fromFinder(file, third)
      let document = try #require(try third.documents.first)
      third.finish { try await third.windows.forget(document.id) }
      try #require(third.hand.wait { third.hand.controller.model != nil }, "there is nothing left to ask")
      #expect(third.hand.boxes().isEmpty && !third.model.hasWork)
      third.hand.settle(0.5)
      #expect(third.quit())
      #expect(try shelf.inStore { try await $0.documents().count } <= 1)
    }
  }

  @Test("Work that only turns up once the store opens is asked about over the pages")
  func offersLate() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      let box = self.workedOn(shelf, file)
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = self.sit(shelf)
      self.fromFinder(file, second)
      #expect(second.state.phase == .document && second.hand.boxes().isEmpty)
      keys.agree()
      second.keeper.openStore(.explain)
      #expect(second.hand.wait { second.model.question != nil } && second.hand.boxes().isEmpty)
      #expect(second.model.question?.message().title == "You worked on this PDF today.")
      second.model.endQuestion(.action)
      #expect(second.hand.wait { second.hand.boxes() == [box] })
    }
  }

  @Test("A PDF with a password is asked about only once it is open, and without a picture")
  func offersLocked() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.locked(Papers.statement(), password: "sesame"), named: "Locked.pdf")
      let first = shelf.sit()
      first.hand.controller.open(file)
      @MainActor func unlock(_ sitting: Sitting) {
        #expect(sitting.hand.wait { if case .locked = sitting.state.phase { true } else { false } })
        sitting.hand.settle(0.3)
        sitting.hand.type("sesame")
        sitting.hand.press(.enter)
      }
      unlock(first)
      try #require(first.hand.wait { first.hand.controller.model != nil })
      let box = first.drawBox()
      #expect(first.waitUntilKept() && first.quit())

      let second = self.sit(shelf)
      second.app.application(NSApplication.shared, open: [file])
      unlock(second)
      #expect(second.hand.wait { !self.offers(second).isEmpty })
      #expect(self.offers(second).first?.image == nil)
      second.hand.settle(0.3)
      second.hand.press(.enter)
      try #require(second.hand.wait { second.hand.controller.model != nil } && second.hand.boxes() == [box])
    }
  }

  @Test("What there is stands in one line, and what is black is always in it")
  func offerWords() throws {
    let words = Words.current.again
    func made(_ made: Words.Made) -> String { words.made(made) }
    #expect(made(.init(answers: 12, signatures: 1, blackouts: 2)) == "12 answers, a signature, two details blacked out")
    #expect(
      made(.init(blackouts: 1, others: 3, heldPages: 1)) == "Three marks, one page left out, one detail blacked out")
    #expect(made(.init()) == "Only its pages were changed")
    let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14)))
    #expect(words.moment(now, now, false) == "Today at " + now.formatted(date: .omitted, time: .shortened))
    #expect(words.moment(now.addingTimeInterval(-86_400 * 30), now, false).hasPrefix("On November 20 at "))
  }
}
