import AppKit
import MarginApp
import MarginUI

// A room for one person who has never seen the app. They get pictures of a Mac and one hand, and nothing else: no names
// of what is on the screen, and no way to look twice at the same time. The room sees to what people can't do: read
// everything at once, hit exactly, or take no time. What it knows itself goes into the log.
//
//     swift run -c release desk-room --port 4400 --person people.json mateus --papers <folder> \
//       --into <folder for pictures> --behind <folder for the log and sharp pictures>
//
// It answers `["mateus", "tap", "300", "200"]`, sent to that port on this Mac, with what the person sees then.
// `Verbs.swift` has everything that can be done.

/// What was asked for on the command line.
struct Asked {
  let port: UInt16
  let people: URL
  let id: String
  let papers: URL
  let into: URL
  let behind: URL

  init?(_ words: [String]) {
    func after(_ name: String, _ count: Int = 1) -> String? {
      guard let place = words.firstIndex(of: name), words.indices.contains(place + count) else { return nil }
      return words[place + count]
    }
    guard let port = after("--port").flatMap(UInt16.init), let people = after("--person"),
      let id = after("--person", 2),
      let papers = after("--papers"), let into = after("--into"), let behind = after("--behind")
    else { return nil }
    func folder(_ path: String) -> URL { URL(filePath: path, directoryHint: .isDirectory).standardizedFileURL }
    (self.port, self.people, self.id) = (port, URL(filePath: people).standardizedFileURL, id)
    (self.papers, self.into, self.behind) = (folder(papers), folder(into), folder(behind))
  }
}

func stop(_ why: String, _ code: Int32 = 64) -> Never {
  FileHandle.standardError.write(Data((why + "\n").utf8))
  exit(code)
}

@MainActor
func openRoom() throws {
  setvbuf(stdout, nil, _IOLBF, 0)
  guard let asked = Asked(CommandLine.arguments) else {
    stop("Use: desk-room --port <n> --person <people.json> <id> --papers <folder> --into <folder> --behind <folder>")
  }
  let mac = OwnMac(behind: asked.behind, papers: asked.papers)
  guard let fence = Fence.standing else {
    let log = asked.behind.appending(path: "log.jsonl")
    if FileManager.default.fileExists(atPath: log.path) { stop("Somebody has been here already: \(log.path)", 73) }
    try FileManager.default.createDirectory(at: asked.into, withIntermediateDirectories: true)
    try mac.setUp()
    try Fence.goInside(mac, into: asked.into)
  }
  let person = try Visitor.read(asked.id, from: asked.people)
  // Before anything else asks for the application, which would make a plain one.
  Application.shared.setActivationPolicy(.prohibited)
  Theme.prepare()
  let room = try Room(person, id: asked.id, on: mac, into: asked.into, behind: asked.behind, fence: fence)
  PlainMac.takeOver(for: room)
  let door = try Door(port: asked.port) { words, reply in
    // Not a task: the app's own have to go on while one of the Mac's windows is waiting for an answer.
    RunLoop.main.perform { MainActor.assumeIsolated { room.take(words, reply) } }
    CFRunLoopWakeUp(CFRunLoopGetMain())
  }
  print("open on \(asked.port) for \(asked.id)")
  while !room.isOver { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.5)) }
  door.close()
  mac.clear()
}

do { try MainActor.assumeIsolated { try openRoom() } } catch { stop("It didn’t work: \(error)", 1) }
