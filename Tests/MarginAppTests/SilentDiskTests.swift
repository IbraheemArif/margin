import AppKit
import DeskKit
import Foundation
import PDFKit
import PrivateStore
import TestSupport
import Testing
import os

@testable import MarginApp
@testable import MarginCore
@testable import MarginUI

// A disk that says nothing for hours: a server that is gone, a file that is still in the cloud, a stick that is dying.

/// Files that nobody hears anything of until `answer`. Each is a pipe, and whoever opens one waits for the other end.
final class SilentFiles: Sendable {
  let urls: [URL]

  init(_ count: Int, in folder: URL) throws {
    urls = (1...count).map { folder.appending(path: "Silent \($0).pdf") }
    for url in urls { guard mkfifo(url.path, 0o600) == 0 else { throw POSIXError(.EIO) } }
  }

  /// Lets go of everybody who waits, and of whoever comes later. There is nothing in the files.
  func answer() {
    for url in urls {
      Thread.detachNewThread {
        // Whoever reads one opens it more than once, and hears that it is over each time the other end is closed.
        for _ in 0..<20 {
          let end = Darwin.open(url.path, O_RDWR | O_NONBLOCK)
          Thread.sleep(forTimeInterval: 0.05)
          close(end)
          Thread.sleep(forTimeInterval: 0.02)
        }
        unlink(url.path)
      }
    }
  }
}

/// Part of a disk that says nothing until `answer`, whatever is asked: not even which file lies there. A pipe can't do
/// that, because only its contents are missing.
///
/// Whoever asks on the main thread gets an answer all the same, or nothing would ever go on, and is written down.
final class SilentPlace: @unchecked Sendable {
  private static let all = OSAllocatedUnfairLock(initialState: [SilentPlace]())
  private let path: String
  private let condition = NSCondition()
  private var isSilent: Bool
  private var asked = 0
  private var main: [String] = []

  /// - Parameter isSilent: False if it answers at once, and only who asks is of interest.
  init(_ url: URL, isSilent: Bool = true) {
    (path, self.isSilent) = (url.path, isSilent)
    Self.all.withLock { $0.append(self) }
    SilentDisk.onAsk = { url in
      for place in Self.all.withLock({ $0 }) where place.has(url) { place.isAsked(url) }
    }
  }

  /// What was kept in the store has the longer one of the two names that macOS has for its temporary folder.
  private func has(_ url: URL) -> Bool { url.path.hasPrefix(path) || url.path.hasPrefix("/private" + path) }

  var count: Int { condition.withLock { asked } }
  /// What was asked on the main thread.
  var askedOnMain: [String] { condition.withLock { main } }

  func answer() {
    Self.all.withLock { $0.removeAll { $0 === self } }
    condition.withLock {
      isSilent = false
      condition.broadcast()
    }
  }

  private func isAsked(_ url: URL) {
    let isMain = Thread.isMainThread
    condition.withLock {
      asked += 1
      if isMain { return main.append(url.lastPathComponent) }
      while isSilent { condition.wait() }
    }
  }
}

/// If everything stood still no task could say so any more, and the tests would only end when somebody ends them.
/// Before that, it writes down how busy the Mac is and what each thread is doing.
func ending(after limit: Duration, saying words: String) -> DispatchWorkItem {
  let patience = DispatchWorkItem {
    var load = [0.0]
    getloadavg(&load, 1)
    let sample = Process()
    sample.executableURL = URL(filePath: "/usr/bin/sample")
    sample.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "1"]
    if (try? sample.run()) != nil { sample.waitUntilExit() }
    fatalError("\(words) \(Int(load[0])) wanted to work on \(ProcessInfo.processInfo.activeProcessorCount) cores.")
  }
  let seconds = Int(Pace.limit(limit).components.seconds)
  // A queue in a row has a thread of its own. Those that run side by side have none left once all of them wait.
  DispatchQueue(label: "Patience").asyncAfter(deadline: .now() + .seconds(seconds), execute: patience)
  return patience
}

/// More files than there are threads that tasks run on.
private let many = ProcessInfo.processInfo.activeProcessorCount + 2

@Suite("A disk that doesn't answer")
struct SilentDiskTests {
  @Test("More silent files than the Mac has cores are opened, added and compared, and tasks go on meanwhile")
  func tasksGoOn() async throws {
    let folder = URL.temporaryDirectory.appending(path: "silent-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let files = try SilentFiles(many, in: folder)
    // The other tests of this run use the same threads, and on a busy Mac they had all of them for more than a minute.
    let patience = ending(after: .seconds(240), saying: "Files on a silent disk held every thread for four minutes.")
    defer { patience.cancel() }
    let engines = await Engines.standIns(Keeper())
    let opening = files.urls.map { url in Task { try await OpenedDocument.open(url, engines: engines) } }
    let adding = files.urls.map { url in Task { try await AddedFile(reading: url) } }
    try await Task.sleep(for: .milliseconds(500))
    // Each of these needs a thread for a moment, as a save does. macOS counts them for each priority by itself, and what
    // somebody waits for has this one.
    for number in 1...20 {
      #expect(await Task.detached(priority: .userInitiated) { number * 2 }.value == number * 2)
    }
    files.answer()
    for task in opening { await #expect(throws: (any Error).self) { try await task.value } }
    for task in adding { await #expect(throws: (any Error).self) { try await task.value } }
  }

  @Test("Pages that are dragged to a silent disk, and documents that are split onto one, hold no thread and no copy")
  @MainActor func writingHoldsNothing() async throws {
    let folder = URL.temporaryDirectory.appending(path: "silent-\(UUID().uuidString)")
    let server = folder.appending(path: "Server")
    try FileManager.default.createDirectory(at: server, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let patience = ending(after: .seconds(120), saying: "Writing to a silent disk held everything for two minutes.")
    defer { patience.cancel() }
    let place = SilentPlace(server)
    defer { place.answer() }
    let desk = try CoverDesk("The first page", "The second page")
    let order = desk.model.order(for: desk.page(0))
    let dragging = (1...many).map { number in
      Task { await PagePromise.write(order, to: server.appending(path: "Page \(number).pdf")) }
    }
    // One more than there are threads for copies.
    var others: [CoverDesk] = []
    for number in 1...4 {
      let other = try CoverDesk("The first page", "The second page")
      other.model.split(.every(1), to: server.appending(path: "Parts \(number)"))
      others.append(other)
    }
    try await desk.until("everybody waits") { place.count == many + 4 }
    #expect(await Task.detached(priority: .userInitiated) { 1 }.value == 1)
    #expect(try await CheckedCopy.apart { 2 } == 2)
    #expect(others.allSatisfy { $0.model.isWriting && !$0.model.isSaid("splitDone") })
    place.answer()
    for task in dragging { guard case .written = await task.value else { throw CocoaError(.fileWriteUnknown) } }
    for (number, other) in others.enumerated() {
      try await other.until("its files") { !other.model.isWriting }
      let names = try FileManager.default.contentsOfDirectory(
        atPath: server.appending(path: "Parts \(number + 1)").path)
      #expect(names.count == 2 && names.allSatisfy { $0.hasSuffix(".pdf") }, "\(names)")
      await other.close()
    }
    await desk.close()
  }

  @Test("Whoever listens which disks are asked hears every question, however many there are")
  func hearsEveryQuestion() async throws {
    let url = URL.temporaryDirectory.appending(path: "asked-\(UUID().uuidString)")
    let place = SilentPlace(url, isSilent: false)
    defer { place.answer() }
    // Each one used to make the way to the listener a little longer, until there was no room left to go it.
    try await DiskThreads.run { for _ in 0..<50_000 { SilentDisk.isAsked(url) } }
    #expect(place.count == 50_000)
  }

  @Test("More works at once than there are places once some take long, and each still gets its turn")
  func placesAreGivenUp() async throws {
    // As in the app, only that nobody here waits five seconds.
    let threads = DiskThreads.taking(Places(atOnce: 2, patience: .milliseconds(200)))
    let gate = DispatchSemaphore(value: 0)
    let silent = (1...5).map { number in
      Task {
        try await threads.run { _ in
          gate.wait()
          return number
        }
      }
    }
    #expect(try await threads.run { _ in "read" } == "read")
    for _ in silent { gate.signal() }
    for (index, task) in silent.enumerated() { #expect(try await task.value == index + 1) }
  }
}

extension WindowTests {
  @Test("While many files say nothing, another document is still saved, a good one opens, and the app quits")
  func silentFilesHoldNothing() async throws {
    let patience = ending(after: .seconds(90), saying: "The app stood still because of files on a silent disk.")
    defer { patience.cancel() }
    try await Shelf.work { shelf in
      let silent = try SilentFiles(many, in: shelf.files.folder)
      defer { silent.answer() }
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.windows.open(silent.urls)
      first.hand.settle(0.5)
      #expect(first.windows.all.count == many + 1)
      let box = first.drawBox()
      #expect(first.waitUntilKept(), "the work on the other document is safe")
      first.windows.open([shelf.files.form])
      #expect(first.hand.wait(20) { first.windows.all.contains { $0.model?.name == "New patient" } })
      #expect(first.quit())

      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.boxes() == [box])
    }
  }
}

extension WindowTests {
  @MainActor private func lastLook(_ hand: Hand) {
    hand.command("s")
    #expect(hand.wait(20) { hand.model.copyToSend != nil })
  }

  @Test("Nothing asks a disk on the main thread: not opening, looking, saving, going back, nor the menu under Saved")
  func mainThreadAsksNoDisk() async throws {
    try await Shelf.work { shelf in
      let folder = shelf.files.folder
      let disk = SilentPlace(folder, isSilent: false)
      defer { disk.answer() }
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      windows.open([shelf.files.agreement], asks: false)
      #expect(hand.wait { hand.controller.model != nil })
      // Another one, and the first once more by way of a link.
      windows.open([shelf.files.form], asks: false)
      let link = folder.appending(path: "Link.pdf")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: shelf.files.agreement)
      windows.open([link], asks: false)
      #expect(hand.wait { windows.all.count == 2 && windows.all.allSatisfy { $0.model != nil } })
      hand.model.insert([shelf.files.invoice], at: 1)
      #expect(hand.wait { hand.model.packet.sources.count == 2 })
      hand.model.compare(with: shelf.files.statement)
      #expect(hand.wait(20) { hand.model.packet.everyOriginal.count == 3 })
      let pages = hand.model.original.pages.count
      hand.model.revert()
      #expect(hand.wait { hand.model.packet.pages.count == pages })

      self.lastLook(hand)
      hand.save(to: folder.appending(path: "Out.pdf"))
      #expect(PDFDocument(url: folder.appending(path: "Out.pdf")) != nil)
      self.lastLook(hand)
      hand.save(to: shelf.files.form)
      #expect(hand.model.lookProblem?.detail == Problem.wouldReplaceSource.localizedDescription)
      hand.model.save(inNew: folder.appending(path: "Finished"))
      #expect(hand.wait { !hand.model.isWriting })
      var shown: [MenuAnchor.Item] = []
      MenuAnchor.onShow = { shown = $0 }
      defer { MenuAnchor.onShow = nil }
      sitting.drawBox()
      #expect(sitting.waitUntilKept() && hand.press("Your work") && hand.wait { !shown.isEmpty })
      windows.open([folder.appending(path: "Nothing.pdf")])
      #expect(hand.wait { windows.front?.state.shown != nil })
      #expect(sitting.quit())
      #expect(disk.count > 10 && disk.askedOnMain.isEmpty, "\(disk.askedOnMain) of \(disk.count)")
    }
  }

  @Test("A file on a silent disk opens one window that says so, however often it is asked for, and also by a link")
  func silentFileHasOneWindow() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(shelf.files.agreement)
      let link = shelf.files.folder.appending(path: "Link.pdf")
      try FileManager.default.createSymbolicLink(at: link, withDestinationURL: shelf.files.form)
      let disk = [SilentPlace(shelf.files.form), SilentPlace(link)]
      defer { for part in disk { part.answer() } }
      windows.open([shelf.files.form])
      windows.open([shelf.files.form])
      #expect(windows.all.count == 2)
      windows.open([link])
      #expect(windows.all.count == 3)
      let opening = try #require(windows.all.last)
      #expect(hand.wait(2) { opening.window?.isVisible == true }, "nobody waits for the disk to see it")
      #expect(opening.state.phase == .opening("Link"))
      hand.settle(0.3)
      #expect(sitting.drawBox() == hand.boxes().last && sitting.waitUntilKept())

      for part in disk { part.answer() }
      #expect(hand.wait { windows.all.count == 2 && windows.all[1].model != nil }, "the link is the same file")
      hand.settle(0.3)
      #expect(windows.all.count == 2 && hand.boxes().count == 1)
      #expect(windows.all.allSatisfy { $0.state.shown == nil })
    }
  }

  @Test(
    "A document that is open already comes forward once its disk answers, or opens as it is by then",
    arguments: [false, true])
  func openDocumentAskedForLate(isReplaced: Bool) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(file)
      let disk = SilentPlace(file)
      defer { disk.answer() }
      windows.open([file])
      hand.settle(0.5)
      #expect(windows.all.count == 2, "nobody knows yet whether it is the same")
      // Between the question and the answer another app puts a new version there.
      if isReplaced { try Papers.report(5).write(to: file, options: .atomic) }
      disk.answer()
      #expect(hand.wait { windows.all.count == (isReplaced ? 2 : 1) && windows.all.last?.model != nil })
      hand.settle(0.3)
      #expect(windows.all.map { $0.model?.packet.pages.count } == (isReplaced ? [3, 5] : [3]))
      #expect(windows.front === (isReplaced ? windows.all.last : hand.controller))
    }
  }

  @Test("Windows come to the front in the order in which their files were asked for, however quick the disks are")
  func windowsComeInOrder() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(shelf.files.agreement)
      let disk = SilentPlace(shelf.files.form)
      defer { disk.answer() }
      windows.open([shelf.files.form, shelf.files.invoice, shelf.files.agreement])
      #expect(
        hand.wait { windows.front === hand.controller && windows.all.allSatisfy { $0.window?.isVisible == true } })
      let order = NSApplication.shared.orderedWindows.compactMap { window in
        windows.all.first { $0.window === window }?.file?.lastPathComponent
      }
      #expect(order == [shelf.files.agreement, shelf.files.invoice, shelf.files.form].map(\.lastPathComponent))
    }
  }

  @Test("A copy on its way to a silent disk is never called saved, and others are saved meanwhile")
  func silentGoal() async throws {
    try await Shelf.work { shelf in
      let folder = shelf.files.folder
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      let place = folder.appending(path: "Slow.pdf")
      let disk = SilentPlace(place)
      defer { disk.answer() }
      self.lastLook(hand)
      hand.model.save(to: place)
      hand.settle(0.5)
      #expect(hand.model.isSaving && hand.model.message == nil)
      let other = sitting.window()
      #expect(other.open(shelf.files.statement))
      self.lastLook(other)
      let good = folder.appending(path: "Good.pdf")
      other.save(to: good)
      // It says where the copy went, by the name that the Mac shows for the folder.
      let shown = FileManager.default.displayName(atPath: folder.path)
      #expect(other.model.message?.title == "Saved as “Good” in “\(shown)”." && PDFDocument(url: good) != nil)
      #expect(other.model.message?.action == "Show in Finder")
      sitting.drawBox()
      #expect(sitting.waitUntilKept())

      // Quitting asks about the file after a while, and goes on if somebody says so.
      var asked: [String] = []
      var agrees = false
      Asking.answer = {
        asked.append($0.title)
        return agrees
      }
      defer { Asking.answer = nil }
      @MainActor func quit() -> Bool? {
        var answer: Bool?
        Task { answer = await sitting.app.prepareToQuit(within: .milliseconds(500)) }
        hand.wait(20) { answer != nil }
        return answer
      }
      #expect(quit() == false && asked == [Words.current.keeping.quitWhileWriting.title])
      #expect(!FileManager.default.fileExists(atPath: place.path))
      disk.answer()
      #expect(hand.wait(20) { !hand.model.isWriting } && PDFDocument(url: place) != nil)
      agrees = true
      let gone = SilentPlace(folder.appending(path: "Never.pdf"))
      defer { gone.answer() }
      self.lastLook(hand)
      hand.model.save(to: folder.appending(path: "Never.pdf"))
      #expect(quit() == true && asked.count == 2)
    }
  }

  @Test("A copy goes to a good disk although the original's disk says nothing, and is still refused over the original")
  func silentOriginal() async throws {
    try await Shelf.work { shelf in
      let folder = shelf.files.folder
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      let hard = folder.appending(path: "Another name.pdf")
      try FileManager.default.linkItem(at: shelf.files.agreement, to: hard)
      let disk = SilentPlace(shelf.files.agreement)
      defer { disk.answer() }
      for name in ["One.pdf", "Two.pdf"] {
        self.lastLook(hand)
        let start = Date()
        hand.save(to: folder.appending(path: name))
        #expect(PDFDocument(url: folder.appending(path: name)) != nil)
        // It is waited for once, and not again with every copy.
        if name == "Two.pdf" { #expect(Date().timeIntervalSince(start) < 2.5) }
      }
      self.lastLook(hand)
      let before = try Data(contentsOf: hard)
      hand.save(to: hard)
      #expect(hand.model.lookProblem?.detail == Problem.wouldReplaceSource.localizedDescription)
      #expect(try Data(contentsOf: hard) == before)
    }
  }

  @Test("A file that somebody opens while a copy is on its way to it isn't written over")
  func openedBetweenQuestionAndAnswer() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let (hand, windows) = (sitting.hand, sitting.windows)
      hand.open(shelf.files.agreement)
      let place = shelf.files.statement
      let before = try Data(contentsOf: place)
      self.lastLook(hand)
      let disk = SilentPlace(place)
      defer { disk.answer() }
      hand.model.save(to: place)
      #expect(hand.wait { disk.count == 1 }, "it was asked before anybody opened it")
      windows.open([place])
      hand.settle(0.4)
      disk.answer()
      #expect(hand.wait { !hand.model.isWriting && windows.all.last?.model?.url == place })
      #expect(hand.model.lookProblem?.detail == Problem.wouldReplaceSource.localizedDescription)
      #expect(try Data(contentsOf: place) == before)
    }
  }

  @Test("Of two copies that go into the same file the one that was saved last stays, whichever disk or window it is")
  func lastCopyStays() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      let hand = sitting.hand
      hand.open(shelf.files.agreement)
      let other = sitting.window()
      other.open(shelf.files.statement)
      let place = shelf.files.folder.appending(path: "Same.pdf")
      self.lastLook(hand)
      self.lastLook(other)
      let gate = DispatchSemaphore(value: 0)
      hand.model.waitForDisk = { gate.wait() }
      hand.model.save(to: place)
      hand.settle(0.2)
      let last = try #require(other.model.copyToSend)
      other.model.save(to: place)
      hand.settle(0.5)
      #expect(!FileManager.default.fileExists(atPath: place.path) && other.model.isSaving)
      gate.signal()
      #expect(hand.wait(20) { !hand.model.isWriting && !other.model.isWriting })
      #expect(try Data(contentsOf: place) == last.data)
    }
  }

  @Test("A folder that answers late takes the copy it was made for, and changes nothing that was chosen since")
  func lateFolder() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = desk.files.folder.appending(path: "Server")
      let disk = SilentPlace(folder)
      defer { disk.answer() }
      self.lastLook(hand)
      model.save(inNew: folder)
      hand.settle(0.3)
      #expect(model.isSaving && Settled.finished.place == .notAsked)
      Settled.finished.chooseEachTime()
      hand.press(.escape)
      disk.answer()
      #expect(hand.wait { !model.isWriting && model.message?.title == "Saved in the folder “Server”." })
      #expect(Settled.finished.place == .eachTime)
      let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      #expect(names == ["\(model.name).pdf"])
    }
  }

  @Test("The menu under Saved opens while the original's disk says nothing, and doesn't claim that it is unchanged")
  func menuWithSilentOriginal() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.agreement)
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      let disk = SilentPlace(shelf.files.agreement)
      defer { disk.answer() }
      var shown: [[String]] = []
      MenuAnchor.onShow = { items in
        shown.append(items.compactMap { if case .choice(let title, _, _) = $0 { title } else { nil } })
      }
      defer { MenuAnchor.onShow = nil }
      #expect(sitting.hand.press("Your work") && sitting.hand.wait(3) { !shown.isEmpty })
      #expect(shown.first?.contains("Show Original in Finder") == false)
      #expect(shown.first?.contains("Forget This Document…") == true)
      sitting.hand.settle(0.3)
      #expect(shown.count == 1)
    }
  }

  /// The first form was filed away under another name, and belongs to somebody of its own. Only its disk could say so.
  @Test("Forgetting newer work leaves the older one alone if its disk can't say that its file was moved")
  func forgettingDoesNotGuess() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.drawBox()
      #expect(first.waitUntilKept() && first.quit())
      try FileManager.default.moveItem(at: file, to: shelf.files.folder.appending(path: "Filed.pdf"))
      try Papers.report(5).write(to: file)

      let second = shelf.sit()
      second.hand.open(file)
      let older = try #require(second.model.question?.works.first?.id)
      second.model.endQuestion(.action)
      #expect(second.hand.wait { second.hand.boxes().count == 1 } && second.waitUntilKept())
      let newer = try #require(second.model.saver.document)
      #expect(newer != older)
      let disk = SilentPlace(file)
      defer { disk.answer() }
      // The number in the question is how many go besides this one.
      #expect(try second.ask { try await $0.family(of: newer).map(\.id) } == [newer])
      #expect(disk.count > 0, "it was asked")
      var isDone = false
      Task {
        try await second.windows.forget(newer)
        isDone = true
      }
      #expect(second.hand.wait(20) { isDone })
      #expect(try second.ask { try await $0.documents().map(\.id) } == [older])
      #expect(second.windows.recents.documents.map(\.id) == [older], "and it can be forgotten by itself")
    }
  }

  enum Way: CaseIterable, Sendable { case file, folder, newFolder }

  @Test(
    "The last look says that it saves only if that takes a while, and then until the copy is there",
    arguments: Way.allCases)
  func savingIsSaidOnlyIfSlow(_ way: Way) async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let folder = desk.files.folder.appending(path: "Finished")
      if way == .folder { try Settled.finished.useNow(folder) }
      @MainActor func save(_ number: Int) {
        switch way {
        case .file: model.save(to: desk.files.folder.appending(path: "Out \(number).pdf"))
        case .folder: model.saveInFolder()
        case .newFolder: model.save(inNew: folder)
        }
      }
      // What the sheet says from the press until the copy is there. How it looks then has a test of its own.
      @MainActor func watch(_ goesOn: @escaping (_ seconds: Double) -> Void = { _ in }) -> [Bool] {
        var said: [Bool] = []
        let start = Date()
        #expect(model.isSaving, "it can't be pressed twice")
        let isOver = hand.wait(20) {
          goesOn(Date().timeIntervalSince(start))
          if model.isSaving {
            if said.last != model.saysSaving { said.append(model.saysSaving) }
          }
          return !model.isWriting
        }
        #expect(isOver)
        return said
      }
      self.lastLook(hand)
      save(1)
      #expect(watch() == [false], "nobody could have read it")
      #expect(hand.wait { model.sheet == nil } && !model.saysSaving)

      // The folder and the file in it are two things for the disk, and one for the person.
      self.lastLook(hand)
      let disk = SilentPlace(way == .newFolder ? folder : desk.files.folder.appending(path: "Out 2.pdf"))
      let gate = DispatchSemaphore(value: 0)
      model.waitForDisk = { gate.wait() }
      save(2)
      let said = watch { seconds in
        if seconds > 0.8 { disk.answer() }
        if seconds > 1.4 { gate.signal() }
      }
      #expect(said == [false, true] && !model.saysSaving)
      #expect(hand.wait { model.sheet == nil })
    }
  }
}
