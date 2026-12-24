import AppKit
import MarginApp
import UniformTypeIdentifiers

/// Something of macOS that lies over everything until it is answered: a menu, an alert, a panel. It can't be drawn, so it
/// is said, as somebody would tell it who looks at it.
@MainActor
final class Question {
  enum Taken {
    /// It isn't an answer to this.
    case no
    /// It is still open, and there is something to say.
    case stays(String)
    /// It is gone. The rest is done by the app.
    case over(() -> Void)
  }

  let name: String
  let says: () -> String
  /// What becomes of a word of the person and what goes with it.
  let take: (_ verb: String, _ words: [String]) -> Taken
  /// What the app itself has put into a panel of the Mac, which can be drawn and touched.
  var part: PanelPart?
  /// The name in that window as it is now, and what its button says.
  var panelName: () -> String = { "" }
  var panelButton = "Save"
  /// The app waits in the middle of something, and goes on when this is over.
  var isWaitedFor = false
  var isOver = false

  init(_ name: String, says: @escaping () -> String, take: @escaping (String, [String]) -> Taken) {
    (self.name, self.says, self.take) = (name, says, take)
  }

  /// Whether two names are the same for somebody who types what they saw.
  nonisolated static func isSame(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }

  nonisolated static func plain(_ name: String) -> String {
    name.lowercased().replacing("…", with: "").replacing("...", with: "").replacing("’", with: "'")
      .replacing("“", with: "").replacing("”", with: "").replacing("\"", with: "")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}

// MARK: - Menus

extension Question {
  /// - Parameter done: Gets nothing if it is closed without a choice.
  static func menu(_ whole: NSMenu, named name: String = "A small menu", done: @escaping (NSMenuItem?) -> Void)
    -> Question
  {
    var open = whole
    var title = name
    return Question(
      "menu", says: { "\(title) is open:\n" + lines(of: open).joined(separator: "\n") },
      take: { verb, words in
        switch verb {
        case "choose":
          guard let wanted = words.first else { return .stays("Choose what?") }
          let path = wanted.split(separator: ">").map { String($0) }
          var menu = open
          for (index, step) in path.enumerated() {
            prepare(menu)
            guard let item = item(step, in: menu) else {
              return .stays("There is no “\(step.trimmingCharacters(in: .whitespaces))” in it.")
            }
            guard item.isEnabled else { return .stays("“\(item.title)” is grey. Nothing happens.") }
            if let more = item.submenu {
              menu = more
              if index == path.count - 1 {
                (open, title) = (more, "“\(item.title)”")
                return .stays("")
              }
            } else {
              return .over { done(item) }
            }
          }
          return .no
        case "tap", "doubletap", "rightclick", "cancel": return .over { done(nil) }
        case "key" where plain(words.first ?? "") == "escape": return .over { done(nil) }
        default: return .no
        }
      })
  }

  /// Asks the app what can be done now, as the Mac does before it shows a menu.
  static func prepare(_ menu: NSMenu) {
    menu.delegate?.menuNeedsUpdate?(menu)
    menu.update()
  }

  static func item(_ name: String, in menu: NSMenu) -> NSMenuItem? {
    let all = menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }
    return all.first { isSame($0.title, name) }
      ?? all.first { plain(name).count > 3 && plain($0.title).hasPrefix(plain(name)) }
  }

  static func lines(of menu: NSMenu) -> [String] {
    prepare(menu)
    return menu.items.filter { !$0.isHidden }.map { item in
      if item.isSeparatorItem { return "  ----" }
      let check = item.state == .on ? "✓ " : "  "
      let key = key(of: item).map { "    " + $0 } ?? ""
      let more = item.submenu == nil ? "" : "    >"
      return check + item.title.replacing("\n", with: " ") + key + more + (item.isEnabled ? "" : "    (grey)")
    }
  }

  private static func key(of item: NSMenuItem) -> String? {
    guard let letter = item.keyEquivalent.unicodeScalars.first else { return item.badge?.stringValue }
    let signs: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
    let names: [Int: String] = [NSUpArrowFunctionKey: "↑", NSDownArrowFunctionKey: "↓", 8: "⌫", 13: "↩"]
    return signs.filter { item.keyEquivalentModifierMask.contains($0.0) }.map(\.1).joined()
      + (names[Int(letter.value)] ?? item.keyEquivalent.uppercased())
  }
}

// MARK: - Alerts

extension Question {
  /// - Parameter done: Gets the number of the button, from 0.
  static func alert(_ alert: NSAlert, done: @escaping (Int) -> Void) -> Question {
    buttons(
      "alert", alert.messageText, alert.informativeText, alert.buttons.map(\.title),
      keys: alert.buttons.map(\.keyEquivalent), done: done)
  }

  static func buttons(
    _ name: String, _ title: String, _ detail: String, _ buttons: [String], keys: [String],
    done: @escaping (Int) -> Void
  ) -> Question {
    Question(
      name,
      says: {
        "The Mac asks, in a small window over everything:\n" + title + (detail.isEmpty ? "" : "\n" + detail)
          + "\nButtons: "
          + buttons.map { "[\($0)]" }.joined(separator: " ")
      },
      take: { verb, words in
        let word = words.first ?? ""
        switch verb {
        case "choose":
          guard let index = buttons.firstIndex(where: { isSame($0, word) }) else {
            return .stays("There is no button like that.")
          }
          return .over { done(index) }
        case "key", "cancel":
          let key = verb == "cancel" || isSame(word, "escape") ? "\u{1B}" : isSame(word, "enter") ? "\r" : nil
          guard let index = key.flatMap({ key in keys.firstIndex(of: key) }) else { return .no }
          return .over { done(index) }
        default: return .no
        }
      })
  }
}

// MARK: - Files

extension Question {
  /// The panels for opening and saving.
  static func panel(_ panel: NSSavePanel, on mac: OwnMac, done: @escaping (Int) -> Void) -> Question {
    let answer = { (files: [URL]) in
      PlainMac.chosen[ObjectIdentifier(panel)] = files
      done((files.isEmpty ? NSApplication.ModalResponse.cancel : .OK).rawValue)
      PlainMac.chosen[ObjectIdentifier(panel)] = nil
    }
    if let panel = panel as? NSOpenPanel { return opening(panel, on: mac, answer) }
    return saving(panel, on: mac, answer)
  }

  private static func opening(_ panel: NSOpenPanel, on mac: OwnMac, _ answer: @escaping ([URL]) -> Void) -> Question {
    let button = panel.prompt ?? "Open"
    let wantsFolder = panel.canChooseDirectories && !panel.canChooseFiles
    func isFine(_ file: URL) -> Bool {
      if wantsFolder { return file.hasDirectoryPath }
      guard let kind = UTType(filenameExtension: file.pathExtension) else { return false }
      return panel.allowedContentTypes.isEmpty || panel.allowedContentTypes.contains { kind.conforms(to: $0) }
    }
    let files = mac.files + (wantsFolder ? [mac.desktop, mac.documents] : [])
    return Question(
      wantsFolder ? "panel for a folder" : "panel for opening",
      says: {
        let all = files.map { file in
          let isAside = file.deletingLastPathComponent().standardizedFileURL != mac.desktop && !wantsFolder
          return "  " + file.lastPathComponent
            + (isAside ? "    in \(file.deletingLastPathComponent().lastPathComponent)" : "")
            + (isFine(file) ? "" : "    (grey)")
        }
        return "A window of the Mac opens for choosing \(wantsFolder ? "a folder" : "files").\n"
          + (panel.message.map { $0.isEmpty ? "" : $0 + "\n" } ?? "") + "It shows:\n" + all.joined(separator: "\n")
          + "\nButtons: [Cancel] [\(button)]"
          + (panel.allowsMultipleSelection ? "\nMore than one can be picked." : "")
      },
      take: { verb, words in
        switch verb {
        case "pick", "open", "choose":
          if verb == "choose", isSame(words.first ?? "", "Cancel") { return .over { answer([]) } }
          let picked = words.compactMap { word in
            files.first {
              isSame($0.lastPathComponent, word) || isSame($0.deletingPathExtension().lastPathComponent, word)
            }
          }
          guard !picked.isEmpty else {
            return .stays(verb == "pick" ? "There is no file like that." : "Nothing is picked yet.")
          }
          if let grey = picked.first(where: { !isFine($0) }) {
            return .stays("“\(grey.lastPathComponent)” is grey, and can’t be picked.")
          }
          return .over { answer(panel.allowsMultipleSelection ? picked : Array(picked.prefix(1))) }
        case "cancel": return .over { answer([]) }
        case "key" where isSame(words.first ?? "", "Escape"): return .over { answer([]) }
        default: return .no
        }
      })
  }

  /// Asks the app whether it takes the name, as the panel does when *Save* is pressed. Nil if it does.
  private static func refusal(_ panel: NSSavePanel, _ file: URL) -> String? {
    let question = NSSelectorFromString("panel:validateURL:error:")
    guard let judge = panel.delegate as? NSObject, let method = class_getInstanceMethod(type(of: judge), question)
    else {
      return nil
    }
    typealias Ask = @convention(c) (NSObject, Selector, NSSavePanel, NSURL, UnsafeMutablePointer<NSError?>) -> Bool
    let ask = unsafeBitCast(method_getImplementation(method), to: Ask.self)
    var why: NSError?
    return ask(judge, question, panel, file as NSURL, &why) ? nil : why?.localizedDescription ?? ""
  }

  private static func saving(_ panel: NSSavePanel, on mac: OwnMac, _ answer: @escaping ([URL]) -> Void) -> Question {
    let isFolder = panel.allowedContentTypes.isEmpty
    let wanted = panel.directoryURL?.standardizedFileURL
    let place = wanted.map { [mac.documents, mac.desktop].contains($0) } == true ? wanted ?? mac.desktop : mac.desktop
    let button = panel.prompt ?? "Save"
    var replaces: URL?
    func save(_ name: String?) -> Taken {
      if let name { panel.nameFieldStringValue = name }
      var file = panel.nameFieldStringValue.replacing("/", with: ":")
      guard !file.isEmpty else { return .stays("Without a name the button is grey.") }
      if let kind = panel.allowedContentTypes.first, let ending = kind.preferredFilenameExtension,
        UTType(filenameExtension: (file as NSString).pathExtension) != kind
      {
        file += "." + ending
      }
      let url = place.appending(path: file, directoryHint: isFolder ? .isDirectory : .notDirectory)
      if let why = refusal(panel, url) { return .stays("The Mac says: \(why)") }
      if FileManager.default.fileExists(atPath: url.path), replaces != url {
        replaces = url
        return .stays("")
      }
      return .over { answer([url]) }
    }
    let question = Question(
      "panel for saving",
      says: {
        if let replaces {
          return
            "The Mac asks: “\(replaces.lastPathComponent)” already exists. Do you want to replace it?\nButtons: [Cancel] [Replace]"
        }
        return "A window of the Mac hangs from the top for saving.\n"
          + (panel.message.map { $0.isEmpty ? "" : $0 + "\n" } ?? "")
          + "\(panel.nameFieldLabel?.trimmingCharacters(in: [":", " "]) ?? "Save As"): \(panel.nameFieldStringValue)\n"
          + "Where: \(place.lastPathComponent)\nButtons: [Cancel] [\(button)]"
      },
      take: { verb, words in
        let word = words.first ?? ""
        let isYes = verb == "choose" && isSame(word, "Replace")
        let isNo =
          verb == "cancel" || verb == "choose" && isSame(word, "Cancel") || verb == "key" && isSame(word, "Escape")
        if let file = replaces {
          if isYes { return .over { answer([file]) } }
          guard isNo else { return .no }
          replaces = nil
          return .stays("")
        }
        if isNo { return .over { answer([]) } }
        switch verb {
        case "save": return save(words.isEmpty ? nil : words[0])
        case "choose" where isSame(word, button), "key" where isSame(word, "Enter"): return save(nil)
        case "type":
          panel.nameFieldStringValue = word
          return .stays("")
        default: return .no
        }
      })
    if let view = panel.accessoryView { question.part = PanelPart(view) }
    question.panelName = { panel.nameFieldStringValue }
    question.panelButton = button
    return question
  }
}

final class PanelWindow: NSWindow {
  override var canBecomeKey: Bool { true }
}

/// What the app adds to the window for saving. It lies in a window of its own that nobody sees, because the real one
/// never opens.
@MainActor
final class PanelPart {
  let window: NSWindow
  var size: CGSize { window.frame.size }

  init(_ view: NSView) {
    let size =
      view.fittingSize == .zero || view.fittingSize.width < view.frame.width ? view.frame.size : view.fittingSize
    window = PanelWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    view.removeFromSuperview()
    let ground = NSView(frame: CGRect(origin: .zero, size: size))
    ground.wantsLayer = true
    ground.layer?.backgroundColor = CGColor(gray: 0.95, alpha: 1)
    view.frame = ground.bounds
    ground.addSubview(view)
    window.contentView = ground
  }
}
