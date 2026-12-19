import AppKit
import MarginUI

/// What the app does as a whole: its windows, what it opens, and what happens when it quits.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
  public let engines: Engines
  public let person: Person
  public private(set) lazy var windows = Windows(engines: engines, person: person)
  private lazy var settings = SettingsWindow(
    engines: engines, person: person, onForget: { [weak self] in self?.windows.forgot($0) })

  public init(engines: Engines) {
    self.engines = engines
    person = Person(engines.work)
    super.init()
  }

  public func applicationDidFinishLaunching(_ notification: Notification) {
    Outbox.clear()
    Task {
      await person.load()
      await windows.updateRecents()
    }
    // A file opened from Finder arrives first, and then no empty window is wanted.
    if windows.all.isEmpty { windows.showEmpty() }
    NSApp.activate()
  }

  public func application(_ application: NSApplication, open urls: [URL]) {
    windows.open(urls)
  }

  public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool)
    -> Bool
  {
    if !flag { windows.showEmpty() }
    return true
  }

  public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

  // MARK: Quitting

  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !asksFirst || agreesToLoseWork() else { return .terminateCancel }
    // Everything that was done in the last moment is kept before the app is gone.
    Task {
      await windows.closeAll()
      await person.settled()
      Outbox.clear()
      NSApp.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  private var asksFirst: Bool {
    !engines.work.lastsAfterQuitting && windows.all.contains { $0.model?.hasWork == true }
  }

  /// Only until the engine that keeps work is there. Losing it isn't an ordinary thing, so this is
  /// the one place with an alert.
  private func agreesToLoseWork() -> Bool {
    let alert = NSAlert()
    alert.messageText = "Quit and lose your work?"
    alert.informativeText =
      "This version keeps what you did only until you quit. Send or save a copy first if you need it. Your PDFs stay as they are."
    alert.addButton(withTitle: "Go Back")
    alert.addButton(withTitle: "Quit")
    return alert.runModal() == .alertSecondButtonReturn
  }

  // MARK: The menu

  @objc func newWindow(_ sender: Any?) { windows.showEmpty() }
  @objc func openFile(_ sender: Any?) { (windows.front ?? windows.showEmpty()).chooseFile() }
  @objc func showSettings(_ sender: Any?) { settings.show() }
}

extension AppDelegate: NSMenuDelegate {
  /// *Open Recent*. The Mac keeps a list like this too, but out in the open, where forgetting a
  /// document wouldn't reach it.
  public func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    for file in windows.recentFiles {
      menu.add(file.name) { [weak self] in self?.windows.open([file.url]) }
    }
    if menu.items.isEmpty { menu.add("No Recent Documents") {}.isEnabled = false }
  }
}
