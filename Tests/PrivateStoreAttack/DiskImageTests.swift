import Foundation
import Testing

@testable import PrivateStore

/// Real small disks.
@Suite(.serialized) struct DiskImageTests {
  let place: Place
  init() throws { place = try Place() }

  private struct Failed: Error {}

  private func run(_ arguments: String...) throws {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/hdiutil")
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    try process.run()
    ended.wait()
    guard process.terminationStatus == 0 else { throw Failed() }
  }

  /// Two memory sticks with the same name, one after the other, with the same blank form on both.
  @Test(arguments: ["ExFAT", "MS-DOS FAT32", "HFS+", "APFS"])
  func aFormOnAnotherStickIsAnotherFile(_ system: String) async throws {
    let mount = place.url.appending(path: "STICK")
    let store = try await place.open()
    let form = mount.appending(path: "form.pdf")
    for owner in ["annas", "bens"] {
      let image = place.url.appending(path: "\(owner).dmg").path()
      try run("create", "-size", "40m", "-fs", system, "-volname", "STICK", "-quiet", image)
      try run("attach", image, "-nobrowse", "-quiet", "-mountpoint", mount.path())
      defer { try? run("detach", mount.path(), "-force", "-quiet") }
      try Data("the same blank form".utf8).write(to: form)
      if owner == "annas" {
        try await store.keep("Anna's address", on: form)
      } else {
        #expect(try await store.shown(for: form) == nil, "Anna's work is shown on Ben's stick")
      }
    }
  }

  /// Fills a disk and frees it again, over and over, in the middle of saves. What was last called
  /// saved has to be there every time, and nothing may look damaged.
  @Test func aDiskThatKeepsFillingUpLosesNothingThatWasSaved() async throws {
    let mount = place.url.appending(path: "disk")
    let image = place.url.appending(path: "small.dmg").path()
    try run("create", "-size", "14m", "-fs", "APFS", "-volname", "small", "-quiet", image)
    try run("attach", image, "-nobrowse", "-quiet", "-mountpoint", mount.path())
    defer { try? run("detach", mount.path(), "-force", "-quiet") }

    let folder = mount.appending(path: "Private")
    let reports = Heard<Report>()
    var options = PrivateStore.Options()
    options.saveDelay = .seconds(3600)
    let store = try await PrivateStore.open(at: folder, keys: place.keys, options: options) { reports.add($0) }
    let file = try place.pdf("one.pdf", "one")
    let work = try await store.begin(opened(file), as: Work.self)
    var last = 0
    var failures = 0
    let filler = mount.appending(path: "filler")
    for round in 1...60 {
      let size = Int.random(in: 1...800_000)
      work.update(Work(text: "\(round) " + String(repeating: "x", count: size)))
      if round.isMultiple(of: 3) {
        FileManager.default.createFile(atPath: filler.path(), contents: nil)
        let handle = try FileHandle(forWritingTo: filler)
        for size in [1 << 20, 1 << 14] { while (try? handle.write(contentsOf: Data(count: size))) != nil {} }
        try? handle.synchronize()
        try handle.close()
        let end = Int.random(in: 0...1_000_000)
        truncate(filler.path(), off_t(max(0, (try Data(contentsOf: filler).count) - end)))
      }
      do {
        try await work.flush()
        last = round
      } catch {
        failures += 1
        #expect(error as? StoreProblem == .diskFull, "\(error)")
      }
      if round.isMultiple(of: 3) {
        let other = try await PrivateStore.open(at: folder, keys: place.keys, options: options) { reports.add($0) }
        let key = StoreKey(try #require(place.keys.load()))
        let record = folder.appending(path: "records/\(work.document.value.uuidString)").path()
        let body = try RecordFile(record, key: key, format: .released).body()
        let state = try JSONSerialization.jsonObject(with: body) as? [String: [String: String]]
        let found = Int(state?["state"]?["text"]?.prefix { $0 != " " } ?? "") ?? 0
        #expect(found >= last, "round \(round)")
        #expect(try await other.documents().count == 1)
        try? FileManager.default.removeItem(at: filler)
      }
    }
    #expect(reports.all.isEmpty)
    #expect(failures > 0)
  }
}
