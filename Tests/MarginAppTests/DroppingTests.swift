import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  @Test(
    "Files dropped on the paper go between the pages where the line is, and undo takes them back")
  func droppingOnPaper() async throws {
    try await Desk.work(.agreement) { desk in
      let before = desk.pages.map(\.id)
      let photo = try desk.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      // Near the foot of the first page.
      desk.hand.scroll(560)
      desk.hand.waitUntilSharp()
      let place = desk.hand.onPage(0, 300, 700)
      #expect(desk.hand.hold([desk.files.form, photo], over: place))
      let line = try #require(desk.desk.overlay.dropLine)
      let sheets = desk.desk.currentLayout.sheets
      #expect(line.minY > sheets[0].frame.maxY && line.maxY < sheets[1].frame.minY)
      #expect(line.minX == sheets[0].frame.minX && line.maxX == sheets[0].frame.maxX)
      #expect(desk.pages.count == 3, "nothing is added before they are let go")

      #expect(desk.hand.hold([desk.files.form, photo], over: place, drops: true))
      #expect(desk.hand.wait { desk.pages.count == 5 })
      #expect(desk.desk.overlay.dropLine == nil)
      #expect(desk.pages[1].source?.file.url.lastPathComponent == "New patient.pdf")
      #expect(desk.pages[2].picture != nil && desk.pages[3].id == before[1])
      desk.hand.settle(0.3)
      desk.hand.command("z")
      #expect(desk.pages.map(\.id) == before && !desk.model.packet.canUndo, "both in one step")
    }
  }

  @Test(
    "Over the margin they land level with the pointer, before the first page and after the last")
  func droppingOnMargin() async throws {
    try await Desk.work(.agreement) { desk in
      let top = desk.hand.onPage(0, 300, 60)
      #expect(desk.hand.hold([desk.files.form], over: CGPoint(x: 1150, y: top.y), drops: true))
      #expect(desk.hand.wait { desk.pages.count == 4 })
      #expect(desk.pages[0].source?.file.url.lastPathComponent == "New patient.pdf")
      desk.hand.settle(0.6)
      desk.hand.key(String(UnicodeScalar(NSEndFunctionKey).map(Character.init) ?? " "), code: 119)
      desk.hand.settle(0.6)
      #expect(desk.hand.hold([desk.files.invoice], over: CGPoint(x: 1150, y: 962), drops: true))
      #expect(desk.hand.wait { desk.pages.count == 5 })
      #expect(desk.pages[4].source?.file.url.lastPathComponent == "Invoice.pdf")
    }
  }

  @Test("Under a sheet nothing is taken, and held near the edge the desk scrolls")
  func droppingLimits() async throws {
    try await Desk.work(.agreement) { desk in
      let place = desk.hand.onPage(0, 300, 300)
      desk.model.askForPage()
      #expect(!desk.hand.hold([desk.files.form], over: place))
      desk.model.closeSheet()
      desk.hand.settle(0.4)
      #expect(desk.desk.overlay.dropLine == nil)
      let before = desk.desk.scrolledTo.y
      for _ in 0..<6 { desk.hand.hold([desk.files.form], over: CGPoint(x: 600, y: 992)) }
      #expect(desk.desk.scrolledTo.y > before)
    }
  }

  @Test("Something that has no file of its own is read from a copy, which is deleted afterwards")
  func droppingContents() async throws {
    try await Desk.work(.agreement) { desk in
      let board = NSPasteboard.withUniqueName()
      defer { board.releaseGlobally() }
      board.clearContents()
      board.setData(Papers.form(), forType: .pdf)
      var copies: [URL] = []
      #expect(DroppedFiles.read(board) { copies = $0 })
      let copy = try #require(copies.first)
      #expect(try Data(contentsOf: copy).count > 1_000)
      desk.model.insert(dropped: copies, at: 1)
      #expect(desk.hand.wait { desk.pages.count == 4 })
      #expect(desk.hand.wait { !FileManager.default.fileExists(atPath: copy.path) })
      #expect(!FileManager.default.fileExists(atPath: copy.deletingLastPathComponent().path))
      // A person's own file stays where it is.
      desk.model.insert(dropped: [desk.files.form], at: 1)
      #expect(desk.hand.wait { desk.pages.count == 5 })
      desk.hand.settle(0.2)
      #expect(FileManager.default.fileExists(atPath: desk.files.form.path))
      board.clearContents()
      board.setString("only words", forType: .string)
      #expect(!DroppedFiles.read(board) { _ in })
    }
  }

  // MARK: Going to a page

  @Test("Go to Page takes a number and Return")
  func goToPage() async throws {
    try await Desk.work(.agreement) { desk in
      desk.hand.command("g", .option)
      #expect(desk.model.sheet == .goToPage)
      desk.hand.settle(0.5)
      desk.hand.command("a")
      desk.hand.type("3")
      desk.hand.press(.enter)
      #expect(desk.hand.wait { desk.model.sheet == nil })
      #expect(desk.model.currentPage == desk.pages[2].id)
      desk.hand.command("g", .option)
      desk.hand.settle(0.5)
      desk.hand.press(.escape)
      #expect(desk.model.sheet == nil && desk.model.currentPage == desk.pages[2].id)
    }
    try await Desk.work(.form) { desk in
      #expect(!desk.hand.choose("Go to Page…"), "there is only one")
    }
  }

  // MARK: Help

  @Test("The help knows every key that the menu bar has, and the address is a web address")
  func help() async throws {
    try await Desk.work(.agreement) { desk in
      let menu = MainMenu.make(for: AppDelegate(engines: .standIns()))
      let groups = Guide.keys(in: menu)
      #expect(groups.map(\.name).contains("Pages") && groups.map(\.name).contains("Edit"))
      let keys = groups.flatMap(\.keys)
      let items = desk.hand.menuItems.filter { $0.writtenKey != nil && !$0.isHidden }
      // A menu would take this one away from whoever types, so only the help and the card say it.
      #expect(keys.contains(HelpKey("Magnifier", "`")))
      #expect(desk.hand.menuItems.allSatisfy { $0.keyEquivalent.isEmpty || !$0.keyEquivalentModifierMask.isEmpty })
      #expect(keys.count == items.count && Set(keys.map(\.key)).count == keys.count)
      #expect(keys.contains(HelpKey("Send a Copy", "⇧⌘S")) && keys.contains(HelpKey("Print", "⌘P")))
      #expect(
        keys.contains(HelpKey("Move Page Up", "⌥⌘↑")) && keys.contains(HelpKey("Highlight", "⇧⌘H")))
      #expect(
        keys.contains(HelpKey("Leave Out Page", "⌘⌫")) && keys.contains(HelpKey("Use Suggestion", "⌘↩")))
      #expect(keys.allSatisfy { key in !key.key.unicodeScalars.contains { $0.value >= 0xF700 } })
      let window = Guide.shared.makeHelp(for: menu)
      #expect(
        window.contentView?.frame.size == HelpView.size && window.styleMask.contains(.resizable) && !window.isVisible)
    }
    let plist = URL(filePath: #filePath).deletingLastPathComponent()
      .appending(path: "../../Resources/Info.plist")
    let facts = try PropertyListSerialization.propertyList(
      from: Data(contentsOf: plist), format: nil)
    let text = try #require((facts as? [String: Any])?["MarginProjectAddress"] as? String)
    let project = try #require(Guide.address(text))
    #expect(Guide.problems(of: project).absoluteString == text + "/issues/new/choose")
    #expect(Guide.security(of: project).absoluteString == text + "/security")
    #expect(Guide.versions(of: project).absoluteString == text + "/releases")
    #expect(Guide.day("2026-12-21", locale: Locale(identifier: "en_CA")) == "December 21, 2026")
    #expect(Guide.day(nil) == nil && Guide.day("soon") == nil)
    #expect(Guide.address("file:///etc/hosts") == nil && Guide.address("http://a.com") == nil)
  }
}
