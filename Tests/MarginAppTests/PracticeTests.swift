import AppKit
import DeskKit
import MarginCore
import MarginUI
import PrivateStore
import SwiftUI
import Testing

@testable import MarginApp

// The made-up form that the app draws itself, for whoever has nothing harmless to try it on.

@Suite("The practice form")
struct PracticeFormTests {
  private func page() throws -> Page {
    let data = try PracticePage.pdf(Words.current.practice)
    return Packet(try SourceFile(contents: data, from: URL(filePath: "/nowhere/Practice form.pdf"))).pages[0]
  }

  @Test("Its blanks are found like those of any form, with their names and what they ask for")
  func blanks() async throws {
    let page = try page()
    #expect(page.size == CGSize(width: 612, height: 792))
    let found = try await FormFinder().read(page, isAsked: false)
    #expect(found.isClearlyForm)
    let asked = found.blanks.map { "\($0.name), \($0.kind.rawValue), \($0.detail?.rawValue ?? "-")" }
    func blank(_ name: String, _ kind: FormBlank.Kind, _ detail: DetailKind? = nil) -> String {
      "\(name), \(kind.rawValue), \(detail?.rawValue ?? "-")"
    }
    #expect(
      asked == [
        blank("Your name", .line, .name), blank("Phone", .line, .phone), blank("Address", .line, .address),
        blank("City", .line, .city), blank("Postcode", .comb, .postcode), blank("Email", .line, .email),
        blank("Born (day, month, year)", .comb, .birthDate), blank("Yes", .tick), blank("No", .tick),
        blank("What do you like to read?", .block), blank("Your signature", .signature), blank("Date", .line),
      ])
    #expect(found.blanks.filter { $0.kind == .comb }.map(\.cells.count) == [6, 8])
    #expect(found.blanks.last?.date != nil)
    let ticks = found.blanks.filter { $0.kind == .tick }
    #expect(ticks.allSatisfy { $0.choice?.name == "May we write to you?" })
    #expect(Set(ticks.map(\.choice?.id)).count == 1)
  }

  @Test("The number in its panel is found as private, and nothing else is")
  func privateNumber() async throws {
    let found = try await PrivateFinder.details(in: [page()], with: PDFKitReader()).filter(\.beginsOn)
    #expect(found.map(\.kind) == [.number] && found.map(\.text) == ["4071 5520 8836"], "\(found)")
  }

  @Test("It is written once, and what is there already is left as it is")
  func writtenOnce() throws {
    let folder = URL.temporaryDirectory.appending(path: "practice-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let form = PracticeForm(in: folder.appending(path: "Practice"))
    try form.delete()
    try form.writeIfMissing()
    #expect(try Data(contentsOf: form.file).starts(with: Data("%PDF".utf8)))
    let mine = Data("mine".utf8)
    try mine.write(to: form.file)
    try form.writeIfMissing()
    #expect(try Data(contentsOf: form.file) == mine)
    try form.delete()
    #expect(!FileManager.default.fileExists(atPath: form.file.path))
  }
}

extension Sitting {
  fileprivate var practice: URL { app.engines.practice.file }

  /// As the menu bar does it.
  fileprivate func choosePracticeForm() throws {
    let menu = MainMenu.make(for: app)
    let help = try #require(menu.items.last?.submenu)
    let titles = help.items.map(\.title)
    let words = Words.current.menus
    let place = try #require(titles.firstIndex(of: words.practice))
    // Then what leads out of the app.
    #expect(titles[(place + 1)...].filter { !$0.isEmpty } == [words.newer, words.report, words.reportSecurity])
    let item = help.items[place]
    let (target, action) = (try #require(item.target as? NSObject), try #require(item.action))
    #expect(target === app && item.keyEquivalent.isEmpty)
    _ = target.perform(action, with: item)
  }
}

extension WindowTests {
  private var line: String { Words.current.empty.practice }

  @Test("The empty window offers the form while nothing was opened before, and one press opens it")
  func practiceLine() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      #expect(!FileManager.default.fileExists(atPath: first.practice.path), "nobody has asked for it")
      #expect(first.hand.wait { first.hand.frame(of: self.line) != nil })
      // A hand that is a little too high still means it.
      let place = try #require(first.hand.frame(of: self.line))
      first.hand.settle(0.4)
      first.hand.click(CGPoint(x: place.midX, y: place.midY - 13))
      try #require(first.hand.wait { first.hand.controller.model != nil })
      #expect(first.windows.all.count == 1 && first.model.name == "Practice form")
      first.hand.waitUntilSharp()
      let box = first.drawBox()
      first.waitUntilKept()
      let bytes = try Data(contentsOf: first.practice)

      // Asked for again, the window that has it comes forward.
      let other = first.window()
      other.settle(0.2)
      try first.choosePracticeForm()
      other.settle(0.3)
      #expect(first.windows.all.count == 2 && other.controller.isFree)
      #expect(other.wait { first.state.recents.map(\.name) == ["Practice form"] })
      other.settle(0.2)
      #expect(other.frame(of: self.line) == nil, "there is something else to open now")
      #expect(first.quit())

      let second = shelf.sit()
      #expect(!second.hand.wait(0.4) { second.hand.frame(of: self.line) != nil }, "not even for a moment")
      try second.choosePracticeForm()
      #expect(second.hand.wait { second.hand.controller.model != nil && second.hand.boxes() == [box] })
      #expect(second.windows.all.count == 1)
      #expect(try Data(contentsOf: second.practice) == bytes)
      // The store doesn't know the file, and has nothing to say about it.
      #expect(second.said.isEmpty, "\(second.said)")
    }
  }

  @Test("With a document in front the form opens in a window of its own")
  func practiceBesideADocument() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      sitting.hand.open(shelf.files.statement)
      try sitting.choosePracticeForm()
      #expect(sitting.hand.wait { sitting.windows.all.count == 2 && sitting.windows.all[1].model != nil })
      #expect(sitting.windows.all[1].shows(sitting.practice))
      #expect(sitting.model.name == "Statement")
    }
  }

  @Test("The offer lies inside the window, is high enough to hit, and moves nothing", arguments: [1, 1.45])
  func practiceLineInSmallWindow(textScale: CGFloat) async throws {
    let recent = RecentDocument(id: "1", name: "Statement", status: "Sent", image: nil)
    try await Desk.onRunLoop {
      for size in [CGSize(width: 900, height: 548), CGSize(width: 1440, height: 848)] {
        @MainActor func window(_ recents: [RecentDocument]) -> NSWindow {
          let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
          window.isReleasedWhenClosed = false
          window.contentView = NSHostingView(
            rootView: EmptyWindow(
              recents: recents, accepts: [], onOpen: {}, onPractice: {}, onOpenRecent: { _ in },
              onDrop: { _ in false }
            ).environment(\.themeOverride, Theme(textScale: textScale)))
          Hand.putOutOfSight(window, size: size)
          window.orderBack(nil)
          window.contentView?.layoutSubtreeIfNeeded()
          RunLoop.main.run(until: Date().addingTimeInterval(0.3))
          return window
        }
        let (bare, used) = (window([]), window([recent]))
        defer {
          bare.close()
          used.close()
        }
        let line = try #require(Hand.frame(of: self.line, in: bare))
        let open = Words.current.empty.open
        let button = try #require(Hand.frame(of: open, in: bare))
        #expect(CGRect(origin: .zero, size: size).insetBy(dx: 20, dy: 20).contains(line), "\(line)")
        #expect(line.height >= 28 && line.minX > size.width / 2 && button.maxX < size.width / 2)
        #expect(Hand.frame(of: open, in: used) == button)
        // Beside a few documents it is a quiet word under them.
        let quiet = try #require(Hand.frame(of: self.line, in: used))
        #expect(quiet.minX > size.width / 2 && quiet.minY > 150 && quiet.height >= 28)
      }
    }
  }

  @Test("If the form can't be written, the window says so, and it can be asked for again")
  func practiceCannotBeWritten() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let place = files.folder.appending(path: "Closed")
      try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
      func permit(_ rights: Int) throws {
        try FileManager.default.setAttributes([.posixPermissions: rights], ofItemAtPath: place.path)
      }
      try permit(0o500)
      defer { try? permit(0o700) }
      var engines = Engines.samples()
      engines.practice = PracticeForm(in: place.appending(path: "Practice"))
      let windows = Windows(engines: engines, person: Person(engines.keeper))
      let hand = Hand(windows)
      defer { hand.close() }
      // As when the app is started.
      Task { await windows.recents.update() }
      #expect(hand.wait { hand.frame(of: self.line) != nil })
      #expect(hand.press(self.line))
      let state = hand.controller.state
      #expect(hand.wait { state.shown?.title == "“Practice form” can’t be opened." })
      #expect(state.shown?.detail?.isEmpty == false && hand.controller.isFree)
      #expect(hand.press(self.line))
      #expect(state.messages.all.count == 1)
      try permit(0o700)
      #expect(hand.press(self.line))
      #expect(hand.wait { hand.controller.model != nil })
      #expect(state.messages.all.isEmpty)
    }
  }

  @Test("Forgetting everything deletes the form with the work on it, but not under someone who only reads it")
  func forgettingThePracticeForm() async throws {
    try await Shelf.work { shelf in
      let sitting = shelf.sit()
      @MainActor func isThere() -> Bool { FileManager.default.fileExists(atPath: sitting.practice.path) }
      @MainActor func forget() -> (any Error)? { sitting.finish { try await sitting.windows.forgetEverything() } }
      try sitting.choosePracticeForm()
      #expect(sitting.hand.wait { sitting.hand.controller.model != nil })
      sitting.hand.waitUntilSharp()
      sitting.drawBox()
      sitting.waitUntilKept()
      // What can't be forgotten stays with its file.
      shelf.writes.fail(with: .readOnly)
      #expect(forget() != nil && isThere() && sitting.hand.controller.model != nil)
      shelf.writes.fail(with: nil)
      #expect(forget() == nil)
      #expect(!isThere() && sitting.hand.controller.model == nil)
      #expect(sitting.hand.frame(of: self.line) != nil)

      // While it is asked whose work there is, nothing is kept of what is open, and so it stays.
      try sitting.app.engines.practice.writeIfMissing()
      let copy = try shelf.copy(sitting.practice, to: "Copy.pdf")
      sitting.hand.open(copy)
      sitting.drawBox()
      sitting.waitUntilKept()
      let other = sitting.window()
      other.open(sitting.practice)
      #expect(other.wait { other.controller.model?.question != nil })
      #expect(forget() == nil)
      #expect(isThere() && other.controller.model != nil && sitting.hand.controller.model == nil)
      other.close()

      // If it can't be deleted, that is said.
      sitting.hand.close()
      sitting.hand.wait { sitting.windows.all.isEmpty }
      try sitting.app.engines.practice.writeIfMissing()
      let folder = sitting.practice.deletingLastPathComponent().path
      try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
      defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
      var problem: (any Error)?
      var isOver = false
      Task {
        do { try await sitting.windows.forgetEverything() } catch { problem = error }
        isOver = true
      }
      while !isOver { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
      guard case .partlyForgotten(.diskFailed, goesOn: false) = problem as? StoreProblem else {
        Issue.record("\(String(describing: problem))")
        return
      }
    }
  }
}
