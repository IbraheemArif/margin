import AppKit
import DeskKit
import MarginApp
import MarginUI

// What happens when the person does something.

extension Room {
  private static func point(_ words: [String], _ index: Int = 0) -> CGPoint {
    CGPoint(x: Double(words[index]) ?? 0, y: Double(words[index + 1]) ?? 0)
  }

  func perform(_ verb: Verb, _ words: [String]) {
    act?.seconds += verb.seconds
    switch verb {
    case .look, .leave: break
    case .read: looksClosely(at: Self.point(words))
    case .listen: listens(at: Self.point(words))
    case .tap: presses(Self.point(words))
    case .doubletap: presses(Self.point(words), clicks: 2)
    case .rightclick: rightClicks(Self.point(words))
    case .hover: hovers(Self.point(words))
    case .drag: drags(stride(from: 0, to: words.count - 1, by: 2).map { Self.point(words, $0) })
    case .scroll: scrolls(words)
    case .type: types(words[0])
    case .key: presses(key: words[0])
    case .menus: says(menuNames.joined(separator: "   "))
    case .menu: opensMenu(words[0])
    case .choose: chooses(words[0])
    case .pick, .save, .cancel, .send: inVain("There is nothing open for that.")
    case .desktop: goToDesktop()
    case .open: opens(words)
    case .drop: drops(words)
    case .wait:
      let seconds = min(max(Double(words[0]) ?? 3, 0), 20)
      RunLoop.main.run(until: Date().addingTimeInterval(seconds))
      act?.seconds += seconds
    }
  }

  private func says(_ words: String) { act?.says.append(words) }
  private func inVain(_ words: String = "") {
    act?.isInVain = true
    if !words.isEmpty { says(words) }
  }
  /// The last one counts: what a way leads to, and not where it began.
  private func hit(_ what: String) {
    act?.facts.removeAll { $0.0 == "hit" }
    act?.facts.append(("hit", what))
  }

  // MARK: The pointer

  private func lands(_ place: CGPoint) -> CGPoint {
    let place = visitor.landing(at: place)
    hand = place
    act?.facts.append(("at", at(place)))
    return place
  }

  private func presses(_ aim: CGPoint, clicks: Int = 1) {
    let place = lands(aim)
    let words = words(at: place)
    if place.y < Screen.bar {
      guard let title = screen.titles(menuNames).first(where: { $0.area.contains(place) })?.name else {
        return inVain()
      }
      return opensMenu(title)
    }
    if let app = screen.dockApp(at: place) { return opens(app) }
    let isOnViewer = viewer.map { frame(of: $0).contains(place) } ?? false
    if !showsDesktop, let viewer, isOnViewer, viewerIsInFront || app.window(at: place) == nil {
      let frame = frame(of: viewer)
      let point = CGPoint(x: place.x - frame.minX, y: place.y - frame.minY)
      if Viewer.closes.contains(point) {
        hit("the viewer: close")
        return closesViewer()
      }
      hit("the viewer: page \(viewer.page(at: point.y))")
      return viewerComesForward()
    }
    if !showsDesktop, let (window, point) = app.window(at: place) {
      viewerIsInFront = false
      guard app.isFront(window) else {
        hit("a window behind")
        return window.makeKeyAndOrderFront(nil)
      }
      if let button = button(of: window, at: point) { return presses(button, of: window) }
      hit(Naming.name(at: point, in: window, words: words))
      if Naming.isNothing(at: point, in: window) { act?.isInVain = true }
      for count in 1...clicks { app.hand(at: window)?.track([point], clicks: count) }
      return
    }
    guard let file = screen.icon(at: place) else {
      hit("the desktop")
      return goToDesktop()
    }
    hit("desktop: \(file.lastPathComponent)")
    if clicks == 2 { opens([file.lastPathComponent]) }
  }

  /// What macOS has at the top left of each window.
  private func button(of window: NSWindow, at point: CGPoint) -> NSWindow.ButtonType? {
    [.closeButton, .miniaturizeButton, .zoomButton].first { kind in
      guard let button = window.standardWindowButton(kind) else { return false }
      let area = button.convert(button.bounds, to: nil)
      return area.insetBy(dx: -3, dy: -4).contains(CGPoint(x: point.x, y: window.frame.height - point.y))
    }
  }

  private func presses(_ button: NSWindow.ButtonType, of window: NSWindow) {
    switch button {
    case .closeButton:
      hit("window: close")
      window.performClose(nil)
    case .miniaturizeButton:
      hit("window: into the Dock")
      app.goesToDock(window)
    default:
      hit("window: size")
      app.changesSize(window)
    }
  }

  private func rightClicks(_ aim: CGPoint) {
    let place = lands(aim)
    guard !showsDesktop, !viewerIsInFront, let (window, point) = app.window(at: place), app.isFront(window) else {
      hit("nothing with a menu")
      return inVain("Nothing happens that would help you.")
    }
    hit(Naming.name(at: point, in: window, words: words(at: place)))
    guard let menu = app.hand(at: window)?.menu(at: point), !menu.items.isEmpty else {
      return inVain("Nothing happens.")
    }
    asks(
      .menu(menu) { item in
        if let item, let menu = item.menu { menu.performActionForItem(at: menu.index(of: item)) }
      })
  }

  private func hovers(_ aim: CGPoint) {
    let place = lands(aim)
    if let app = screen.dockApp(at: place) { return says("A little label appears: “\(app.rawValue)”") }
    guard !showsDesktop, !viewerIsInFront, let (window, point) = app.window(at: place), app.isFront(window) else {
      return
    }
    hit(Naming.name(at: point, in: window, words: words(at: place)))
    app.hand(at: window)?.point(at: point)
    RunLoop.main.run(until: Date().addingTimeInterval(1.2))
    if let label = Naming.label(at: point, in: window) {
      says("After a moment a little label appears: “\(label)”")
      act?.facts.append(("label", label))
    }
  }

  private func listens(at aim: CGPoint) {
    guard visitor.aids?.contains("voice") == true else { return inVain("Your Mac doesn’t read aloud.") }
    let words = spoken(at: aim)
    act?.seconds += 1 + Double(words.split(separator: " ").count) / 2.6
    act?.facts += [("at", at(aim)), ("words", words)]
    act?.picture = words.isEmpty ? "The voice says nothing." : "The voice reads: “\(words)”"
  }

  /// Along a way through all the places, as a hand goes: without corners.
  private func drags(_ aims: [CGPoint]) {
    guard aims.count > 1 else { return }
    let places = aims.map(visitor.landing)
    hand = places[places.count - 1]
    act?.facts.append(("at", places.map(at)))
    let (first, last) = (places[0], places[places.count - 1])
    act?.seconds += 0.4 * Double(aims.count - 2)
    if showsDesktop || app.window(at: first) == nil, let file = screen.icon(at: first) {
      hit("desktop: \(file.lastPathComponent)")
      return drop([file], at: last)
    }
    guard !viewerIsInFront, let (window, _) = app.window(at: first), app.isFront(window) else { return inVain() }
    let frame = app.frame(of: window)
    let points = places.map { CGPoint(x: $0.x - frame.minX, y: $0.y - frame.minY) }
    hit(Naming.name(at: points[0], in: window, words: words(at: first)))
    act?.facts.append(("to", Naming.name(at: points[points.count - 1], in: window, words: words(at: last))))
    app.hand(at: window)?.track(Self.way(through: points))
  }

  private static func way(through points: [CGPoint]) -> [CGPoint] {
    let all = [points[0]] + points + [points[points.count - 1]]
    return [points[0]]
      + (1..<all.count - 2).flatMap { index in
        let (a, b, c, d) = (all[index - 1], all[index], all[index + 1], all[index + 2])
        let steps = max(Int(hypot(c.x - b.x, c.y - b.y) / 12), 6)
        return (1...steps).map { step in
          let t = CGFloat(step) / CGFloat(steps)
          func along(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
          }
          return CGPoint(x: along(a.x, b.x, c.x, d.x), y: along(a.y, b.y, c.y, d.y))
        }
      }
  }

  private func scrolls(_ words: [String]) {
    let (part, pushes) = ["little": (0.35, 1), "far": (1.5, 4)][words.count > 1 ? words[1] : "page"] ?? (0.8, 2)
    let way = (words[0] == "up" ? -1 : 1) * part * Double.random(in: 0.85...1.15) / Double(pushes)
    let middle = CGPoint(x: screen.ground.midX, y: screen.ground.midY)
    for push in 1...pushes {
      if viewerIsInFront, let viewer {
        viewer.scroll((viewer.size.height - Viewer.bar) * way)
      } else if !showsDesktop, let front = app.front {
        let place = app.frame(of: front).insetBy(dx: 2, dy: 2).contains(hand) ? hand : middle
        guard let (window, point) = app.window(at: place), app.isFront(window) else { return inVain() }
        if push == 1 { hit(Naming.name(at: point, in: window, words: "")) }
        let distance = window.frame.height * way
        app.hand(at: window)?.swipe(
          Array(repeating: distance * 0.07, count: 9),
          runningOn: [0.14, 0.1, 0.06, 0.04, 0.02, 0.01].map { distance * $0 }, at: point)
      } else {
        return inVain()
      }
      act?.seconds += 0.5
      // At the end of the pages there is nothing more that goes by.
      if push < pushes, let picture = try? picture(), act?.passed.last.map({ Sight.areAlike($0, picture) }) != true {
        act?.passed.append(picture)
      }
    }
  }

  // MARK: The keyboard

  private func types(_ words: String) {
    let typed = visitor.typed(words)
    act?.seconds += Double(words.count) * (visitor.typing ?? 0.3)
    if typed != words { act?.facts.append(("typed", typed)) }
    guard appIsInFront, let front = app.front else { return inVain() }
    app.hand(at: front)?.type(typed)
  }

  private func presses(key name: String) {
    let parts = name == "+" ? ["+"] : name.split(separator: "+").map(String.init)
    var flags: NSEvent.ModifierFlags = []
    for part in parts.dropLast() {
      switch part.lowercased() {
      case "cmd", "command", "⌘": flags.insert(.command)
      case "shift", "⇧": flags.insert(.shift)
      case "option", "alt", "⌥": flags.insert(.option)
      case "ctrl", "control", "⌃": flags.insert(.control)
      default: return inVain("There is no such key.")
      }
    }
    let last = parts.last ?? ""
    if flags.contains(.command), ["tab", "space"].contains(last.lowercased()) { return inVain("Nothing comes of it.") }
    if viewerIsInFront {
      return flags == .command && ["w", "q"].contains(last.lowercased()) ? closesViewer() : inVain()
    }
    guard appIsInFront else { return inVain() }
    if flags.contains(.command), last == "`", let window = app.windows.first { return window.makeKeyAndOrderFront(nil) }
    guard let front = app.front, let hand = app.hand(at: front) else {
      // Without a window only the menu bar has any use for it.
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
        characters: last.lowercased(), charactersIgnoringModifiers: last.lowercased(), isARepeat: false, keyCode: 0)
      if let event { _ = NSApplication.shared.mainMenu?.performKeyEquivalent(with: event) }
      return
    }
    let keys: [String: Hand.Key] = [
      "enter": .enter, "return": .enter, "escape": .escape, "esc": .escape, "backspace": .delete, "delete": .delete,
      "left": .left, "right": .right, "up": .up, "down": .down, "arrowleft": .left, "arrowright": .right,
      "arrowup": .up,
      "arrowdown": .down, "pageup": .pageUp, "pagedown": .pageDown, "home": .home, "end": .end,
    ]
    if last.lowercased() == "tab" {
      hand.press(flags.contains(.shift) ? .backTab : .tab)
    } else if last.lowercased() == "space" {
      hand.key(" ", code: 49, flags: flags)
    } else if let key = keys[last.lowercased()] {
      hand.press(key, flags: flags)
    } else if last.count == 1 {
      hand.key(flags.contains(.command) ? last.lowercased() : last, code: 0, flags: flags)
    } else {
      inVain("There is no such key.")
    }
  }

  // MARK: Menus

  private func opensMenu(_ name: String) {
    hit("menu bar: \(name)")
    guard appIsInFront, let bar = NSApplication.shared.mainMenu else {
      return inVain("It has nothing that you need now.")
    }
    guard let title = bar.items.first(where: { Question.isSame($0.title, name) }), let menu = title.submenu else {
      return inVain("There is no menu with that name.")
    }
    if title === NSApplication.shared.windowsMenu?.supermenu?.items.last { Question.prepare(menu) }
    asks(.menu(menu, named: "The menu “\(title.title)”", done: Self.choose))
  }

  private static func choose(_ item: NSMenuItem?) {
    if let item, let menu = item.menu { menu.performActionForItem(at: menu.index(of: item)) }
  }

  /// From the menu bar in one go.
  private func chooses(_ path: String) {
    let steps = path.split(separator: ">", maxSplits: 1).map(String.init)
    guard steps.count == 2 else { return inVain("Nothing is open that you could choose it from.") }
    opensMenu(steps[0].trimmingCharacters(in: .whitespaces))
    guard let question else { return }
    switch question.take("choose", [steps[1]]) {
    case .no: break
    case .stays(let words): if !words.isEmpty { says(words) }
    case .over(let goOn):
      hit("menu bar: \(path)")
      drops(question)
      goOn()
    }
  }

  // MARK: The desktop

  private func opens(_ dock: Screen.DockApp) {
    hit("Dock: \(dock.rawValue)")
    switch dock {
    case .margin: app.launch()
    case .finder: goToDesktop()
    case .mail, .trash: inVain("Nothing in there is of any use to you now.")
    }
  }

  private func file(called name: String) -> URL? {
    let files = mac.files + [mac.desktop, mac.documents]
    return files.first { Question.isSame($0.lastPathComponent, name) }
      ?? files.first { Question.isSame($0.deletingPathExtension().lastPathComponent, name) }
  }

  private func opens(_ words: [String]) {
    if ["margin", "margin."].contains(Question.plain(words[0])) { return opens(.margin) }
    guard let file = file(called: words[0]) else { return inVain("There is no file with that name.") }
    hit("open: \(file.lastPathComponent)")
    if file.hasDirectoryPath {
      let all = mac.files.filter { $0.deletingLastPathComponent().standardizedFileURL == file.standardizedFileURL }
      return says(
        "In the folder “\(file.lastPathComponent)”: "
          + (all.isEmpty ? "nothing" : all.map(\.lastPathComponent).joined(separator: ", ")))
    }
    let isChosen = words.count > 2 && Question.plain(words[2]).hasPrefix("margin")
    let isUsual =
      (visitor.opensPDFs ?? "margin.") == "margin." && file.pathExtension.lowercased() == "pdf" && log.isPaper(file)
    if isChosen || isUsual { return app.launch(opening: [file]) }
    if !shows(file) { inVain("Nothing on this Mac can open it.") }
  }

  private func drops(_ words: [String]) {
    let names = words.dropLast(2)
    let files = names.compactMap(file)
    guard files.count == names.count, !files.isEmpty else { return inVain("There is no file with that name.") }
    drop(files, at: lands(Self.point(Array(words.suffix(2)))))
  }

  private func drop(_ files: [URL], at place: CGPoint) {
    hand = place
    act?.facts.append(("file", files.map(\.lastPathComponent)))
    if screen.dockApp(at: place) == .margin {
      act?.facts.append(("to", "Dock: margin."))
      return app.launch(opening: files)
    }
    // Whoever drags a file somewhere has the window in sight.
    guard let (window, point) = app.window(at: place) else { return inVain("It lies on the desktop, where it was.") }
    window.makeKeyAndOrderFront(nil)
    act?.facts.append(("to", Naming.name(at: point, in: window, words: "")))
    guard let hand = app.hand(at: window), hand.hold(files, over: point, drops: false),
      hand.hold(files, over: point, drops: true)
    else {
      return inVain("It flies back to where it was.")
    }
  }

  // MARK: Windows of the Mac

  /// What the app has put into the window for saving is touched like the app itself.
  func touches(_ verb: Verb, _ words: [String], in question: Question) -> Bool {
    guard let part = question.part, let over = papersWindow else { return false }
    let all = screen.panel(part, over: over)
    switch verb {
    case .tap, .doubletap, .hover:
      let place = lands(Self.point(words))
      if all.cancel.contains(place) || all.save.contains(place) {
        let word = all.save.contains(place) ? "save" : "cancel"
        hit("panel: \(word)")
        if case .over(let goOn) = question.take(word, []) {
          drops(question)
          goOn()
        }
        return true
      }
      guard all.part.contains(place) else { return true }
      let point = CGPoint(x: place.x - all.part.minX, y: place.y - all.part.minY)
      hit("panel: \(Naming.name(at: point, in: part.window, words: self.words(at: place)))")
      app.hand(at: part.window)?.track([point])
      return true
    case .type where part.window.firstResponder is NSText:
      let typed = visitor.typed(words[0])
      if typed != words[0] { act?.facts.append(("typed", typed)) }
      act?.seconds += Double(words[0].count) * (visitor.typing ?? 0.3)
      app.hand(at: part.window)?.type(typed)
      return true
    case .key where part.window.firstResponder is NSText && !["escape", "enter"].contains(words[0].lowercased()):
      let hand = app.hand(at: part.window)
      if words[0].lowercased() == "tab" {
        hand?.press(.tab)
      } else if words[0].lowercased() == "backspace" {
        hand?.press(.delete)
      }
      return true
    default: return false
    }
  }

  func shares(_ picker: SharePicker) {
    let service = NSSharingService(title: "Mail", image: NSImage(), alternateImage: nil) {}
    let ways = ["Mail", "Messages", "AirDrop", "Notes"]
    let name = picker.file.lastPathComponent
    let giveUp = { picker.sharingServicePicker(NSSharingServicePicker(items: []), didChoose: nil) }
    asks(
      Question(
        "ways to send",
        says: {
          "A list opens at the button, with other apps for “\(name)”:\n"
            + ways.map { "  " + $0 }.joined(separator: "\n")
        }
      ) {
        [weak self] verb, words in
        switch verb {
        case "choose", "pick":
          guard let way = ways.first(where: { Question.isSame($0, words.first ?? "") }) else {
            return .stays("It isn’t in the list.")
          }
          if way == "AirDrop" { return .stays("It looks for people nearby. There is nobody.") }
          return .over {
            self?.log.keep(sent: picker.file, by: way)
            picker.sharingService(service, didShareItems: [picker.file])
            if way == "Notes" { self?.news.append("Notes has it now.") } else { self?.writesTo(way, name) }
          }
        case "tap", "cancel": return .over(giveUp)
        case "key" where Question.isSame(words.first ?? "", "Escape"): return .over(giveUp)
        default: return .no
        }
      })
  }

  private func writesTo(_ way: String, _ name: String) {
    var text = ""
    asks(
      Question(
        way,
        says: {
          "A new message in \(way) is open, with “\(name)” in it. Nobody is in the line “To” yet."
            + (text.isEmpty ? "" : "\nYou have written: \(text)")
        }
      ) {
        [weak self] verb, words in
        switch verb {
        case "type":
          text += words.first ?? ""
          return .stays("")
        case "send":
          return .over {
            self?.log.sent(name, to: words.first ?? "", with: text)
            self?.news.append("It is sent.")
          }
        case "cancel": return .over { self?.news.append("The message is gone, and nothing was sent.") }
        case "key" where Question.isSame(words.first ?? "", "Escape"):
          return .over { self?.news.append("The message is gone, and nothing was sent.") }
        default: return .no
        }
      })
  }

  func prints(_ copy: CheckedCopy, _ name: String) {
    let pages = copy.report.pages
    asks(
      .buttons(
        "print",
        "The window for printing. It shows \(pages == 1 ? "the page" : "the first of \(pages) pages"), one copy, on your printer.",
        "",
        ["Cancel", "Print"], keys: ["\u{1B}", "\r"]
      ) { [weak self] answer in
        guard answer == 1 else { return }
        self?.log.keep(printed: copy.data, name)
        self?.news.append("The printer begins to hum.")
      })
  }
}
