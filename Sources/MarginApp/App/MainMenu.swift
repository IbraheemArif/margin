import AppKit
import MarginCore
import MarginUI

/// The menu bar. Everything the app can do is in it, with the keys the Mac uses for it.
@MainActor
public enum MainMenu {
  public static func make(for delegate: AppDelegate) -> NSMenu {
    let menu = NSMenu()
    menu.add(appMenu(delegate))
    menu.add(fileMenu(delegate))
    menu.add(editMenu())
    menu.add(viewMenu())
    menu.add(toolsMenu())
    menu.add(pagesMenu())
    let window = windowMenu()
    menu.add(window)
    NSApplication.shared.windowsMenu = window
    let help = helpMenu(delegate)
    menu.add(help)
    NSApplication.shared.helpMenu = help
    return menu
  }

  private static var words: Words.Menus { Words.current.menus }
  /// In a menu every word begins with a capital, also the names that the toolbar writes like any other words.
  private static func title(_ name: String) -> String { name.capitalized(with: .current) }

  private static var name: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "margin."
  }

  private static func appMenu(_ delegate: AppDelegate) -> NSMenu {
    let menu = NSMenu(title: name)
    menu.item(Words.current.about.title(name), #selector(Guide.showAbout(_:))).target =
      Guide.shared
    menu.addItem(.separator())
    menu.item("Settings…", #selector(AppDelegate.showSettings(_:)), ",").target = delegate
    menu.addItem(.separator())
    let services = NSMenu(title: "Services")
    menu.item("Services", nil).submenu = services
    NSApplication.shared.servicesMenu = services
    menu.addItem(.separator())
    menu.item("Hide \(name)", #selector(NSApplication.hide(_:)), "h")
    menu.item(
      "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
    menu.item("Show All", #selector(NSApplication.unhideAllApplications(_:)))
    menu.addItem(.separator())
    menu.item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q")
    return menu
  }

  private static func fileMenu(_ delegate: AppDelegate) -> NSMenu {
    let menu = NSMenu(title: "File")
    menu.item("New Window", #selector(AppDelegate.newWindow(_:)), "n").target = delegate
    menu.item("Open…", #selector(AppDelegate.openFile(_:)), "o").target = delegate
    let recent = NSMenu(title: "Open Recent")
    recent.delegate = delegate
    menu.item("Open Recent", nil).submenu = recent
    menu.item(
      words.insertPages, #selector(DocumentWindowController.insertPages(_:)), "i", [.command, .shift])
    menu.item(Words.current.menus.join, #selector(DocumentWindowController.joinFiles(_:)), "j", [.command, .shift])
    menu.item(Words.current.comparing.compare, #selector(DocumentWindowController.compareFile(_:)))
    menu.item(Words.current.splitting.split, #selector(DocumentWindowController.splitFile(_:)))
    menu.addItem(.separator())
    menu.item("Close", #selector(NSWindow.performClose(_:)), "w")
    // There is nothing to save: work is saved by itself. What people want from this key is a file.
    menu.item("Save a Copy…", #selector(DocumentWindowController.saveCopy(_:)), "s")
    menu.item(
      "Send a Copy…", #selector(DocumentWindowController.sendCopy(_:)), "s", [.command, .shift])
    menu.item(words.print, #selector(DocumentWindowController.printDocument(_:)), "p")
    menu.addItem(.separator())
    // Where the Mac has it.
    let revert = NSMenu(title: Words.current.reverting.revertTo)
    revert.item(Words.current.reverting.original, #selector(DocumentWindowController.revertToOriginal(_:)))
    menu.item(revert.title, nil).submenu = revert
    let earlier = NSMenu(title: Words.current.standing.earlier)
    earlier.delegate = delegate
    menu.item(earlier.title, nil).submenu = earlier
    menu.item(Words.current.standing.forget, #selector(DocumentWindowController.forgetDocument(_:)))
    return menu
  }

  private static func editMenu() -> NSMenu {
    let menu = NSMenu(title: "Edit")
    menu.item("Undo", #selector(DocumentWindow.undo(_:)), "z")
    menu.item("Redo", #selector(DocumentWindow.redo(_:)), "z", [.command, .shift])
    menu.addItem(.separator())
    menu.item("Cut", #selector(NSText.cut(_:)), "x")
    menu.item("Copy", #selector(NSText.copy(_:)), "c")
    menu.item(
      Words.current.splitting.copyTable, #selector(DocumentWindowController.copyAsTable(_:)), "c", [.command, .option])
    menu.item("Paste", #selector(NSText.paste(_:)), "v")
    menu.item("Duplicate", #selector(DocumentWindowController.duplicateMark(_:)), "d")
    menu.item("Delete", #selector(NSText.delete(_:)))
    menu.item("Select All", #selector(NSText.selectAll(_:)), "a")
    menu.item(
      words.highlight, #selector(DocumentWindowController.highlightWords(_:)), "h",
      [.command, .shift])
    menu.item(
      Words.current.remarks.editWords, #selector(DocumentWindowController.editWords(_:)), "e", [.command, .shift])
    menu.item(Words.current.tools.bold, #selector(DocumentWindowController.toggleBold(_:)), "b")
    menu.item(Words.current.tools.italic, #selector(DocumentWindowController.toggleItalic(_:)), "i")
    menu.item(
      Words.current.remarks.menu, #selector(DocumentWindowController.addRemark(_:)), "m", [.command, .shift])
    menu.item("Copy All Notes", #selector(DocumentWindowController.copyAllMarks(_:)))
    menu.addItem(.separator())
    let find = NSMenu(title: "Find")
    find.item("Find…", #selector(DocumentWindowController.find(_:)), "f")
    find.item("Find Next", #selector(DocumentWindowController.findNext(_:)), "g")
    find.item(
      "Find Previous", #selector(DocumentWindowController.findPrevious(_:)), "g",
      [.command, .shift])
    menu.item("Find", nil).submenu = find
    let speech = NSMenu(title: "Speech")
    speech.item("Start Speaking", #selector(NSTextView.startSpeaking(_:)))
    speech.item("Stop Speaking", #selector(NSTextView.stopSpeaking(_:)))
    menu.item("Speech", nil).submenu = speech
    return menu
  }

  private static func viewMenu() -> NSMenu {
    let menu = NSMenu(title: "View")
    menu.item(words.showPages, #selector(DocumentWindowController.switchPages(_:)), "p", [.command, .option])
    menu.item(words.showMargin, #selector(DocumentWindowController.switchMargin(_:)), "m", [.command, .option])
    menu.item(words.showYours, #selector(DocumentWindowController.switchYours(_:)))
    menu.addItem(.separator())
    menu.item("One Page After Another", #selector(DocumentWindowController.showOnePage(_:)), "1", [.command, .option])
    menu.item("One Page at a Time", #selector(DocumentWindowController.showPageByPage(_:)), "4", [.command, .option])
    menu.item("Two Pages Side by Side", #selector(DocumentWindowController.showTwoPages(_:)), "2", [.command, .option])
    menu.item("All Pages", #selector(DocumentWindowController.toggleGrid(_:)), "3", [.command, .option])
    menu.addItem(.separator())
    // Its key works without Command, and here it would be taken away from typing. See `PaperKey`.
    menu.item(Words.current.menus.lens, #selector(DocumentWindowController.toggleLens(_:)))
    // With Option it would be the Dock's.
    menu.item("Dark Paper", #selector(DocumentWindowController.toggleDarkPaper(_:)), "d", [.command, .shift])
    menu.addItem(.separator())
    menu.item("Contents", #selector(DocumentWindowController.showContents(_:)), "k", [.command, .option])
    menu.item("Your Notes", #selector(DocumentWindowController.showMarks(_:)), "j", [.command, .option])
    menu.item(
      words.addBookmark, #selector(DocumentWindowController.toggleBookmark(_:)), "b", [.command, .option])
    menu.addItem(.separator())
    menu.item("Actual Size", #selector(DocumentWindowController.actualSize(_:)), "0")
    menu.item("Zoom In", #selector(DocumentWindowController.zoomIn(_:)), "+")
    // The same key without Shift, where most people press it.
    let plain = menu.item("Zoom In", #selector(DocumentWindowController.zoomIn(_:)), "=")
    plain.isHidden = true
    plain.allowsKeyEquivalentWhenHidden = true
    menu.item("Zoom Out", #selector(DocumentWindowController.zoomOut(_:)), "-")
    menu.item("Fit the Width", #selector(DocumentWindowController.fitWidth(_:)), "8")
    menu.item("Fit the Page", #selector(DocumentWindowController.fitPage(_:)), "9")
    menu.addItem(.separator())
    menu.item(
      "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
    return menu
  }

  /// The letters work without Command, and a menu would take them away from typing. So they only stand beside the names.
  /// The first tools have a key with Command as well, which also works in the middle of a text.
  private static func toolsMenu() -> NSMenu {
    let menu = NSMenu(title: "Tools")
    for (index, tool) in ToolbarTool.allCases.enumerated() {
      if ToolbarPlace.groups.dropFirst().contains(where: { $0.first == .tool(tool) }) { menu.addItem(.separator()) }
      // Command-8, 9 and 0 are sizes of the page.
      let item =
        tool == .findPrivate
        ? menu.item(
          words.findPrivate, #selector(DocumentWindowController.chooseTool(_:)), "h", [.command, .option, .shift])
        : menu.item(
          title(tool.name), #selector(DocumentWindowController.chooseTool(_:)),
          (1...7).contains(index) ? "\(index)" : "")
      item.tag = index
      if let key = tool.key { item.badge = NSMenuItemBadge(string: String(key).uppercased()) }
    }
    menu.addItem(.separator())
    let shapes = NSMenu(title: words.shape)
    for (index, shape) in DrawShape.shapes.enumerated() {
      shapes.item(title(shape.name), #selector(DocumentWindowController.chooseShape(_:))).tag = index
    }
    menu.item(words.shape, nil).submenu = shapes
    let stamps = NSMenu(title: words.stampWith)
    for (index, word) in Words.current.shelf.stampWords.enumerated() {
      stamps.item(word, #selector(DocumentWindowController.chooseStamp(_:))).tag = index
    }
    menu.item(words.stampWith, nil).submenu = stamps
    menu.item(words.signature, #selector(DocumentWindowController.chooseSignature(_:)))
    menu.addItem(.separator())
    menu.item(
      "Next Blank", #selector(DocumentWindowController.nextBlank(_:)), "]", [.command, .option])
    menu.item(
      "Previous Blank", #selector(DocumentWindowController.previousBlank(_:)), "[",
      [.command, .option])
    menu.item("Use Suggestion", #selector(DocumentWindowController.useSuggestion(_:)), "\r")
    return menu
  }

  private static func pagesMenu() -> NSMenu {
    let menu = NSMenu(title: "Pages")
    menu.item(words.turnRight(1), #selector(DocumentWindowController.turnRight(_:)), "r")
    menu.item(words.turnLeft(1), #selector(DocumentWindowController.turnLeft(_:)), "l")
    menu.item(Words.current.pages.straighten, #selector(DocumentWindowController.straighten(_:)))
    menu.item(words.pageNumbers, #selector(DocumentWindowController.addPageNumbers(_:)))
    menu.item(words.watermark, #selector(DocumentWindowController.addWatermark(_:)))
    menu.addItem(.separator())
    menu.item(Words.current.pages.crop, #selector(DocumentWindowController.cropPage(_:)), "k")
    menu.item(Words.current.pages.removeCrop, #selector(DocumentWindowController.showWholePage(_:)))
    menu.item(words.removeStraightening, #selector(DocumentWindowController.useOriginal(_:)))
    menu.addItem(.separator())
    menu.item(
      words.moveUp(1), #selector(DocumentWindowController.movePagesUp(_:)), up, [.command, .option])
    menu.item(
      words.moveDown(1), #selector(DocumentWindowController.movePagesDown(_:)), down, [.command, .option])
    menu.item(
      words.addBlankPage, #selector(DocumentWindowController.addBlankPage(_:)), "n", [.command, .option])
    menu.addItem(.separator())
    menu.item(words.leaveOut(1), #selector(DocumentWindowController.holdBackPages(_:)), "\u{8}")
    menu.item(
      "Put Back Last", #selector(DocumentWindowController.putBackLast(_:)), "\u{8}",
      [.command, .shift])
    menu.item(
      words.deletePages(1), #selector(DocumentWindowController.deletePages(_:)), "\u{8}", [.command, .option])
    menu.item(words.savePages(1), #selector(DocumentWindowController.savePages(_:)))
    menu.item(words.pickPages, #selector(DocumentWindowController.pickPages(_:)))
    menu.addItem(.separator())
    menu.item("Next Page", #selector(DocumentWindowController.nextPage(_:)), down)
    menu.item("Previous Page", #selector(DocumentWindowController.previousPage(_:)), up)
    menu.item(
      words.goToPage, #selector(DocumentWindowController.askForPage(_:)), "g", [.command, .option])
    menu.item(
      words.choosePages, #selector(DocumentWindowController.choosePages(_:)), "p",
      [.command, .control])
    return menu
  }

  private static let up = String(UnicodeScalar(NSUpArrowFunctionKey).map(Character.init) ?? " ")
  private static let down = String(UnicodeScalar(NSDownArrowFunctionKey).map(Character.init) ?? " ")

  private static func windowMenu() -> NSMenu {
    let menu = NSMenu(title: "Window")
    menu.item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
    menu.item("Zoom", #selector(NSWindow.performZoom(_:)))
    menu.addItem(.separator())
    menu.item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
    return menu
  }
}

extension MainMenu {
  /// The Mac puts its own field for searching the menus over these.
  private static func helpMenu(_ delegate: AppDelegate) -> NSMenu {
    let menu = NSMenu(title: words.helpMenu)
    menu.item(words.help(name), #selector(Guide.showHelp(_:)), "?").target = Guide.shared
    menu.addItem(.separator())
    menu.item(words.practice, #selector(AppDelegate.openPractice(_:))).target = delegate
    menu.item(words.newer, #selector(Guide.lookForNewerVersion(_:))).target = Guide.shared
    menu.addItem(.separator())
    menu.item(words.report, #selector(Guide.reportProblem(_:))).target = Guide.shared
    menu.item(words.reportSecurity, #selector(Guide.reportSecurityProblem(_:))).target = Guide.shared
    return menu
  }
}

extension NSMenu {
  fileprivate func add(_ menu: NSMenu) {
    addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
  }

  @discardableResult
  fileprivate func item(
    _ title: String, _ action: Selector?, _ key: String = "",
    _ modifiers: NSEvent.ModifierFlags = .command
  ) -> NSMenuItem {
    let item = addItem(withTitle: title, action: action, keyEquivalent: key)
    if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
    return item
  }
}
