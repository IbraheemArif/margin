import AppKit
import MarginUI

/// What the app does as a whole: its windows, what it opens, and what happens when it quits.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
  public let engines: Engines
  public let person: Person
  public private(set) lazy var windows = Windows(engines: engines, person: person)
  private(set) lazy var settings = SettingsWindow(engines: engines, person: person, windows: windows)
  private var isQuitting = false

  public init(engines: Engines) {
    self.engines = engines
    person = Person(engines.keeper)
    super.init()
  }

  /// The store is opened first of all. A file from Finder is handed over before the app has finished
  /// launching, and its work should be there with it.
  public func applicationWillFinishLaunching(_ notification: Notification) {
    Outbox.clear()
    Settled.forgetWordsOfLabels()
    // They are made before that, so that there is someone to tell if it can't be opened.
    windows.onSettings = { [weak self] in self?.settings.show($0) }
    engines.keeper.start()
  }

  public func applicationDidFinishLaunching(_ notification: Notification) {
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
    // One that is in the Dock comes back by itself.
    if windows.all.isEmpty { windows.showEmpty() }
    return true
  }

  public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

  // MARK: Quitting

  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard !isQuitting else { return .terminateLater }
    isQuitting = true
    Task {
      let mayQuit = await prepareToQuit()
      isQuitting = false
      if mayQuit { Outbox.clear() }
      NSApp.reply(toApplicationShouldTerminate: mayQuit)
    }
    return .terminateLater
  }

  /// Saves everything that was done in the last moment. Returns false if something can't be saved and
  /// the person would rather go back.
  package func prepareToQuit(within limit: Duration = DocumentWindowController.patience) async -> Bool {
    let hasInk = settings.state.hasInk || windows.all.contains { $0.model?.hasInk == true }
    if hasInk, !Asking.mayLoseInk(isQuitting: true) { return false }
    if windows.areWriting {
      let writers = windows.writers
      let areWritten = await finished(within: limit) { [windows] in await windows.haveWritten(writers) }
      // Why a file couldn't be written is said in its window, so that has to stay.
      if areWritten == false || areWritten == nil && !Asking.mayLoseFiles(isQuitting: true) { return false }
    }
    let problem = await unsaved(within: limit) { [windows] in try await windows.saveAll() }
    if !engines.keeper.lasts {
      // Whoever doesn't know it by then is asked.
      let losesWork = await finished(within: limit) { [engines] in await engines.keeper.wouldLoseWork } ?? true
      if losesWork, !Asking.mayQuitAndLoseAll() { return false }
    } else if let problem, !Asking.mayQuitUnsaved(problem) {
      return false
    }
    await finished(within: .seconds(2)) { [windows] in await windows.closeAll() }
    return true
  }

  // MARK: The menu

  /// Without a window there is nobody else to ask, and the new document gets one.
  @objc func joinFiles(_ sender: Any?) { windows.showEmpty().chooseFilesToJoin() }
  @objc func newWindow(_ sender: Any?) { windows.showEmpty() }
  @objc func openFile(_ sender: Any?) { (windows.front ?? windows.showEmpty()).chooseFile() }
  @objc func openPractice(_ sender: Any?) { windows.openPractice() }
  @objc func showSettings(_ sender: Any?) { settings.show() }
}

extension AppDelegate: NSMenuDelegate {
  /// *Open Recent*. The Mac keeps a list like this too, but out in the open, where forgetting a
  /// document wouldn't reach it.
  public func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let words = Words.current.standing
    if menu.title == words.earlier {
      windows.front?.fillEarlier(menu)
      if menu.items.isEmpty { menu.add(words.noEarlier) {}.isEnabled = false }
      return
    }
    windows.recents.fill(menu) { [weak self] in self?.windows.open($0) }
    if menu.items.isEmpty { menu.add("No Recent Documents") {}.isEnabled = false }
  }
}
