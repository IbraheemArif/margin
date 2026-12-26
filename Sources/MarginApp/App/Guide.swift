import AppKit
import MarginUI
import Observation
import SwiftUI

/// The help, *About*, and where to report a problem.
@MainActor
package final class Guide: NSObject, NSMenuItemValidation {
  /// The menu bar doesn't hold what its items are for.
  static let shared = Guide()

  private let state = GuideState()
  private var help: NSWindow?
  private var about: NSWindow?

  // MARK: The address of the project

  /// It stands in `Info.plist` and nowhere else, so whoever makes a version of their own has one place
  /// to change. Nil in the tools for developers.
  private var project: URL? {
    (Bundle.main.object(forInfoDictionaryKey: "MarginProjectAddress") as? String)
      .flatMap(Self.address)
  }

  static func address(_ text: String) -> URL? {
    guard let url = URL(string: text), url.scheme == "https", url.host() != nil else { return nil }
    return url
  }

  /// The browser opens it. This app couldn't.
  @objc func reportProblem(_ sender: Any?) {
    if let project { NSWorkspace.shared.open(Self.problems(of: project)) }
  }

  static func problems(of project: URL) -> URL { project.appending(path: "issues/new/choose") }

  /// Where only the maker reads it. What is wrong there can be about somebody's private document.
  @objc func reportSecurityProblem(_ sender: Any?) {
    if let project { NSWorkspace.shared.open(Self.security(of: project)) }
  }

  static func security(of project: URL) -> URL { project.appending(path: "security") }

  /// The app can't ask whether there is a newer version, because it has no network. The browser shows all of them.
  @objc func lookForNewerVersion(_ sender: Any?) {
    if let project { NSWorkspace.shared.open(Self.versions(of: project)) }
  }

  static func versions(of project: URL) -> URL { project.appending(path: "releases") }

  package func validateMenuItem(_ item: NSMenuItem) -> Bool {
    let needProject = [
      #selector(reportProblem(_:)), #selector(reportSecurityProblem(_:)), #selector(lookForNewerVersion(_:)),
    ]
    return project != nil || !needProject.contains { $0 == item.action }
  }

  /// The day a version was released, as `Scripts/build-app.sh` took it from the changelog: *2026-12-21*.
  static func day(_ text: String?, locale: Locale = .current) -> String? {
    guard let text, let day = try? Date(text, strategy: .iso8601.year().month().day()) else { return nil }
    let style = Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: .gmt)
    return day.formatted(style)
  }

  // MARK: Windows

  private static let helpPlace = "Help"

  @objc func showHelp(_ sender: Any?) {
    let window = help ?? makeHelp(for: NSApp.mainMenu)
    if help == nil {
      // As large as it was left, also the next time the app is opened.
      window.setFrameUsingName(Self.helpPlace)
      window.setFrameAutosaveName(Self.helpPlace)
    }
    help = window
    window.makeKeyAndOrderFront(nil)
  }

  @objc func showAbout(_ sender: Any?) {
    let window = about ?? makeAbout()
    about = window
    window.makeKeyAndOrderFront(nil)
  }

  /// - Parameter menu: The menu bar, which knows every key.
  package func makeHelp(
    for menu: NSMenu?, at section: HelpSection = .tools, reports: Bool? = nil
  ) -> NSWindow {
    state.section = section
    let canReport = reports ?? (project != nil)
    let window = Self.window(
      Words.current.help.help, HelpView.size,
      HelpPart(
        state: state, keys: menu.map(Self.keys) ?? [],
        onPractice: { NSApp.sendAction(#selector(AppDelegate.openPractice(_:)), to: nil, from: nil) },
        onReport: canReport ? { [weak self] in self?.reportProblem(nil) } : nil))
    window.styleMask.insert(.resizable)
    window.contentMinSize = HelpView.smallest
    return window
  }

  package func makeAbout(icon: NSImage? = nil, project: URL? = nil) -> NSWindow {
    let project = project ?? self.project
    let facts = Bundle.main.infoDictionary ?? [:]
    let name = facts["CFBundleDisplayName"] as? String ?? "margin."
    return Self.window(
      Words.current.about.title(name), AboutView.size,
      AboutView(
        name: name, version: facts["CFBundleShortVersionString"] as? String ?? "0",
        day: Self.day(facts["MarginVersionDate"] as? String),
        icon: (icon ?? NSImage(named: NSImage.applicationIconName)).map(Image.init(nsImage:)),
        licence: DisplayFont.licence,
        onSource: project.map { project in { NSWorkspace.shared.open(project) } },
        onNewer: project.map { project in { NSWorkspace.shared.open(Self.versions(of: project)) } }))
  }

  /// A window with a sheet of paper in it, like the settings.
  private static func window(_ title: String, _ size: CGSize, _ content: some View) -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: size),
      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
    window.title = title
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = Palette.desk.nsColor
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    let host = NSHostingView(rootView: content)
    host.safeAreaRegions = []
    // The window decides how large it is.
    host.sizingOptions = []
    host.frame = CGRect(origin: .zero, size: size)
    window.contentView = host
    window.center()
    return window
  }
}

@MainActor
@Observable
final class GuideState {
  var section = HelpSection.tools
}

private struct HelpPart: View {
  @Bindable var state: GuideState
  let keys: [HelpKeyGroup]
  let onPractice: () -> Void
  let onReport: (() -> Void)?

  var body: some View {
    HelpView(section: $state.section, keys: keys, onPractice: onPractice, onReport: onReport)
  }
}

// MARK: - Keys

extension Guide {
  /// Every key in the menu bar, in its order. It is read from the menus themselves, so the help can't
  /// say something that isn't so.
  package static func keys(in menu: NSMenu) -> [HelpKeyGroup] {
    func keys(_ menu: NSMenu) -> [HelpKey] {
      menu.items.flatMap { item -> [HelpKey] in
        if let more = item.submenu { return keys(more) }
        guard !item.isHidden, let key = item.writtenKey else { return [] }
        return [HelpKey(item.title.trimmingCharacters(in: ["…"]), key)]
      }
    }
    return menu.items.compactMap { item in
      guard let menu = item.submenu else { return nil }
      let keys = keys(menu)
      return keys.isEmpty ? nil : HelpKeyGroup(menu.title, keys)
    }
  }
}

/// Keys without Command, which the paper knows and no menu may have: a menu would take them away from whoever types.
/// Wherever keys are shown, they are read from here.
enum PaperKey {
  static let lens = "`"

  static func key(for action: Selector?) -> String? {
    action == #selector(DocumentWindowController.toggleLens(_:)) ? lens : nil
  }
}

extension NSMenuItem {
  /// The way menus write it: *⇧⌘S*.
  var writtenKey: String? {
    guard let letter = keyEquivalent.first else { return PaperKey.key(for: action) }
    let signs: [(NSEvent.ModifierFlags, String)] = [
      (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
    ]
    let names: [Int: String] = [
      NSUpArrowFunctionKey: "↑", NSDownArrowFunctionKey: "↓", 8: "⌫", 13: "↩",
    ]
    let modifiers = signs.filter { keyEquivalentModifierMask.contains($0.0) }.map(\.1).joined()
    let code = letter.unicodeScalars.first.map { Int($0.value) } ?? 0
    return modifiers + (names[code] ?? String(letter).uppercased())
  }
}
