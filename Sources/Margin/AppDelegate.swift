import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private lazy var editor = EditorWindow()

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .aqua)
    NSApp.mainMenu = makeMenu()
    // A file opened from the Finder arrives first, and then the sample isn't wanted.
    if editor.isEmpty,
      let sample = Bundle.main.url(
        forResource: "Linden Court - working packet", withExtension: "pdf")
    {
      editor.open(sample)
    }
    editor.window?.center()
    editor.showWindow(nil)
    NSApp.activate()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

  func application(_ application: NSApplication, open urls: [URL]) {
    if let url = urls.first { editor.open(url) }
  }

  private func makeMenu() -> NSMenu {
    let menu = NSMenu()
    add(
      [("Quit " + productName, #selector(NSApplication.terminate(_:)), "q", NSApp)],
      titled: productName, to: menu)
    add(
      [
        ("Open PDF…", #selector(EditorWindow.openFile), "o", editor),
        ("Append PDF…", #selector(EditorWindow.appendFile), "", editor),
        ("Export PDF…", #selector(EditorWindow.exportAll), "s", editor),
        ("Export current page…", #selector(EditorWindow.extractPage), "", editor),
      ], titled: "File", to: menu)
    add(
      [("Undo last change", #selector(EditorWindow.undo), "z", editor)], titled: "Edit", to: menu)
    return menu
  }

  private func add(
    _ items: [(title: String, action: Selector, key: String, target: AnyObject?)],
    titled title: String, to menu: NSMenu
  ) {
    let submenu = NSMenu(title: title)
    for item in items {
      submenu.addItem(withTitle: item.title, action: item.action, keyEquivalent: item.key)
        .target = item.target
    }
    menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
  }
}
