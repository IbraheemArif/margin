import AppKit
import DeskKit
import Foundation

/// A room as a process of its own, and somebody in it who says one thing after another.
final class OpenRoom: Sendable {
  struct Failed: Error { let why: String }

  let folder: URL
  let papers: URL
  private let id: String
  private let port: Int
  // Only started and stopped, one after the other.
  private let process = Process()
  // `waitUntilExit` waits with a run loop, and on the threads that tests run on it can wait forever.
  private let ended = DispatchGroup()

  /// - Parameter person: How they are, as in the file with the people.
  init(_ id: String = "somebody", person: String = #"{"shaky":0,"slips":0,"patience":100000}"#, papers: URL? = nil)
    async throws
  {
    self.id = id
    port = Int.random(in: 20_000..<60_000)
    folder = URL.temporaryDirectory.appending(path: "room-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let papers { self.papers = papers } else { self.papers = try Self.makePapers(in: folder) }
    let people = folder.appending(path: "people.json")
    try Data("{\"\(id)\":\(person)}".utf8).write(to: people)
    process.executableURL = Bundle(for: OpenRoom.self).bundleURL.deletingLastPathComponent().appending(
      path: "desk-room")
    process.arguments = [
      "--port", "\(port)", "--person", people.path, id, "--papers", self.papers.path, "--into", see.path, "--behind",
      behind.path,
    ]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle(forWritingAtPath: "/dev/null")
    ended.enter()
    process.terminationHandler = { [ended] _ in ended.leave() }
    try process.run()
    for _ in 0..<300 {
      if (try? await say("nothing")) != nil { return }
      guard process.isRunning else { throw Failed(why: "It closed with \(process.terminationStatus).") }
      try await Task.sleep(for: .milliseconds(100))
    }
    throw Failed(why: "It never opened.")
  }

  private static func makePapers(in folder: URL) throws -> URL {
    let files = try SampleFiles()
    defer { files.delete() }
    let papers = folder.appending(path: "papers", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: papers, withIntermediateDirectories: true)
    for file in [files.form, files.agreement] {
      try FileManager.default.copyItem(at: file, to: papers.appending(path: file.lastPathComponent))
    }
    try "Please sign the second page.\nToday if you can.\n".write(
      to: papers.appending(path: "Note.txt"), atomically: true, encoding: .utf8)
    return papers
  }

  var see: URL { folder.appending(path: "see", directoryHint: .isDirectory) }
  var behind: URL { folder.appending(path: "behind", directoryHint: .isDirectory) }

  /// Says it, and returns the answer.
  @discardableResult
  func say(_ words: String...) async throws -> String {
    guard let place = URL(string: "http://127.0.0.1:\(port)") else { throw Failed(why: "There is no such place.") }
    var request = URLRequest(url: place, timeoutInterval: 60)
    request.httpMethod = "POST"
    request.httpBody = try JSONEncoder().encode([id] + words)
    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [:]
    return String(decoding: try await URLSession(configuration: configuration).data(for: request).0, as: UTF8.self)
  }

  /// Every line of the log.
  func log() throws -> [[String: Any]] {
    try String(contentsOf: behind.appending(path: "log.jsonl"), encoding: .utf8).split(separator: "\n").compactMap {
      try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
    }
  }

  func last(_ name: String) throws -> Any? { try log().last { $0["do"] != nil }?[name] }

  /// The last picture of the whole screen, as it really was.
  func sharp() throws -> Data {
    let all = try FileManager.default.contentsOfDirectory(at: behind, includingPropertiesForKeys: nil)
    guard let last = all.filter({ $0.pathExtension == "png" }).max(by: { $0.path < $1.path }) else {
      throw Failed(why: "There is no picture.")
    }
    return try Data(contentsOf: last)
  }

  func waitUntilClosed() async throws {
    for _ in 0..<200 where process.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    guard !process.isRunning else { throw Failed(why: "It is still open.") }
  }

  /// Looks until some words are on the picture, however long a busy Mac takes for that.
  func see(_ words: String) async throws {
    for _ in 0..<60 {
      try await say("look")
      if try await Eye.find(words, in: sharp()) != nil { return }
      try await Task.sleep(for: .milliseconds(500))
    }
    throw Failed(why: "“\(words)” never came.")
  }

  func close() {
    if process.isRunning { process.terminate() }
    ended.wait()
    try? FileManager.default.removeItem(at: folder)
  }
}
