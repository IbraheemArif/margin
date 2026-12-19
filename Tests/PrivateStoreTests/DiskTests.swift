import Foundation
import Testing

@testable import PrivateStore

struct DiskTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()

  init() throws { folder = try TemporaryFolder() }

  @Test func keepsEverythingForThisUserOnly() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(folder.pdf("one")), as: Work.self)
    _ = try await work.attach(Data("x".utf8), named: "x")
    work.update(Work(text: "mine"))
    try await work.flush()
    try await store.changeDetails { $0.list = [Detail(.fullName, "Ada")] }

    func mode(_ path: String) -> Int {
      var facts = stat()
      return lstat(path, &facts) == 0 ? Int(facts.st_mode & 0o7777) : -1
    }
    #expect(mode(folder.store.path()) == 0o700)
    var counted = 0
    for name in try FileManager.default.subpathsOfDirectory(atPath: folder.store.path()) {
      let path = folder.store.appending(path: name).path()
      var isFolder: ObjCBool = false
      _ = FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
      #expect(mode(path) == (isFolder.boolValue ? 0o700 : 0o600), "\(name)")
      counted += 1
    }
    // Four folders, a list, a lock, a claim and three records.
    #expect(counted == 10)
  }

  @Test func closesAFolderThatWasOpenToOthers() async throws {
    try FileManager.default.createDirectory(at: folder.store, withIntermediateDirectories: true)
    chmod(folder.store.path(), 0o755)
    _ = try await PrivateStore.manual(folder, keys)
    let mode = try FileManager.default.attributesOfItem(atPath: folder.store.path())[.posixPermissions] as? Int
    #expect(mode == 0o700)
  }

  @Test func canStillBeReadInAReadOnlyFolder() async throws {
    let file = try folder.pdf("one")
    let first = try await PrivateStore.manual(folder, keys)
    let id = try await first.keep("mine", on: file)
    try await first.changeDetails { $0.list = [Detail(.fullName, "Ada")] }
    let before = try Inside(folder).snapshot()
    let folders = ["", "records", "aside", "incoming", "claims"].map { folder.store.appending(path: $0).path() }
    for path in folders { chmod(path, 0o500) }

    let heard = Heard<SaveStatus>()
    let store = try await PrivateStore.manual(folder, keys)
    #expect(try await store.details()[.fullName] == "Ada")
    let work = try await store.resume(id, in: opened(file), as: Work.self) { heard.add($0) }
    #expect(work.restored?.text == "mine")
    work.update(Work(text: "changed"))
    await #expect(throws: StoreProblem.readOnly) { try await work.flush() }
    #expect(heard.all == [.failed(.readOnly)])
    await #expect(throws: StoreProblem.readOnly) { try await store.changeDetails { $0.list = [] } }
    await #expect(throws: StoreProblem.readOnly) { try await store.forgetEverything() }
    #expect(keys.load() != nil)
    #expect(try Inside(folder).snapshot() == before)

    // Nothing was given up: as soon as the folder is fine, the same change is saved.
    for path in folders { chmod(path, 0o700) }
    try await work.close()
    #expect(try await store.text(on: file) == "changed")
  }

  /// Two windows that were both opened while nothing could be saved. Only one of them may save when it can.
  @Test func onlyOneOfTwoWindowsSavesOnceTheFolderIsFine() async throws {
    let file = try folder.pdf("one")
    let id = try await PrivateStore.manual(folder, keys).keep("mine", on: file)
    let folders = ["", "records", "aside", "incoming", "claims"].map { folder.store.appending(path: $0).path() }
    for path in folders { chmod(path, 0o500) }
    let first = try await PrivateStore.manual(folder, keys).resume(id, in: opened(file), as: Work.self)
    let second = try await PrivateStore.manual(folder, keys).resume(id, in: opened(file), as: Work.self)
    for path in folders { chmod(path, 0o700) }
    first.update(Work(text: "first"))
    second.update(Work(text: "second"))
    try await first.flush()
    await #expect(throws: StoreProblem.openElsewhere) { try await second.flush() }
    try await first.close()
  }

  /// Permissions the app can't change: a rule that forbids to add anything. Opening has to fail then, as
  /// a second window couldn't be noticed.
  @Test func opensNothingItCannotKeepToItself() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: file)
    let claims = folder.store.appending(path: "claims").path()
    try run("/bin/chmod", "+a", "everyone deny add_file", claims)
    await #expect(throws: StoreProblem.readOnly) { _ = try await store.resume(id, in: opened(file), as: Work.self) }
    try run("/bin/chmod", "-N", claims)
    #expect(try await store.text(on: file) == "mine")
  }

  /// The mark that a document is open is deleted, as by someone who tidies up the folder.
  @Test func aDocumentStaysWithItsWindowWhenTheClaimIsDeleted() async throws {
    let file = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "one"))
    try await work.flush()
    for name in Inside(folder).names("claims") {
      try FileManager.default.removeItem(at: folder.store.appending(path: "claims/\(name)"))
    }
    work.update(Work(text: "two"))
    try await work.flush()
    let other = try await PrivateStore.manual(folder, keys)
    await #expect(throws: StoreProblem.openElsewhere) {
      _ = try await other.resume(work.document, in: opened(file), as: Work.self)
    }
    try await work.close()
    #expect(try await other.text(on: file) == "two")
  }

  @Test func saysSoWhenItCannotMakeItsFolder() async throws {
    chmod(folder.url.path(), 0o500)
    defer { chmod(folder.url.path(), 0o700) }
    await #expect(throws: StoreProblem.readOnly) { _ = try await PrivateStore.manual(folder, keys) }
    #expect(keys.load() == nil)
  }

  /// A real disk that is really full: a small disk image, made for this test.
  @Test func keepsTheLastStateWhenTheDiskIsFull() async throws {
    let image = folder.url.appending(path: "small.dmg").path()
    let mount = folder.url.appending(path: "disk")
    try run("/usr/bin/hdiutil", "create", "-size", "12m", "-fs", "APFS", "-volname", "small", "-quiet", image)
    try run("/usr/bin/hdiutil", "attach", image, "-nobrowse", "-quiet", "-mountpoint", mount.path())
    defer { try? run("/usr/bin/hdiutil", "detach", mount.path(), "-force", "-quiet") }

    var options = PrivateStore.Options()
    options.saveDelay = .seconds(3600)
    let place = mount.appending(path: "Private")
    let store = try await PrivateStore.open(at: place, keys: keys, options: options)
    let file = try folder.pdf("one")
    let work = try await store.begin(opened(file), as: Work.self)
    work.update(Work(text: "before"))
    try await work.flush()

    // Take all the space that is left.
    let filler = mount.appending(path: "filler")
    FileManager.default.createFile(atPath: filler.path(), contents: nil)
    let handle = try FileHandle(forWritingTo: filler)
    for size in [1 << 20, 1 << 16, 1 << 12] {
      while (try? handle.write(contentsOf: Data(count: size))) != nil {}
    }
    try? handle.synchronize()
    try handle.close()

    work.update(Work(text: String(repeating: "after", count: 200_000)))
    await #expect(throws: StoreProblem.diskFull) { try await work.flush() }
    await #expect(throws: StoreProblem.diskFull) { _ = try await work.attach(Data(count: 5_000_000), named: "x") }
    let incoming = try FileManager.default.contentsOfDirectory(atPath: place.appending(path: "incoming").path())
    #expect(incoming.isEmpty)
    let other = try await PrivateStore.open(at: place, keys: keys, options: options)
    #expect(try await other.documents().map(\.id) == [work.document])

    // The change is still in memory and is saved once there is space.
    try FileManager.default.removeItem(at: filler)
    try await work.close()
    let resumed = try await other.resume(work.document, in: opened(file), as: Work.self)
    #expect(resumed.restored?.text.count == 1_000_000)
  }

  private struct Failed: Error {}

  /// One file that can't be deleted doesn't keep the others, and it isn't said that nothing was deleted.
  @Test func whatCannotBeDeletedGoesTheNextTime() async throws {
    let file = try folder.pdf("one")
    let heard = Heard<SaveStatus>()
    let store = try await PrivateStore.manual(folder, keys)
    let work = try await store.begin(opened(file), as: Work.self) { heard.add($0) }
    _ = try await work.attach(Data("x".utf8), named: "x")
    work.update(Work(text: "mine"))
    try await work.flush()
    let records = folder.store.appending(path: "records").path()
    let stuck = Inside(folder).record(work.document.value.uuidString).path()
    try run("/bin/chmod", "+a", "everyone deny delete_child", records)
    for name in Inside(folder).names("records") {
      try run(
        "/bin/chmod", "+a", "everyone \(records + "/" + name == stuck ? "deny" : "allow") delete", "\(records)/\(name)")
    }

    await #expect(throws: StoreProblem.partlyForgotten(.readOnly, goesOn: true)) {
      try await store.forget(work.document)
    }
    #expect(Inside(folder).names("records") == [work.document.value.uuidString])
    #expect(try await store.documents().isEmpty)
    work.update(Work(text: "more"))
    await #expect(throws: StoreProblem.forgotten) { try await work.flush() }
    #expect(heard.all.last == .failed(.forgotten))

    try run("/bin/chmod", "-N", records)
    try run("/bin/chmod", "-N", stuck)
    let reports = Heard<Report>()
    _ = try await PrivateStore.manual(folder, keys, reports: reports)
    #expect(Inside(folder).names("records").isEmpty && reports.all.isEmpty)
  }

  private func run(_ tool: String, _ arguments: String...) throws {
    let process = Process()
    process.executableURL = URL(filePath: tool)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    let ended = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in ended.signal() }
    try process.run()
    ended.wait()
    guard process.terminationStatus == 0 else { throw Failed() }
  }

  /// Deleting needs the list to be written, and that needs space that a full disk doesn't have.
  @Test func forgetsOnAFullDisk() async throws {
    let isFull = Guarded(false)
    let store = try await PrivateStore.manual(folder, keys) {
      $0.step = { kind, _ in
        // Full until something has been deleted.
        if isFull.use({ $0 }), kind == .ledger, !Inside(folder).names("records").isEmpty {
          throw DiskError(code: ENOSPC)
        }
      }
    }
    let file = try folder.pdf("one")
    let id = try await store.keep("mine", on: file)
    isFull.use { $0 = true }
    try await store.forget(id)
    #expect(Inside(folder).names("records").isEmpty)
    #expect(try await PrivateStore.manual(folder, keys).find(opened(file)).isEmpty)
  }
}
