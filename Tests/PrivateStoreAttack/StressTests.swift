import CryptoKit
import Foundation
import Testing

@testable import PrivateStore

private final class Here {}

/// Runs the developer tool as another process.
private struct Tool {
  let process = Process()
  private let output = Pipe()
  private let ended = DispatchGroup()

  init(_ arguments: [String]) throws {
    process.executableURL = Bundle(for: Here.self).bundleURL.deletingLastPathComponent().appending(path: "store-check")
    process.arguments = arguments
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    ended.enter()
    process.terminationHandler = { [ended] _ in ended.leave() }
    try process.run()
  }

  func finish() async -> String {
    let reader = output.fileHandleForReading
    let data = await withCheckedContinuation { done in
      DispatchQueue.global().async { done.resume(returning: reader.readDataToEndOfFile()) }
    }
    await withCheckedContinuation { done in ended.notify(queue: .global()) { done.resume() } }
    return String(decoding: data, as: UTF8.self)
  }

  /// Only while it runs: once it has ended, its number may already belong to another process.
  func kill() {
    guard process.isRunning, process.processIdentifier > 0 else { return }
    Darwin.kill(process.processIdentifier, SIGKILL)
  }
}

private struct Numbered: Codable, Sendable {
  var number: Int
  var filler = Data()
}

private let keyText = String(repeating: "42", count: 32)

@Suite(.serialized) struct StressTests {
  let place: Place
  init() throws { place = try Place() }

  /// Several processes save different documents, all are killed at random moments, and the store is
  /// opened by yet another one while they run.
  @Test func manyWritersThatAreKilledLoseNothing() async throws {
    let files = try (0..<5).map { try place.pdf("\($0).pdf", "\($0)") }
    var saves = 0
    for round in 0..<8 {
      let tools = try files.map {
        try Tool(["save-loop", place.store.path(), keyText, $0.path(), "\(round.isMultiple(of: 2) ? 1000 : 400_000)"])
      }
      for _ in 0..<6 {
        _ = try await place.open().documents()
        try await Task.sleep(for: .milliseconds(Int.random(in: 10...80)))
      }
      var promised: [Int] = []
      for tool in tools {
        tool.kill()
        promised.append(await tool.finish().split(separator: "\n").compactMap { Int($0) }.last ?? 0)
      }
      let store = try await place.open()
      for (file, number) in zip(files, promised) {
        guard let document = try await store.find(opened(file)).same.first else {
          #expect(number == 0)
          continue
        }
        let work = try await store.resume(document.id, in: opened(file), as: Numbered.self)
        try await work.close()
        let found = work.restored?.number ?? 0
        #expect(found >= number, "round \(round)")
        saves = max(saves, found)
      }
      #expect(place.reports.all.isEmpty)
    }
    #expect(saves > 20)
    #expect(place.names("incoming").isEmpty)
  }

  /// A process is killed in the middle of saving a document, and another one that is running forgets it.
  @Test func forgettingAlsoDeletesWhatAKilledProcessLeft() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let work = try await store.begin(opened(file), as: Numbered.self)
    work.update(Numbered(number: 1))
    try await work.close()
    _ = await (try Tool(["die-at", place.store.path(), keyText, file.path(), "save:document", "written", "0"])).finish()
    try await store.forget(work.document)
    #expect(place.names("records").isEmpty)
    for name in place.names("incoming") {
      let path = place.store.appending(path: "incoming/\(name)").path()
      let key = StoreKey(try #require(place.keys.load()))
      let left = try? RecordFile(path, key: key, format: .released)
      #expect(left?.header.id != work.document.value, "All of its work can still be opened with the key")
    }
  }

  /// Ten processes that all change the same record at once. None may be turned away as too late.
  @Test func tenWritersAllGetTheirTurn() async throws {
    let tools = try (0..<10).map { try Tool(["add-details", place.store.path(), keyText, "\($0)", "25"]) }
    for tool in tools {
      _ = await tool.finish()
      #expect(tool.process.terminationStatus == 0)
    }
    #expect(try await place.open().details().list.count == 250)
  }

  /// No two sealed parts may ever have the same nonce, as they all share one key.
  @Test func noNonceIsUsedTwice() async throws {
    let store = try await place.open()
    let work = try await store.begin(opened(place.pdf("one.pdf", "one")), as: Work.self)
    _ = try await work.attach(Data(count: 20 << 20), named: "zeros")
    _ = try await work.attach(Data(count: 20 << 20), named: "zeros")
    var nonces: Set<Data> = []
    var count = 0
    var seen: Set<Data> = []
    for number in 0..<150 {
      work.update(Work(text: "\(number % 2)"))
      try await work.flush()
      for name in place.names("records").map({ "records/\($0)" }) + ["index"] {
        let data = try Data(contentsOf: place.store.appending(path: name))
        guard seen.insert(Data(SHA256.hash(data: data))).inserted else { continue }
        let front = Int(data[12..<16].reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
        let body = Int(data[40..<48].reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        var offset = 96
        var sizes = [front]
        var rest = body
        while rest > 0 {
          sizes.append(min(rest, 1 << 20))
          rest -= 1 << 20
        }
        for size in sizes {
          let part = data[offset..<offset + size + 28]
          nonces.insert(Data(part.prefix(12)))
          count += 1
          offset += size + 28
        }
        #expect(offset == data.count)
      }
    }
    #expect(nonces.count == count)
  }

  /// A small file saved while a very large one is added, which the documentation says can go on. Once on
  /// the disk with the temporary folder and once on the one with the package.
  @Test(arguments: [false, true]) func savingGoesOnWhileALargeFileIsAdded(onThePackagesDisk: Bool) async throws {
    let place =
      onThePackagesDisk ? try Place(in: Bundle(for: Here.self).bundleURL.deletingLastPathComponent()) : place
    let store = try await place.open()
    let large = try await store.begin(opened(place.pdf("one.pdf", "one")), as: Work.self)
    let small = try await store.begin(opened(place.pdf("two.pdf", "two")), as: Work.self)
    small.update(Work(text: "0"))
    try await small.flush()
    let contents = Data(count: 500_000_000)
    let adding = Task { try await large.attach(contents, named: "large.pdf") }
    let isDone = Guarded(false)
    let watcher = Task {
      _ = try? await adding.value
      isDone.use { $0 = true }
    }
    var slowest = Duration.zero
    var count = 0
    while !isDone.use({ $0 }) {
      count += 1
      small.update(Work(text: "\(count)"))
      let start = ContinuousClock.now
      try await small.flush()
      slowest = max(slowest, ContinuousClock.now - start)
    }
    await watcher.value
    // If the small one had to wait, the first save would end with the large file and there would be no second. How many
    // there are says more about the disk.
    #expect(count > 1, "slowest \(slowest)")
    _ = try await adding.value
  }
}
