import AppKit
import DeskKit
import MarginApp

/// One person at their Mac: what they do, what it costs them, and what they get to see of it.
@MainActor
final class Room {
  /// Something the person does, until they have an answer.
  struct Act {
    let verb: String
    let words: [String]
    /// Something said aloud, if any.
    let remark: String
    let reply: @Sendable (String) -> Void
    let before: Standing
    let began = Date()
    /// Seconds it takes the person, without the look at what came of it.
    var seconds = 0.0
    var facts: [(String, Any)] = []
    var says: [String] = []
    /// What went by before the last picture.
    var passed: [CGImage] = []
    /// A closer look needs no glance at the whole screen afterwards.
    var picture: String?
    var isInVain = false
  }

  let visitor: Visitor
  let id: String
  let mac: OwnMac
  let screen: Screen
  let sight: Sight
  let app: AppInRoom
  let log: Log
  private let into: URL

  private(set) var seconds = 0.0
  private var count = 0
  private var patience: Patience
  private var due: [Visitor.Interruption]
  var act: Act?
  private(set) var question: Question?
  /// What happens around the person, to be told with the next answer.
  var news: [String] = []
  private(set) var viewer: Viewer?
  var viewerIsInFront = false
  /// Whatever is open has made way for the desktop.
  private(set) var showsDesktop = true
  /// Where the hand was last.
  var hand = CGPoint.zero
  private var seen: (picture: CGImage, lines: [Sight.Line])?
  private(set) var isLeft = false
  private(set) var isOver = false
  private var lastAct = Date()

  init(_ visitor: Visitor, id: String, on mac: OwnMac, into: URL, behind: URL, fence: Fence) throws {
    (self.visitor, self.id, self.mac, self.into) = (visitor, id, mac, into)
    let size = visitor.screen.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 1440, height: 900)
    screen = Screen(size, mac)
    sight = Sight(visitor, screen: size)
    app = AppInRoom(on: mac, ground: screen.ground)
    patience = Patience(visitor.patience ?? 420)
    due = visitor.interruptions ?? []
    log = try Log(behind, papers: mac)
    app.onForward = { [weak self] in
      self?.showsDesktop = false
      self?.viewerIsInFront = false
    }
    app.onPrint = { [weak self] copy, name in self?.prints(copy, name) }
    app.onShare = { [weak self] in self?.shares($0) }
    log.write([
      ("t", 0), ("event", "sits down"), ("who", id), ("fence", fence.rawValue), ("patience", Int(patience.whole)),
      ("screen", "\(Int(size.width)) x \(Int(size.height))"), ("papers", mac.files.map(\.lastPathComponent)),
    ])
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.closeIfForgotten() }
    }
  }

  /// Nobody has done anything for half an hour, so whoever ran this has gone.
  private func closeIfForgotten() {
    guard act == nil, !isOver, lastAct.timeIntervalSinceNow < -1800 else { return }
    log.write([("t", rounded(seconds)), ("event", "nobody is here any more")])
    end("forgotten")
    isOver = true
  }

  // MARK: One thing after another

  func take(_ words: [String], _ reply: @escaping @Sendable (String) -> Void) {
    guard words.first == id else { return reply("There is nobody by that name here.") }
    guard !isLeft else { return reply("You have left.") }
    guard act == nil else { return reply("One thing after another.") }
    guard words.count > 1, let verb = Verb(words[1]) else { return reply(Verb.all) }
    let (own, remark) = verb.split(Array(words.dropFirst(2)), files: mac.files)
    guard own.count >= verb.least else { return reply(Verb.all) }
    lastAct = Date()
    act = Act(verb: verb.rawValue, words: own, remark: remark, reply: reply, before: Standing(self))
    if verb == .leave { return leaves("leaves") }
    // Something is waiting, and goes on by itself in the middle of where it stopped.
    if answers(verb, own) { return }
    finish()
  }

  /// Returns true if the answer to the person comes from elsewhere.
  private func answers(_ verb: Verb, _ words: [String]) -> Bool {
    guard let question, !verb.isOnlyLooking else {
      perform(verb, words)
      return false
    }
    act?.seconds += verb.seconds
    if question.part != nil, touches(verb, words, in: question) { return false }
    switch question.take(verb.rawValue, words) {
    case .no:
      act?.isInVain = true
      act?.says.append("Nothing else answers while this is open.")
    case .stays(let words):
      if !words.isEmpty { act?.says.append(words) }
    case .over(let goOn):
      act?.facts.append(("hit", "\(question.name): \(words.first ?? verb.rawValue)"))
      drops(question)
      goOn()
      if question.isWaitedFor { return true }
    }
    return false
  }

  /// It is answered, and nothing is left of it.
  func drops(_ old: Question) {
    if question === old { question = nil }
    old.part?.window.close()
    old.isOver = true
  }

  /// Something of macOS opens, and the app goes on meanwhile.
  func asks(_ new: Question) {
    if let part = new.part { app.comesForward(part.window) }
    question = new
  }

  /// The same, but the app waits for the answer where it is. What the person did has led to this, so they are told now.
  func waits(for new: Question) {
    new.isWaitedFor = true
    let before = question
    let hadAct = act != nil
    asks(new)
    finish()
    while !new.isOver { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    if question == nil { question = before }
    // Otherwise whoever was in the middle of something ends this as well.
    if !hadAct { RunLoop.main.perform { MainActor.assumeIsolated { self.finish() } } }
  }

  // MARK: The answer

  func finish() {
    guard act != nil, !isLeft else { return }
    let moving = settle()
    guard let act else { return }
    var answer: [String] = []
    var words = act.says
    let now = Standing(self)
    let changes = now.changes(since: act.before)
    seconds += act.seconds
    if let picture = act.picture {
      answer.append(picture)
    } else if let picture = try? self.picture() {
      let lines = Sight.lines(in: picture)
      seen = (picture, lines)
      seconds += sight.time(forGlanceAt: lines)
      count += 1
      if let strip = sight.strip(act.passed) {
        answer.append("What went by: \(write(strip, "passing"))")
        seconds += 0.6 * Double(act.passed.count)
      }
      if let strip = sight.strip(moving) {
        answer.append("Something moves. A few moments of it: \(write(strip, "moving"))")
      }
      log.keep(picture, number: count)
      if let glance = sight.glance(picture, lines) { answer.append("Picture: \(write(glance))") }
    }
    if let question {
      words.append(question.says())
      // It is only said, but has to be read all the same.
      seconds += sight.time(for: min(question.says().split(separator: " ").count, 60))
    }
    answer += words + news
    news = []
    let isInVain = act.isInVain && !changes.isGood
    let went: Patience.Went = changes.isGood ? .well : changes.isTrouble || isInVain ? .wrong : .nowhere
    let miles = log.reached.count
    log.remember(now, changes, act, isInVain: isInVain, at: seconds)
    patience.goes(act.seconds + 2, log.reached.count > miles ? .somewhere : went)
    while let next = due.first, seconds >= next.at {
      due.removeFirst()
      log.write([("t", rounded(seconds)), ("event", next.what)])
      answer.append(next.what)
    }
    var line: [(String, Any)] = [
      ("t", rounded(seconds)), ("n", count), ("do", ([act.verb] + act.words).joined(separator: " ")),
    ]
    if !act.remark.isEmpty { line.append(("said", act.remark)) }
    line += act.facts
    if isInVain { line.append(("vain", true)) }
    if let question { line.append(("open", question.name)) }
    line +=
      changes.lines + [
        ("tool", now.tool), ("patience", Int(patience.left)), ("took", rounded(-act.began.timeIntervalSinceNow)),
      ]
    log.write(line.filter { ($0.1 as? String) != "" })
    guard patience.left > 0 else { return leaves("has had enough") }
    answer.append("(\(Visitor.spell(seconds)) since you sat down.)")
    self.act = nil
    act.reply(answer.joined(separator: "\n"))
  }

  /// Waits until nothing moves any more. Returns a few moments if it doesn't stop.
  private func settle() -> [CGImage] {
    let isRead = act?.picture != nil
    guard !isRead else { return [] }
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    let end = Date().addingTimeInterval(2.6)
    var moments: [CGImage] = []
    while let next = try? picture() {
      // While the app itself says that it isn't ready, anybody waits a little.
      if let last = moments.last, Sight.areAlike(last, next), app.controller?.isBusy != true { return [] }
      moments.append(next)
      guard Date() < end else { break }
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    guard moments.count > 3 else { return [] }
    return [moments[0], moments[moments.count / 2], moments[moments.count - 1]]
  }

  private func write(_ picture: CGImage, _ kind: String = "") -> String {
    let name = String(count).leftPadded(3) + (kind.isEmpty ? "" : "-\(kind)") + ".png"
    let file = into.appending(path: name)
    try? Snapshot.write(picture, to: file)
    return file.path
  }

  // MARK: Looking

  func looksClosely(at place: CGPoint) {
    // What was on the screen a moment ago may have gone.
    guard let picture = try? picture() else { return }
    let lines = seen.flatMap { Sight.areAlike($0.picture, picture) ? $0.lines : nil } ?? Sight.lines(in: picture)
    let (area, words) = sight.paragraph(at: place, in: lines)
    guard let part = sight.close(picture, at: area) else { return }
    count += 1
    act?.seconds += 1.2 + sight.time(for: words.split(separator: " ").count)
    act?.picture = "You look closely there. Picture: \(write(part, "read"))"
    act?.facts += [("at", at(place)), ("words", words)]
  }

  /// The words that somebody else would say are at a place.
  func words(at place: CGPoint) -> String {
    seen?.lines.first { $0.area.insetBy(dx: -4, dy: -3).contains(place) }?.words ?? ""
  }

  func spoken(at place: CGPoint) -> String {
    guard let picture = try? picture() else { return "" }
    return Sight.lines(in: picture).first { $0.area.insetBy(dx: -6, dy: -4).contains(place) }?.words ?? ""
  }

  // MARK: The screen

  func picture() throws -> CGImage {
    var layers: [Screen.Layer] = []
    if !showsDesktop {
      // Those behind another one that is as large can't be seen, and drawing them takes time.
      let hidden = app.windows.lastIndex { $0.windowController is DocumentWindowController } ?? 0
      for window in app.windows.dropFirst(app.hidesOthers ? hidden : 0) where window !== question?.part?.window {
        layers.append(.window(try app.picture(of: window), app.frame(of: window)))
      }
      if let viewer { layers.insert(.viewer(viewer, frame(of: viewer)), at: viewerIsInFront ? layers.count : 0) }
      if let part = question?.part, let over = papersWindow {
        layers.append(
          .panel(
            part, try Snapshot().picture(of: part.window), name: question?.panelName() ?? "",
            button: question?.panelButton ?? "Save", over: over))
      }
    }
    guard let picture = screen.draw(layers, menus: menuNames, appIsOpen: app.isOpen, clock: clock) else {
      throw SnapshotError.noGraphics
    }
    return picture
  }

  /// The one that a panel hangs on.
  var papersWindow: CGRect? { app.windows.last { $0 !== question?.part?.window }.map(app.frame) }

  func frame(of viewer: Viewer) -> CGRect {
    CGRect(
      x: ((screen.size.width - viewer.size.width) / 2).rounded(), y: screen.ground.minY + 8, width: viewer.size.width,
      height: viewer.size.height)
  }

  /// Whether the app is what the person works in just now.
  var appIsInFront: Bool { app.isOpen && !showsDesktop && !viewerIsInFront }

  var menuNames: [String] {
    guard appIsInFront, let menu = NSApplication.shared.mainMenu else {
      return viewerIsInFront ? ["Preview", "File", "Edit", "View"] : ["Finder", "File", "Edit", "View"]
    }
    return menu.items.map(\.title)
  }

  private var clock: String {
    let parts = (visitor.clock ?? "10:05").split(separator: ":").compactMap { Int($0) }
    let minutes = (parts.first ?? 10) * 60 + (parts.last ?? 5) + Int(seconds / 60)
    return "\(minutes / 60 % 24):" + String(minutes % 60).leftPadded(2)
  }

  func goToDesktop() { showsDesktop = true }

  func shows(_ file: URL) -> Bool {
    guard let new = Viewer(file, in: screen.ground.size) else { return false }
    (viewer, viewerIsInFront, showsDesktop) = (new, true, false)
    return true
  }

  func closesViewer() { (viewer, viewerIsInFront, showsDesktop) = (nil, false, app.windows.isEmpty) }

  func viewerComesForward() { (viewerIsInFront, showsDesktop) = (true, false) }

  func showsInFinder(_ file: URL) {
    goToDesktop()
    let folder = file.deletingLastPathComponent().lastPathComponent
    news.append("The Finder comes to the front, with “\(file.lastPathComponent)” marked, in the folder “\(folder)”.")
  }

  // MARK: The end

  private func leaves(_ how: String) {
    guard let act, !isLeft else { return }
    if how == "leaves" { seconds += 1 }
    isLeft = true
    log.write(
      [("t", rounded(seconds)), ("event", how)] + (act.remark.isEmpty ? [] : [("said", act.remark as Any)]))
    end(how)
    act.reply(
      (how == "leaves" ? "" : "You have had enough of this for now.\n")
        + "You shut the Mac after \(Visitor.spell(seconds)).")
    self.act = nil
    // The answer has to be out of the door first.
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.isOver = true }
    }
  }

  private func end(_ how: String) {
    log.end(how, Standing(self), at: seconds, patience: Int(patience.left))
    app.close()
  }
}

func rounded(_ seconds: Double) -> Double { (seconds * 10).rounded() / 10 }
func at(_ place: CGPoint) -> [Int] { [Int(place.x), Int(place.y)] }

extension String {
  func leftPadded(_ length: Int) -> String { String(repeating: "0", count: max(length - count, 0)) + self }
}
