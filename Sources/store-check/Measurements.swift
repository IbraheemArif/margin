import Darwin
import Foundation
import PrivateStore

/// Prints the table in docs/storage/MEASUREMENTS.md. The targets were set before anything was measured.
struct Measurements {
  /// About what the app will keep for a page that was drawn on: strokes, and answers typed into blanks.
  struct State: Codable, Equatable, Sendable {
    struct Point: Codable, Equatable, Sendable {
      var x: Double
      var y: Double
    }

    var strokes: [[Point]]
    var answers: [String]

    init(points: Int) {
      strokes = stride(from: 0, to: points, by: 200).map { start in
        (0..<200).map { Point(x: Double(start + $0) * 0.731, y: 400 + 37 * sin(Double($0) / 11)) }
      }
      answers = (0..<50).map { "An answer to question \($0)" }
    }
  }

  private let folder: URL
  private let clock = ContinuousClock()

  init(in parent: URL) { folder = parent.appending(path: "store-check-\(UUID().uuidString)") }

  func run() async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    #if DEBUG
      say("This is a debug build, so these numbers mean nothing. Use: swift run -c release store-check measure")
    #endif
    say("| What | Measured | Target | |\n| --- | --- | --- | --- |")
    // First, because macOS only tells the most memory ever used, and nothing later uses more.
    try await largeAttachment()
    try files()
    try await saving()
    try await manyDocuments()
  }

  private func files() throws {
    for megabytes in [10, 500] {
      let data = Data(count: megabytes * 1_000_000)
      let url = folder.appending(path: "any.pdf")
      try Data("any".utf8).write(to: url)
      let times = try (0..<5).map { _ in try clock.measure { _ = try OpenedFile(url: url, contents: data) } }
      row("Recognising a file of \(megabytes) MB", times, target: megabytes == 10 ? 20 : 400)
    }
  }

  private func saving() async throws {
    let store = try await open("saving")
    let work = try await store.begin(file("a"), as: State.self)
    let typical = State(points: 4_000)

    var calls: [Duration] = []
    for _ in 0..<20_000 { calls.append(clock.measure { work.update(typical) }) }
    row("`update`, on the caller's thread, slowest 1 in 100", [percentile(calls, 0.99)], target: 0.1)
    row("`update`, on the caller's thread, slowest of 20,000", [percentile(calls, 1)], target: 1)

    for (points, count, target) in [(4_000, 50, 30.0), (100_000, 10, 250)] {
      let state = State(points: points)
      var times: [Duration] = []
      for _ in 0..<count {
        work.update(state)
        times.append(try await clock.measure { try await work.flush() })
      }
      row("Saving a drawing of \(points) points, until it is safe on disk", times, target: target)
      row("The same, the slowest of \(count)", [percentile(times, 1)], target: target * 3)
    }
    try await work.close()
    let times = try await measure(10) {
      let work = try await store.resume(work.document, in: file("a"), as: State.self)
      try await work.close()
    }
    row("Opening the drawing of 100000 points and closing it", times, target: 500)
  }

  private func manyDocuments() async throws {
    let count = 1_000
    let store = try await open("many")
    let state = State(points: 4_000)
    for number in 0..<count {
      let work = try await store.begin(file("\(number)"), as: State.self)
      work.update(state)
      try await work.close()
    }
    let wanted = try file("500")

    row("Opening a store of \(count) documents", try await measure(10) { _ = try await open("many") }, target: 100)
    var first: [Duration] = []
    for _ in 0..<5 {
      let fresh = try await open("many")
      first.append(try await clock.measure { _ = try await fresh.find(wanted) })
    }
    row("Finding a file among \(count), the first time", first, target: 100)
    _ = try await store.find(wanted)
    row(
      "Finding a file among \(count), after that", try await measure(50) { _ = try await store.find(wanted) },
      target: 10)

    guard let document = try await store.find(wanted).same.first else { fail("It wasn't found.") }
    let work = try await store.resume(document.id, in: wanted, as: State.self)
    let saves = try await measure(50) {
      work.update(state)
      try await work.flush()
    }
    row("Saving a drawing of 4000 points among \(count) documents", saves, target: 30)
    try await work.close()
    row(
      "Forgetting one of \(count) documents", [try await clock.measure { try await store.forget(document.id) }],
      target: 50)
    row("Forgetting everything", [try await clock.measure { try await store.forgetEverything() }], target: 500)
  }

  private func largeAttachment() async throws {
    let store = try await open("large")
    let work = try await store.begin(file("a"), as: State.self)
    let contents = Data(repeating: 0x5A, count: StoreLimits.attachmentBytes)
    let before = largestFootprint()
    var id: AttachmentID?
    let attach = try await clock.measure { id = try await work.attach(contents, named: "added.pdf") }
    row("Adding a file of 500 MB", [attach], target: 1_500)
    say(
      "| Extra memory for that | \(megabytes(largestFootprint() - before)) | 64 MB | \(mark(Double(largestFootprint() - before) / 1e6, 64)) |"
    )
    guard let id else { return }
    var isSame = false
    let read = try await clock.measure { isSame = try await work.attachment(id).contents.count == contents.count }
    guard isSame else { fail("It didn't come back whole.") }
    row("Reading it back", [read], target: 1_500)
    work.update(State(points: 0))
    try await work.close()
  }

  // MARK: Helpers

  private func open(_ name: String) async throws -> PrivateStore {
    var options = PrivateStore.Options()
    options.saveDelay = .seconds(3600)
    return try await PrivateStore.open(
      at: folder.appending(path: name), keys: KeyInMemory(Data(repeating: 1, count: 32)), options: options)
  }

  private func file(_ name: String) throws -> OpenedFile {
    let url = folder.appending(path: "\(name).pdf")
    let contents = Data("the contents of \(name)".utf8)
    if !FileManager.default.fileExists(atPath: url.path()) { try contents.write(to: url) }
    return try OpenedFile(url: url, contents: contents)
  }

  private func measure(_ count: Int, _ body: () async throws -> Void) async throws -> [Duration] {
    var times: [Duration] = []
    for _ in 0..<count { times.append(try await clock.measure { try await body() }) }
    return times
  }

  private func percentile(_ times: [Duration], _ part: Double) -> Duration {
    let sorted = times.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))]
  }

  private func row(_ what: String, _ times: [Duration], target: Double) {
    let median = percentile(times, 0.5) / .milliseconds(1)
    say("| \(what) | \(milliseconds(median)) | \(milliseconds(target)) | \(mark(median, target)) |")
  }

  private func mark(_ value: Double, _ target: Double) -> String { value <= target ? "" : "missed" }

  private func milliseconds(_ value: Double) -> String {
    value < 0.001 ? "under 0.001 ms" : String(format: value < 1 ? "%.3f ms" : value < 10 ? "%.1f ms" : "%.0f ms", value)
  }

  private func megabytes(_ bytes: UInt64) -> String { String(format: "%.0f MB", Double(bytes) / 1e6) }

  private func largestFootprint() -> UInt64 {
    var usage = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &usage) {
      $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
    }
    return result == 0 ? usage.ri_lifetime_max_phys_footprint : 0
  }
}
