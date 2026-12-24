import AppKit
import DeskKit
import MarginApp
import MarginCore
import PDFKit

/// How everything stands at one moment, for saying afterwards what an action has changed.
@MainActor
struct Standing {
  struct Paper: Equatable {
    var name = ""
    /// The pages in their order, and what is on each.
    var pages: [Page.ID] = []
    var marks: [Mark.ID: String] = [:]
    var areas: [Mark.ID: CGRect] = [:]
    var turns: [Page.ID: Int] = [:]
    var places: [Mark.ID: String] = [:]
    /// Pages that have something on them, from 0.
    var touched: Set<Int> = []
    var held = 0
    var covered: [String] = []
    var undone: String?
  }

  let isOpen: Bool
  let windows: [String]
  var papers: [ObjectIdentifier: Paper] = [:]
  let sheet: String
  let message: String
  let isTrouble: Bool
  let tool: String
  let question: String
  let viewer: String
  let files: [String: Date]

  init(_ room: Room) {
    let app = room.app
    isOpen = app.isOpen
    windows = app.windows.filter { !($0 is PanelWindow) }.map(\.title)
    for controller in app.controllers {
      guard let model = controller.model else { continue }
      let packet = model.packet
      var paper = Paper(name: controller.window?.title ?? "")
      paper.pages = packet.pages.map(\.id)
      for (index, page) in packet.pages.enumerated() {
        paper.turns[page.id] = page.turn.count
        paper.covered += page.coveredWords
        for mark in page.marks {
          let top = page.size.height - mark.frame.maxY
          paper.marks[mark.id] = "\(Naming.describe(mark)), page \(index + 1)"
          paper.places[mark.id] = "at \(Int(mark.frame.minX)), \(Int(top))"
          paper.touched.insert(index)
          paper.areas[mark.id] = mark.frame
        }
      }
      paper.held = packet.pagesInOrder.count - packet.pages.count
      paper.undone = packet.redoName
      papers[ObjectIdentifier(controller)] = paper
    }
    let front = app.controller
    sheet = front?.openSheet ?? ""
    let saying = front?.saying
    message = saying.map { [$0.title, $0.detail].compactMap(\.self).joined(separator: " ") } ?? ""
    isTrouble = saying?.kind == .problem
    tool = front?.model?.litTool.rawValue ?? ""
    question = room.question?.name ?? ""
    viewer = room.viewer?.file.lastPathComponent ?? ""
    files = room.mac.files.reduce(into: [:]) { all, file in
      let facts = try? FileManager.default.attributesOfItem(atPath: file.path)
      if !file.hasDirectoryPath { all[file.path] = facts?[.modificationDate] as? Date }
    }
  }

  struct Changes {
    var lines: [(String, Any)] = []
    /// Something is there that wasn't, or the person has got to somewhere else.
    var isGood = false
    var isTrouble = false
    var reached: Set<Log.Mile> = []
  }

  func changes(since old: Standing) -> Changes {
    var all = Changes()
    func say(_ name: String, _ what: Any, isGood: Bool = true) {
      all.lines.append((name, what))
      if isGood { all.isGood = true }
    }
    if isOpen != old.isOpen { say("app", isOpen ? "opened" : "quit") }
    if isOpen { all.reached.insert(.app) }
    if windows != old.windows { say("windows", windows) }
    if !papers.isEmpty { all.reached.insert(.paper) }
    var document: [String] = []
    for (id, paper) in papers {
      let before = old.papers[id] ?? Paper(pages: paper.pages, turns: paper.turns, held: paper.held)
      document += paper.marks.filter { before.marks[$0.key] == nil }.map {
        "added \($0.value) \(paper.places[$0.key] ?? "")"
      }.sorted()
      document += before.marks.filter { paper.marks[$0.key] == nil }.map { "gone: \($0.value)" }.sorted()
      document += paper.marks.filter { before.marks[$0.key] != nil && before.marks[$0.key] != $0.value }.map {
        "now \($0.value)"
      }.sorted()
      document += paper.areas.filter {
        before.areas[$0.key] != nil && before.areas[$0.key] != $0.value && before.marks[$0.key] == paper.marks[$0.key]
      }
      .map { "moved \(paper.marks[$0.key] ?? "")" }.sorted()
      if before.pages.count != paper.pages.count {
        document.append("pages: \(before.pages.count) to \(paper.pages.count)")
      }
      if before.pages.count == paper.pages.count, before.pages != paper.pages {
        document.append("pages in another order")
      }
      if paper.held != before.held { document.append("left out: \(paper.held)") }
      let turned = paper.pages.enumerated().filter { _, page in
        guard let turn = before.turns[page] else { return false }
        return turn != paper.turns[page]
      }
      if !turned.isEmpty {
        document.append("turned: " + turned.map { "page \($0.offset + 1)" }.joined(separator: ", "))
      }
      if let undone = paper.undone, undone != before.undone { document.append("undone: \(undone)") }
    }
    if !document.isEmpty {
      say("document", document)
      all.reached.insert(.change)
    }
    if sheet != old.sheet {
      say("sheet", sheet.isEmpty ? "closed" : sheet)
      if sheet.hasPrefix("last look") { all.reached.insert(.look) }
    }
    if question != old.question, !question.isEmpty { all.isGood = true }
    if message != old.message {
      say("message", message.isEmpty ? "gone" : message, isGood: false)
      all.isTrouble = isTrouble
    }
    if tool != old.tool { all.isGood = true }
    if viewer != old.viewer { say("viewer", viewer.isEmpty ? "closed" : viewer) }
    let new = files.filter { old.files[$0.key] != $0.value }.map { ($0.key as NSString).lastPathComponent }.sorted()
    if !new.isEmpty {
      say("files", new)
      all.reached.insert(.file)
    }
    return all
  }
}

/// What the room knows about it all. The person never sees any of it.
@MainActor
final class Log {
  /// How far somebody got.
  enum Mile: String, CaseIterable {
    case app = "the app is open"
    case paper = "a paper is open"
    case change = "something was done to it"
    case look = "the last look"
    case file = "a file"
    case sent = "sent"
  }

  private let folder: URL
  private let mac: OwnMac
  private let file: FileHandle
  private let papers: [String: Date]
  private(set) var reached: Set<Mile> = []
  /// How each document stood when it was last seen, also if its window is closed.
  private var documents: [String: Standing.Paper] = [:]
  private var moments: [(at: Double, words: String)] = []
  private var began = Date()
  private var outgoing = 0

  init(_ folder: URL, papers mac: OwnMac) throws {
    (self.folder, self.mac) = (folder, mac)
    try FileManager.default.createDirectory(at: folder.appending(path: "copies"), withIntermediateDirectories: true)
    let place = folder.appending(path: "log.jsonl")
    guard FileManager.default.createFile(atPath: place.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
    file = try FileHandle(forWritingTo: place)
    papers = mac.files.reduce(into: [:]) {
      $0[$1.path] = (try? FileManager.default.attributesOfItem(atPath: $1.path)[.modificationDate]) as? Date
    }
  }

  func isPaper(_ file: URL) -> Bool { papers[file.path] != nil }

  /// One line, with everything in the order in which it is said.
  func write(_ line: [(String, Any)]) {
    func json(_ value: Any) -> String {
      let options: JSONSerialization.WritingOptions = [.fragmentsAllowed, .withoutEscapingSlashes, .sortedKeys]
      let data = try? JSONSerialization.data(
        withJSONObject: (value as? Double).map { NSDecimalNumber(string: String($0)) } ?? value, options: options)
      return data.map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
    let text = "{" + line.map { "\(json($0.0)):\(json($0.1))" }.joined(separator: ",") + "}\n"
    try? file.write(contentsOf: Data(text.utf8))
  }

  func keep(_ picture: CGImage, number: Int) {
    try? Snapshot.write(picture, to: folder.appending(path: String(number).leftPadded(3) + ".png"))
  }

  // MARK: What is left of it

  func remember(_ now: Standing, _ changes: Standing.Changes, _ act: Room.Act, isInVain: Bool, at seconds: Double) {
    reached.formUnion(changes.reached)
    for paper in now.papers.values { documents[paper.name] = paper }
    let marks = changes.lines.first { $0.0 == "document" }?.1 as? [String]
    if let mark = marks?.first { moments.append((seconds, "On a paper: \(mark).")) }
    if changes.isTrouble { moments.append((seconds, "It said something was wrong: “\(now.message)”")) }
    if let files = changes.lines.first(where: { $0.0 == "files" })?.1 as? [String] {
      moments.append((seconds, "There was a new file, \(files.joined(separator: ", "))."))
    }
    if isInVain { moments.append((seconds, "Something you tried did nothing.")) }
    if !act.remark.isEmpty { moments.append((seconds, "You said: “\(act.remark)”")) }
    if !isInVain, act.verb == "open" || act.verb == "drop", let name = act.words.first {
      moments.append((seconds, "You had “\(name)” in front of you."))
    }
  }

  func keep(sent file: URL, by way: String) {
    outgoing += 1
    try? FileManager.default.copyItem(
      at: file, to: folder.appending(path: "copies/\(outgoing) by \(way) - \(file.lastPathComponent)"))
    write([("event", "handed to \(way)"), ("file", file.lastPathComponent)])
  }

  func sent(_ name: String, to whom: String, with words: String) {
    reached.insert(.sent)
    write([("event", "sent"), ("file", name), ("to", whom), ("words", words)])
    moments.append((0, "You sent “\(name)” to \(whom)."))
  }

  func keep(printed data: Data, _ name: String) {
    outgoing += 1
    reached.insert(.sent)
    try? data.write(to: folder.appending(path: "copies/\(outgoing) printed - \(name).pdf"))
    write([("event", "printed"), ("file", name)])
  }

  // MARK: The end

  func end(_ how: String, _ now: Standing, at seconds: Double, patience: Int) {
    for paper in now.papers.values { documents[paper.name] = paper }
    for file in mac.files where !file.hasDirectoryPath {
      let changed = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
      if papers[file.path] != changed {
        try? FileManager.default.copyItem(at: file, to: folder.appending(path: "copies/\(file.lastPathComponent)"))
      }
    }
    let covered = Set(documents.values.flatMap(\.covered)).filter { $0.count > 3 }
    let touched = documents.values.reduce(into: Set<Int>()) { $0.formUnion($1.touched) }
    let folder = folder.appending(path: "copies")
    let copies = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
      .sorted { $0.path < $1.path }.map { Self.contents(of: $0, covered: covered, touched: touched) }
    let papers = documents.values.sorted { $0.name < $1.name }.map { paper -> [String: Any] in
      ["name": paper.name, "pages": paper.pages.count, "left out": paper.held, "marks": paper.marks.values.sorted()]
    }
    write([
      ("t", rounded(seconds)), ("end", how), ("reached", Mile.allCases.filter(reached.contains).map(\.rawValue)),
      ("patience", patience),
      ("documents", papers), ("copies", copies), ("real minutes", rounded(-began.timeIntervalSinceNow / 60)),
      ("memory", Self.memory),
    ])
    try? note(how, seconds).write(
      to: folder.deletingLastPathComponent().appending(path: "memory.txt"), atomically: true, encoding: .utf8)
    try? file.close()
  }

  /// What can be found in a finished copy, page by page, and pictures of the pages that matter.
  private static func contents(of file: URL, covered: Set<String>, touched: Set<Int>) -> [String: Any] {
    let bytes = (try? Data(contentsOf: file)) ?? Data()
    var facts: [String: Any] = ["name": file.lastPathComponent, "bytes": bytes.count]
    guard let document = PDFDocument(data: bytes) else { return facts }
    var text = ""
    facts["pages"] = (0..<document.pageCount).compactMap { document.page(at: $0) }.enumerated().map { index, page in
      let words = page.string ?? ""
      text += words + "\n"
      if document.pageCount <= 12 || index < 2 || touched.contains(index),
        let picture = page.thumbnail(of: CGSize(width: 1000, height: 1000), for: .cropBox).cgImage(
          forProposedRect: nil, context: nil, hints: nil)
      {
        let name = file.deletingPathExtension().lastPathComponent + "-\(index + 1).png"
        try? Snapshot.write(picture, to: file.deletingLastPathComponent().appending(path: name))
      }
      let size = page.bounds(for: .cropBox).size
      return "\(Int(size.width)) x \(Int(size.height))" + (page.rotation == 0 ? "" : ", turned \(page.rotation)")
        + ", \(words.split(whereSeparator: \.isWhitespace).count) words"
    }
    try? text.write(to: file.deletingPathExtension().appendingPathExtension("txt"), atomically: true, encoding: .utf8)
    facts["locked"] = document.isLocked
    facts["covered words still in it"] = covered.filter { text.contains($0) }.sorted()
    return facts
  }

  /// What Activity Monitor shows, in megabytes.
  private static var memory: Int {
    var facts = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &facts) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return result == KERN_SUCCESS ? Int(facts.phys_footprint / 1_000_000) : 0
  }

  /// The little that somebody still knows of it later that day. Most of it is gone, and it isn't the same each time.
  private func note(_ how: String, _ seconds: Double) -> String {
    let minutes = Int((seconds / 60).rounded())
    var kept = [
      minutes < 1
        ? "You were at the Mac for a moment."
        : "You were at the Mac for about \(minutes == 1 ? "a minute" : "\(max(minutes + Int.random(in: -1...2), 1)) minutes")."
    ]
    if reached.contains(.app), Double.random(in: 0..<1) < 0.8 { kept.append("There was a dark green window.") }
    let last = moments.last.map(\.words)
    let few = moments.dropLast().map(\.words).shuffled().prefix(3)
    let order = moments.map(\.words)
    kept += Array(Set(few)).sorted { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
    if let last { kept.append("Towards the end: " + last) }
    kept.append(how == "leaves" ? "Then you shut it." : "You had enough at some point and shut it.")
    return kept.joined(separator: "\n") + "\n"
  }
}
