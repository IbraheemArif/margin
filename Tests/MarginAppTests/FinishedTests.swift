import AppKit
import DeskKit
import Foundation
import MarginCore
import PDFKit
import PrivateStore
import Testing

@testable import MarginApp
@testable import MarginUI

// The folder for finished PDFs. Every panel of the Mac is taken by the test, and every folder is in a temporary one.

extension WindowTests {
  /// Documents of the test, and what the Mac was asked to show.
  @MainActor
  private final class Mac {
    let documents: URL
    var folder: URL { documents.appending(path: "margin") }
    private(set) var panels: [NSSavePanel] = []
    private(set) var shown: [URL] = []
    private let controller: DocumentWindowController

    init(_ desk: Desk) throws {
      documents = desk.files.folder.appending(path: "Documents")
      controller = desk.hand.controller
      try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
      FinishedPDFs.documents = documents
      controller.onPanel = { [weak self] in self?.panels.append($0) }
      controller.onReveal = { [weak self] in self?.shown.append($0) }
    }

    /// Chooses a place in the panel that is open.
    func choose(_ place: URL) {
      controller.chosenPlace = place
      controller.onAnswer?(.OK)
    }

    func giveUp() { controller.onAnswer?(.cancel) }

    /// The folder, as if it had been made before.
    func makeFolder() throws { try Settled.finished.useNow(folder) }

    var names: [String] {
      get throws { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
    }
  }

  @MainActor private func lastLook(_ desk: Desk) {
    desk.hand.command("s")
    #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
  }

  private var question: String { Words.current.finished.useFolder }

  @Test("The first copy asks where finished PDFs go, makes the folder in the Mac's window and goes into it")
  func firstFolder() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      self.lastLook(desk)
      #expect(hand.frame(of: "Save in “margin”") == nil && hand.frame(of: "Save as…") == nil)
      #expect(hand.press("Save…") && model.asksForFolder && mac.panels.isEmpty)
      let copy = try #require(model.copyToSend)

      // Escape is *not now*: the last look is still there, and it asks again the next time.
      hand.press(.escape)
      #expect(!model.asksForFolder && model.copyToSend?.id == copy.id && mac.panels.isEmpty)
      #expect(Settled.finished.place == .notAsked)
      hand.settle(0.4)
      #expect(hand.press("Save…") && model.asksForFolder)
      #expect(hand.press(self.question) && hand.wait { mac.panels.count == 1 } && !model.asksForFolder)
      let panel = try #require(mac.panels.first)
      #expect(!(panel is NSOpenPanel) && panel.nameFieldStringValue == "margin" && panel.prompt == "Create Folder")
      #expect(panel.directoryURL?.standardizedFileURL.path == mac.documents.standardizedFileURL.path)
      // Nor is anything decided by giving up there.
      mac.giveUp()
      #expect(Settled.finished.place == .notAsked && model.copyToSend?.id == copy.id)
      #expect(try FileManager.default.contentsOfDirectory(atPath: mac.documents.path).isEmpty)

      #expect(hand.press("Save…") && hand.press(self.question) && hand.wait { mac.panels.count == 2 })
      mac.choose(mac.folder)
      #expect(hand.wait { model.message?.title == "Saved in the folder “margin”." })
      #expect(model.sheet == nil && model.message?.detail == nil && model.sentAt == nil)
      #expect(try mac.names == ["\(model.name).pdf"])
      let file = mac.folder.appending(path: "\(model.name).pdf")
      #expect(try Data(contentsOf: file) == copy.data)
      #expect(hand.press("Show in Finder") && mac.shown.map(\.lastPathComponent) == [file.lastPathComponent])
      #expect(mac.panels.count == 2)
    }
  }

  @Test("Return uses the folder, and a press beside the question is not now")
  func questionByKeyAndVeil() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      self.lastLook(desk)
      hand.press("Save…")
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(CGPoint(x: 30, y: hand.window.frame.height - 40))
      #expect(!model.asksForFolder && model.copyToSend != nil, "only the question has gone")
      hand.settle(0.4)
      hand.press("Save…")
      hand.settle(0.4)
      hand.press(.enter)
      #expect(hand.wait { mac.panels.count == 1 } && !model.asksForFolder)
      mac.giveUp()
      hand.press(.escape)
      #expect(model.sheet == nil)
    }
  }

  @Test("Choosing each time opens the Mac's window as ever, with all its options, and isn't asked again")
  func eachTime() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      self.lastLook(desk)
      #expect(hand.press("Save…") && hand.press("Ask me each time"))
      #expect(Settled.finished.place == .eachTime && !model.asksForFolder && mac.panels.count == 1)
      #expect(mac.panels.first?.nameFieldStringValue == "\(model.name) copy.pdf" && hand.controller.saveChoices != nil)
      mac.giveUp()
      hand.settle(0.3)
      #expect(hand.press("Save…") && !model.asksForFolder && mac.panels.count == 2)
      mac.choose(desk.files.folder.appending(path: "Mine.pdf"))
      #expect(hand.wait { model.message?.title.hasPrefix("Saved as “Mine” in “") == true })
      #expect(!FileManager.default.fileExists(atPath: mac.folder.path))
    }
  }

  @Test("A folder that is there already is confirmed in the window for opening, and what is in it stays")
  func folderThatIsThere() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      try FileManager.default.createDirectory(at: mac.folder, withIntermediateDirectories: true)
      let old = mac.folder.appending(path: "\(model.name).pdf")
      try Data("mine".utf8).write(to: old)
      self.lastLook(desk)
      #expect(hand.press("Save…") && hand.press(self.question) && hand.wait { mac.panels.count == 1 })
      let panel = try #require(mac.panels.first as? NSOpenPanel)
      #expect(panel.canChooseDirectories && !panel.canChooseFiles && panel.prompt == "Use This Folder")
      mac.choose(mac.folder)
      #expect(hand.wait { model.message?.title == "Saved in the folder “margin”." })
      #expect(model.message?.detail == "It’s called “\(model.name) 2”.")
      #expect(try mac.names.count == 2 && Data(contentsOf: old) == Data("mine".utf8))
    }
  }

  @Test("If the folder can't be made or macOS gives no lasting permission, the Mac's window opens", arguments: [0, 1])
  func folderThatCannotBe(_ way: Int) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      defer { Settled.finished.keep = { KeptFolder($0) } }
      let file = mac.documents.appending(path: "A file")
      try Data("mine".utf8).write(to: file)
      if way == 1 { Settled.finished.keep = { _ in nil } }
      self.lastLook(desk)
      #expect(hand.press("Save…") && hand.press(self.question) && hand.wait { mac.panels.count == 1 })
      mac.choose(way == 0 ? file : mac.folder)
      #expect(hand.wait { mac.panels.count == 2 })
      #expect(model.lookProblem?.title == "That folder can’t be used." && hand.controller.saveChoices != nil)
      #expect(Settled.finished.place == .notAsked)
      #expect(try FileManager.default.contentsOfDirectory(atPath: mac.documents.path) == ["A file"])
      #expect(try Data(contentsOf: file) == Data("mine".utf8))
      mac.choose(desk.files.folder.appending(path: "Mine.pdf"))
      #expect(hand.wait { model.message?.title.hasPrefix("Saved as “Mine” in “") == true })
    }
  }

  @Test("With a folder one press saves, twice under two names, and Save as… still has its options")
  func savingTwice() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      try mac.makeFolder()
      let original = try Data(contentsOf: model.url)
      for expected in [nil, "It’s called “\(model.name) 2”."] {
        self.lastLook(desk)
        #expect(hand.press("Save in “margin”"))
        #expect(
          hand.wait { model.message?.title == "Saved in the folder “margin”." } && model.message?.detail == expected)
        #expect(model.sheet == nil && mac.panels.isEmpty)
      }
      #expect(try mac.names == ["\(model.name) 2.pdf", "\(model.name).pdf"])

      self.lastLook(desk)
      #expect(hand.press("Save as…") && mac.panels.count == 1 && !model.asksForFolder)
      let choices = try #require(hand.controller.saveChoices)
      (choices.choice.password, choices.again) = ("seven quiet harbours", "seven quiet harbours")
      let place = desk.files.folder.appending(path: "Closed.pdf")
      mac.choose(place)
      #expect(hand.wait(20) { model.message?.title.hasPrefix("Saved as “Closed” in “") == true })
      #expect(PDFDocument(url: place)?.isLocked == true)
      #expect(try mac.names.count == 2 && Data(contentsOf: model.url) == original)

      // Whoever came to send one finds both ways too, and some of the pages have a name of their own.
      hand.command("s", .shift)
      #expect(hand.wait(20) { model.copyToSend != nil })
      for name in ["Send…", "Save in “margin”", "Save as…"] { #expect(hand.frame(of: name) != nil, "\(name)") }
      hand.press(.escape)
      model.send(aim: .save, only: [desk.pages[0].id])
      #expect(hand.wait(20) { model.copyToSend != nil } && hand.press("Save in “margin”"))
      #expect(hand.wait { (try? mac.names.contains("\(model.usualName).pdf")) == true })
    }
  }

  @Test("What is still to be looked at is said before anything goes into the folder, and Return goes back")
  func unfinishedCopy() async throws {
    try await Desk.work(.form) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      try mac.makeFolder()
      hand.command("s")
      #expect(model.sheet == .lastLook(.working))
      // It can't be pressed before the copy was read back.
      model.saveInFolder()
      #expect(try !model.isWriting && mac.names.isEmpty)
      #expect(hand.wait(20) { model.copyToSend != nil })
      hand.settle(0.4)
      hand.press(.enter)
      #expect(try model.sheet == nil && mac.names.isEmpty)
    }
  }

  enum Trouble: CaseIterable, Sendable { case deleted, trashed, readOnly }

  @Test("A folder that can't be used is named, and the Mac's window opens for this copy", arguments: Trouble.allCases)
  func folderInTrouble(_ trouble: Trouble) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      let files = FileManager.default
      try mac.makeFolder()
      self.lastLook(desk)
      switch trouble {
      case .deleted: try files.removeItem(at: mac.folder)
      case .trashed:
        let trash = mac.documents.appending(path: ".Trash")
        try files.createDirectory(at: trash, withIntermediateDirectories: true)
        try files.moveItem(at: mac.folder, to: trash.appending(path: "margin"))
      case .readOnly: try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: mac.folder.path)
      }
      defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: mac.folder.path) }
      #expect(hand.press("Save in “margin”"))
      #expect(hand.wait { mac.panels.count == 1 })
      let title = trouble == .readOnly ? "“margin” can’t be written to." : "“margin” can’t be found."
      #expect(model.lookProblem?.title == title && model.message == nil)
      #expect(model.lookProblem?.detail?.hasSuffix("Choose where this copy goes.") == true)
      mac.choose(desk.files.folder.appending(path: "Elsewhere.pdf"))
      #expect(hand.wait { model.message?.title.hasPrefix("Saved as “Elsewhere” in “") == true } && model.sheet == nil)
      #expect(Settled.finished.folder?.name == "margin", "it may come back, and the settings can change it")
    }
  }

  @Test("A folder that was renamed and moved is found, and called by its new name from then on")
  func renamedFolder() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      try mac.makeFolder()
      let moved = desk.files.folder.appending(path: "Papers/Done")
      try FileManager.default.createDirectory(
        at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
      try FileManager.default.moveItem(at: mac.folder, to: moved)
      self.lastLook(desk)
      #expect(hand.press("Save in “margin”"))
      #expect(hand.wait { model.message?.title == "Saved in the folder “Done”." })
      #expect(FileManager.default.fileExists(atPath: moved.appending(path: "\(model.name).pdf").path))
      #expect(Settled.finished.folder?.name == "Done" && Settled.finished.folder?.parent == "Papers")
      self.lastLook(desk)
      #expect(hand.frame(of: "Save in “Done”") != nil)
      hand.press(.escape)
    }
  }

  @Test("If the last look has gone before the folder failed, nothing opens by itself and nothing is called saved")
  func failingLater() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      try mac.makeFolder()
      let disk = DispatchSemaphore(value: 0)
      model.waitForDisk = { disk.wait() }
      self.lastLook(desk)
      #expect(hand.press("Save in “margin”") && model.isSaving)
      #expect(model.message == nil, "not before it was written")
      hand.press("Save in “margin”")
      #expect(model.saves.count == 1, "not twice")
      hand.press(.escape)
      try FileManager.default.removeItem(at: mac.folder)
      disk.signal()
      #expect(hand.wait { model.message?.kind == .question })
      #expect(model.message?.title == "“\(model.name)” wasn’t saved." && mac.panels.isEmpty)
      model.waitForDisk = {}
      hand.settle(0.4)
      #expect(hand.press("Try again") && hand.wait(20) { model.copyToSend != nil })
      #expect(model.aim == .save)
      hand.press(.escape)
    }
  }

  // MARK: The settings

  @Test("Finished PDFs have a part of the settings: the folder, another one, and saving into it or asking each time")
  func folderInSettings() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, mac) = (desk.hand, try Mac(desk))
      let window = NSWindow(
        contentRect: CGRect(origin: .zero, size: SettingsView.size), styleMask: .borderless, backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      let settings = SettingsWindow(
        engines: desk.engines, person: Person(desk.engines.keeper),
        windows: Windows(engines: desk.engines, person: Person(desk.engines.keeper)))
      // The Mac gives a press to a window that nobody works in only if it has no title bar.
      settings.make().contentView.map { view in
        window.contentView = view
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
      }
      defer { window.close() }
      var (panels, shown): ([NSOpenPanel], [URL]) = ([], [])
      settings.onPanel = { panels.append($0) }
      settings.onReveal = { shown.append($0) }
      settings.state.section = .finished
      hand.settle(0.4)
      @MainActor func press(_ name: String) throws {
        let place = try #require(Hand.frame(of: name, in: window), "\(name)")
        let point = CGPoint(x: place.midX, y: window.frame.height - place.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
          window.sendEvent(try #require(event))
        }
        hand.settle(0.3)
      }
      #expect(Hand.frame(of: "Show in Finder", in: window) == nil, "there is none yet")
      try press("Ask me each time")
      #expect(Settled.finished.place == .eachTime && panels.isEmpty)
      try press("Choose a folder…")
      #expect(panels.count == 1 && panels[0].canCreateDirectories)
      try FileManager.default.createDirectory(at: mac.folder, withIntermediateDirectories: true)
      settings.chosenPlace = mac.folder
      settings.onAnswer?(.OK)
      #expect(hand.wait { Settled.finished.known != nil })
      hand.settle(0.3)
      #expect(Settled.finished.known?.name == "margin" && Settled.finished.folder == nil, "it goes on asking")
      try press("Show in Finder")
      #expect(hand.wait { shown.map(\.lastPathComponent) == ["margin"] })
      try press("Save into this folder")
      #expect(Settled.finished.folder?.name == "margin" && panels.count == 1, "the one it knows, without a window")
      try press("Choose another folder…")
      let other = mac.documents.appending(path: "Done")
      try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
      settings.chosenPlace = other
      settings.onAnswer?(.OK)
      #expect(hand.wait { Settled.finished.folder?.name == "Done" } && panels.count == 2)

      // Asking each time keeps the folder, so that it can be used again. One that has gone can't be shown.
      try press("Ask me each time")
      #expect(Settled.finished.asksEachTime && Settled.finished.known?.name == "Done")
      try FileManager.default.removeItem(at: other)
      Task { await settings.update() }
      #expect(hand.wait { !settings.state.folderIsThere })
      #expect(Hand.frame(of: "Show in Finder", in: window) != nil, "dimmed, beside the folder that can't be found")
      try press("Save into this folder")
      #expect(Settled.finished.folder?.name == "Done" && panels.count == 2)
      #expect(FileManager.default.fileExists(atPath: mac.folder.path), "nothing is deleted")
    }
  }

  @Test(
    "While each copy asks where it goes, a quiet line in the last look asks about one folder again, and saves nothing")
  func folderLineInLastLook() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      self.lastLook(desk)
      let line = Words.current.finished.keepInOne
      #expect(hand.frame(of: line) == nil, "nobody has chosen yet")
      hand.press(.escape)
      Settled.finished.chooseEachTime()
      self.lastLook(desk)
      #expect(hand.press(line) && model.asksForFolder && mac.panels.isEmpty)
      #expect(hand.press("Ask me each time") && !model.asksForFolder && mac.panels.isEmpty, "nothing to save yet")
      #expect(hand.press(line) && hand.press(self.question) && hand.wait { mac.panels.count == 1 })
      mac.choose(mac.folder)
      #expect(hand.wait { Settled.finished.folder?.name == "margin" })
      #expect(try mac.names.isEmpty && model.copyToSend != nil, "the copy waits for the person")
      hand.settle(0.3)
      #expect(hand.frame(of: line) == nil && hand.frame(of: "Save in “margin”") != nil)
      hand.press(.escape)
    }
  }

  @Test("The menu under Saved opens the part of the settings about the folder")
  func folderSettingsFromMenu() async throws {
    try await Desk.work(.statement) { desk in
      var asked: [SettingsSection] = []
      desk.hand.controller.onSettings = { asked.append($0) }
      for case .command("Finished PDFs Folder…", let action) in desk.hand.controller.standingLines() { action() }
      #expect(asked == [.finished])
    }
  }

  @Test("Forget everything forgets which folder it was, says so, and deletes nothing in it")
  func forgettingTheFolder() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, mac) = (desk.hand, try Mac(desk))
      try mac.makeFolder()
      try Data("mine".utf8).write(to: mac.folder.appending(path: "Mine.pdf"))
      let request = ForgetRequest.everything(documents: 1, signatures: 0, details: 0, folder: "margin")
      #expect(request.goes.contains("Which folder your finished PDFs go to"))
      #expect(request.stays.hasPrefix("The folder “margin” stays too, with everything in it."))
      let windows = Windows(engines: desk.engines, person: Person(desk.engines.keeper))
      var isDone = false
      Task {
        try await windows.forgetEverything()
        isDone = true
      }
      #expect(hand.wait { isDone })
      #expect(Settled.finished.place == .notAsked)
      #expect(try mac.names == ["Mine.pdf"])
    }
  }

  @Test("The menu under Saved shows the folder once there is one, and says if it has gone")
  func folderInMenu() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, mac) = (desk.hand, desk.model, try Mac(desk))
      @MainActor func show() -> Bool {
        for line in hand.controller.standingLines() {
          if case .command(let title, let action) = line, title == "Show “margin” in Finder" {
            action()
            return true
          }
        }
        return false
      }
      #expect(!show())
      try mac.makeFolder()
      #expect(show())
      #expect(hand.wait { mac.shown.map(\.lastPathComponent) == ["margin"] })
      try FileManager.default.removeItem(at: mac.folder)
      #expect(show())
      #expect(hand.wait { model.message?.title == "“margin” can’t be found." } && mac.shown.count == 1)
    }
  }
}

extension WindowTests {
  @Test("That the last folder is gone says nothing about the one that was chosen while its disk was asked")
  func folderChosenMeanwhile() async throws {
    try await Desk.work(.statement) { desk in
      let hand = desk.hand
      let settings = SettingsWindow(
        engines: desk.engines, person: Person(desk.engines.keeper),
        windows: Windows(engines: desk.engines, person: Person(desk.engines.keeper)))
      let (old, new) = (desk.files.folder.appending(path: "Old"), desk.files.folder.appending(path: "New"))
      try Settled.finished.useNow(old)
      try FileManager.default.removeItem(at: old)
      let disk = SilentPlace(old)
      defer { disk.answer() }
      Task { await settings.update() }
      #expect(hand.wait { disk.count == 1 })
      settings.onPanel = { _ in }
      settings.chosenPlace = new
      settings.finishedActions.change()
      settings.onAnswer?(.OK)
      #expect(hand.wait { Settled.finished.known?.name == "New" } && settings.state.folderIsThere)
      disk.answer()
      hand.settle(0.5)
      #expect(settings.state.folderIsThere, "it was made just now")
      // If it is the one that was chosen, it is said.
      try FileManager.default.removeItem(at: new)
      Task { await settings.update() }
      #expect(hand.wait { !settings.state.folderIsThere })
    }
  }
}
