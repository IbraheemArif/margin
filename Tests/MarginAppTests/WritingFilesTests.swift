import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

extension WindowTests {
  /// The last look with a finished copy on it.
  @MainActor private func lastLook(_ desk: Desk) {
    desk.hand.command("s")
    #expect(desk.hand.wait(20) { desk.model.copyToSend != nil })
  }

  @MainActor private func refuses(_ choices: SaveChoices, _ panel: NSSavePanel, _ place: URL) -> Bool {
    do { try choices.panel(panel, validate: place) } catch { return true }
    return false
  }

  /// A folder that nothing can be written into.
  private func closedFolder(_ desk: Desk) throws -> URL {
    let folder = desk.files.folder.appending(path: "Closed")
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o500])
    return folder
  }

  private func open(_ folder: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
  }

  @Test("A copy that takes a moment is saved once, says so in the last look, and leaves another sheet alone")
  func slowSaving() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      self.lastLook(desk)
      let place = desk.files.folder.appending(path: "Closed.pdf")
      let disk = DispatchSemaphore(value: 0)
      model.waitForDisk = { disk.wait() }
      model.save(to: place, as: SaveChoice(password: "seven quiet harbours"))
      #expect(model.isSaving && model.saves.count == 1)
      hand.settle(0.4)
      var panels = 0
      hand.controller.onPanel = { _ in panels += 1 }
      hand.press("Save…")
      hand.press(.enter)
      hand.controller.chooseWhereToSave()
      #expect(panels == 0 && model.isSaving, "it is busy")
      model.save(to: place, as: SaveChoice(password: "another"))
      #expect(model.saves.count == 1, "not twice")
      // Somebody goes on working, and has a signature in hand when the file is there.
      hand.press(.escape)
      model.choose(.sign)
      #expect(model.sheet == .signature(nil))
      disk.signal()
      #expect(hand.wait(20) { !model.isWriting })
      hand.settle(0.1)
      #expect(model.sheet == .signature(nil) && model.message?.title.hasPrefix("Saved as “Closed”") != true)
      #expect(PDFDocument(url: place)?.unlock(withPassword: "seven quiet harbours") == true)
      model.closeSheet()
      #expect(hand.wait { model.message?.title.hasPrefix("Saved as “Closed” in “") == true })

      // If the last look is still there, it goes.
      model.waitForDisk = {}
      self.lastLook(desk)
      model.save(to: desk.files.folder.appending(path: "Again.pdf"), as: SaveChoice(password: "x"))
      #expect(hand.wait(20) { model.message?.title.hasPrefix("Saved as “Again” in “") == true } && model.sheet == nil)
    }
  }

  @Test("A file that couldn't be saved is said in its last look, or asked about once that has gone")
  func savingFails() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = try self.closedFolder(desk)
      defer { try? self.open(folder) }
      let place = folder.appending(path: "Mine.pdf")
      let choice = SaveChoice(password: "seven quiet harbours")
      self.lastLook(desk)
      model.save(to: place, as: choice)
      #expect(hand.wait(20) { model.lookProblem?.title == "It wasn’t saved." })
      #expect(model.copyToSend != nil && !model.isSaving && model.message == nil)
      hand.settle(0.3)
      #expect(hand.frame(of: "Save…") != nil)

      model.save(to: place, as: choice)
      #expect(model.lookProblem == nil, "it is being tried again")
      hand.press(.escape)
      #expect(hand.wait(20) { model.message?.title == "“Mine” wasn’t saved." }, "\(model.message as Any)")
      #expect(model.message?.kind == .question && model.message?.action == "Try again")
      #expect(model.message?.detail?.contains("Mine") == true, "\(model.message?.detail as Any)")
      // It stays until somebody answers, also when something else is said.
      model.delete(pages: model.packet.pages.map(\.id))
      model.say("Something else.")
      hand.settle(0.2)
      #expect(model.message?.title == "“Mine” wasn’t saved.")
      try self.open(folder)
      hand.settle(0.5)
      #expect(hand.press("Try again"))
      #expect(hand.wait(20) { PDFDocument(url: place)?.isLocked == true })
      // What only tells something waits for nobody, and isn't said while the other problem is open.
      #expect(model.message?.title == "One page has to stay, or there would be nothing to send.")
    }
  }

  @Test("Trying again never saves a copy of how the pages were before")
  func savingAgainAfterAChange() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = try self.closedFolder(desk)
      defer { try? self.open(folder) }
      let place = folder.appending(path: "Mine.pdf")
      self.lastLook(desk)
      model.save(to: place, as: SaveChoice(password: "x"))
      hand.press(.escape)
      #expect(hand.wait(20) { model.message?.kind == .question })
      model.add(.blackout(CGRect(x: 60, y: 60, width: 200, height: 300)), to: desk.pages[0].id)
      try self.open(folder)
      model.messages.endShown(.action)
      #expect(hand.wait(20) { model.copyToSend != nil }, "there is another last look")
      #expect(model.copyToSend?.pages[0].hasBlackout == true)
      #expect(!FileManager.default.fileExists(atPath: place.path))
    }
  }

  @Test("The window waits for a file that is being written, and stays if it couldn't be")
  func closingWhileSaving() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = try self.closedFolder(desk)
      defer { try? self.open(folder) }
      self.lastLook(desk)
      let disk = DispatchSemaphore(value: 0)
      model.waitForDisk = { disk.wait() }
      model.save(to: folder.appending(path: "Mine.pdf"), as: SaveChoice(password: "x"))
      hand.press(.escape)
      #expect(!hand.controller.windowShouldClose(hand.window))
      disk.signal()
      #expect(hand.wait(20) { model.message?.kind == .question })
      hand.settle(0.5)
      #expect(hand.window.isVisible)
      try self.open(folder)
      model.waitForDisk = {}
      model.messages.endShown(.action)
      #expect(!hand.controller.windowShouldClose(hand.window))
      #expect(hand.wait(20) { !hand.window.isVisible })
      #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Mine.pdf").path))
    }
  }

  @Test("The app waits for a file that is being written before it quits, and asks if that takes too long")
  func quittingWhileSaving() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, files) = (sitting.hand, shelf.files)
      #expect(hand.open(files.statement))
      let place = files.folder.appending(path: "Last.pdf")
      @MainActor func save(by disk: DispatchSemaphore) {
        hand.command("s")
        #expect(hand.wait(20) { hand.model.copyToSend != nil })
        hand.model.waitForDisk = { disk.wait() }
        hand.model.save(to: place, as: SaveChoice(password: "x"))
        hand.press(.escape)
      }
      @MainActor func quit(within limit: Duration) -> Bool? {
        var answer: Bool?
        Task { answer = await sitting.app.prepareToQuit(within: limit) }
        hand.wait(20) { answer != nil }
        return answer
      }
      var asked: [String] = []
      Asking.answer = {
        asked.append($0.title)
        return false
      }
      defer { Asking.answer = nil }
      let slow = DispatchSemaphore(value: 0)
      save(by: slow)
      #expect(quit(within: .milliseconds(200)) == false)
      #expect(asked == ["Quit while a copy is still being saved?"])
      slow.signal()
      #expect(quit(within: .seconds(10)) == true && asked.count == 1)
      #expect(FileManager.default.fileExists(atPath: place.path))
    }
  }

  @Test("The password of a copy is typed twice, and nothing is saved while the two differ")
  func passwordTwice() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, controller) = (desk.hand, desk.model, desk.hand.controller)
      var panel: NSSavePanel?
      controller.onPanel = { panel = $0 }
      self.lastLook(desk)
      controller.chooseWhereToSave()
      let choices = try #require(controller.saveChoices)
      let window = try #require(panel)
      let place = desk.files.folder.appending(path: "Closed.pdf")
      #expect(!self.refuses(choices, window, place))
      choices.choice.password = "seven quiet harbours"
      choices.again = "seven quite harbours"
      #expect(window.delegate === choices && self.refuses(choices, window, place))
      #expect(choices.choice.password == "seven quiet harbours" && choices.again == "seven quite harbours")
      choices.choice.format = .png
      #expect(!self.refuses(choices, window, place), "pictures have none")
      choices.choice.format = .pdf
      choices.again = "seven quiet harbours"
      #expect(!self.refuses(choices, window, place))
      choices.choice.password = ""
      #expect(choices.again.isEmpty && !self.refuses(choices, window, place))
      controller.onAnswer?(.cancel)
      #expect(model.copyToSend != nil)
      hand.press(.escape)
    }
  }

  @Test("A full stop in a name is kept, whatever the copy is saved as")
  func fullStopsInNames() async throws {
    try await Desk.work(.agreement) { desk in
      let controller = desk.hand.controller
      var panel: NSSavePanel?
      controller.onPanel = { panel = $0 }
      self.lastLook(desk)
      controller.chooseWhereToSave()
      let (choices, window) = (try #require(controller.saveChoices), try #require(panel))
      window.nameFieldStringValue = "Lease v1.2.pdf"
      choices.choice.format = .png
      #expect(window.nameFieldStringValue == "Lease v1.2")
      choices.choice.format = .jpeg
      #expect(window.nameFieldStringValue == "Lease v1.2")
      choices.choice.format = .pdf
      #expect(window.nameFieldStringValue == "Lease v1.2.pdf")
      controller.onAnswer?(.cancel)
      let copy = try #require(desk.model.copyToSend)
      let place = desk.files.folder.appending(path: "Lease v1.2")
      desk.model.save(to: place, as: SaveChoice(format: .png))
      #expect(desk.hand.wait(20) { desk.model.message?.title.hasPrefix("Saved as “Lease v1.2” in “") == true })
      let files = try FileManager.default.contentsOfDirectory(atPath: place.path).sorted()
      #expect(files == (1...copy.pages.count).map { "Lease v1.2 \($0).png" })
    }
  }
}

extension WindowTests {
  @Test("Two names that differ only in capitals are one file, and the copy that was saved last stays")
  func sameNameInCapitals() async throws {
    try await twoCopies { first, second, folder in
      let (place, gate) = (folder.appending(path: "same.pdf"), DispatchSemaphore(value: 0))
      let last = try #require(second.model.copyToSend)
      first.model.waitForDisk = { gate.wait() }
      first.model.save(to: folder.appending(path: "Same.pdf"))
      first.settle(0.3)
      second.model.save(to: place)
      first.settle(0.5)
      #expect(second.model.isWriting)
      gate.signal()
      #expect(first.wait(20) { !first.model.isWriting && !second.model.isWriting })
      #expect(try Data(contentsOf: place) == last.data)
    }
  }

  @Test("A copy in the folder for finished PDFs isn't replaced by an older one that was on its way to its name")
  func folderAfterAChosenFile() async throws {
    try await twoCopies { first, second, folder in
      try Settled.finished.useNow(folder)
      let last = try #require(second.model.copyToSend)
      let place = folder.appending(path: Outbox.fileName(for: second.model.outgoingName(of: last).text))
      let gate = DispatchSemaphore(value: 0)
      first.model.waitForDisk = { gate.wait() }
      first.model.save(to: place)
      first.settle(0.3)
      second.model.saveInFolder()
      first.settle(0.5)
      #expect(second.model.isWriting)
      gate.signal()
      #expect(first.wait(20) { !first.model.isWriting && !second.model.isWriting })
      let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      #expect(files.count == 2 && files.contains { (try? Data(contentsOf: $0)) == last.data })
    }
  }

  @Test("A copy for a file elsewhere doesn't hold up the folder, nor does one for the folder hold up a chosen file")
  func onlyWhatHasToWaits() async throws {
    try await twoCopies { first, second, folder in
      try Settled.finished.useNow(folder)
      let gate = DispatchSemaphore(value: 0)
      defer { for _ in 0..<2 { gate.signal() } }
      first.model.waitForDisk = { gate.wait() }
      first.model.save(to: folder.deletingLastPathComponent().appending(path: "Elsewhere.pdf"))
      first.settle(0.3)
      second.model.saveInFolder()
      #expect(first.wait { !second.model.isWriting } && first.model.isWriting)
      gate.signal()
      #expect(first.wait { !first.model.isWriting })

      for hand in [first, second] {
        hand.command("s")
        #expect(hand.wait(20) { hand.model.copyToSend != nil })
      }
      first.model.saveInFolder()
      first.settle(0.3)
      second.model.save(to: folder.appending(path: "Chosen.pdf"))
      #expect(first.wait { !second.model.isWriting } && first.model.isWriting)
      gate.signal()
      #expect(first.wait { !first.model.isWriting })
    }
  }

  /// Two windows, each with a copy in its last look, and an empty folder.
  private func twoCopies(_ work: @escaping @MainActor (Hand, Hand, URL) throws -> Void) async throws {
    try await Shelf.work { shelf in
      let folder = shelf.files.folder.appending(path: "Finished")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let sitting = shelf.sit()
      let other = sitting.window()
      sitting.hand.open(shelf.files.agreement)
      other.open(shelf.files.statement)
      for hand in [sitting.hand, other] {
        hand.command("s")
        #expect(hand.wait(20) { hand.model.copyToSend != nil })
      }
      try work(sitting.hand, other, folder)
    }
  }
}
