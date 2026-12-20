import Foundation
import Testing

@testable import PrivateStore

struct MatchTests {
  let folder: TemporaryFolder
  let keys = KeyInMemory()
  let files = FileManager.default

  init() throws { folder = try TemporaryFolder() }

  private func url(_ name: String) -> URL { folder.url.appending(path: name) }

  @Test func findsNothingForANewFile() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    try await store.keep("mine", on: folder.pdf("one", as: "one.pdf"))
    #expect(try await store.find(opened(folder.pdf("two", as: "two.pdf"))).isEmpty)
  }

  @Test func findsAFileAgainAfterItWasRenamedAndMoved() async throws {
    let original = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)
    try files.moveItem(at: original, to: url("renamed.pdf"))
    #expect(try await store.find(opened(url("renamed.pdf"))).same.map(\.id) == [id])

    try files.createDirectory(at: url("sub"), withIntermediateDirectories: true)
    try files.moveItem(at: url("renamed.pdf"), to: url("sub/renamed.pdf"))
    let again = try await PrivateStore.manual(folder, keys)
    #expect(try await again.find(opened(url("sub/renamed.pdf"))).same.map(\.id) == [id])
    #expect(try await again.text(on: url("sub/renamed.pdf")) == "mine")
    // Opening it there updated the name and the place.
    #expect(try await again.documents().first?.name == "renamed.pdf")
    #expect(
      try await again.documents().first?.locate()?.resolvingSymlinksInPath().path() == url("sub/renamed.pdf").path())
  }

  /// Another file with the same contents in the same place. It can be the same form downloaded again for
  /// someone else, after the first one was filed away or deleted, so nobody's answers are shown on it
  /// before someone was asked.
  @Test(arguments: ["written again", "deleted first"])
  func asksAboutANewFileInTheOldPlace(_ how: String) async throws {
    let original = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)
    if how == "deleted first" { try files.removeItem(at: original) }
    try Data("one".utf8).write(to: original, options: .atomic)
    #expect(try await store.find(opened(original)).sameContents.map(\.id) == [id])
    #expect(try await store.text(on: original) == nil)

    // One answer is enough.
    try await store.resume(id, in: opened(original), as: Work.self).close()
    #expect(try await store.text(on: original) == "mine")
  }

  /// Opened in two windows before there was any work on it, and saved in both.
  @Test func mentionsEveryWorkOnOneFile() async throws {
    let file = try folder.pdf("form")
    let copy = url("copy.pdf")
    try files.copyItem(at: file, to: copy)
    let store = try await PrivateStore.manual(folder, keys)
    let first = try await store.keep("first", on: file)
    #expect(try await store.find(opened(file)).same.map(\.id) == [first])
    let second = try await store.keep("second", on: file)
    #expect(try await store.find(opened(file)).same.map(\.id) == [second, first])
    // The copy isn't that file, whichever of the two is meant.
    #expect(try await store.find(opened(copy)).sameContents.map(\.id) == [second, first])
    try await store.forget(second)
    #expect(try await store.text(on: file) == "first")
  }

  /// The same blank form for two people. Showing one person's answers on the other's would be the
  /// worst thing this could do.
  @Test func neverTakesACopyForTheOriginal() async throws {
    let hers = try folder.pdf("form", as: "hers.pdf")
    let his = url("his.pdf")
    try files.copyItem(at: hers, to: his)
    let store = try await PrivateStore.manual(folder, keys)
    let herWork = try await store.keep("hers", on: hers)
    #expect(try await store.find(opened(his)).sameContents.map(\.id) == [herWork])

    let hisWork = try await store.keep("his", on: his)
    #expect(try await store.find(opened(hers)).same.map(\.id) == [herWork])
    #expect(try await store.find(opened(his)).same.map(\.id) == [hisWork])
    #expect(try await store.text(on: hers) == "hers")

    // Also once hers is gone and another copy turns up.
    try files.removeItem(at: hers)
    let third = try folder.pdf("form", as: "third.pdf")
    let found = try await store.find(opened(third)).sameContents.map(\.id)
    #expect(Set(found) == [herWork, hisWork])
  }

  @Test func noticesThatTheContentsChanged() async throws {
    let original = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)

    // Changed in place, which keeps the file, and replaced, which makes a new one under the name.
    let handle = try FileHandle(forWritingTo: original)
    try handle.write(contentsOf: Data("ONE".utf8))
    try handle.close()
    #expect(try await store.find(opened(original)).changed.map(\.id) == [id])
    try Data("another document".utf8).write(to: original, options: .atomic)
    let changed = try opened(original)
    #expect(try await store.find(changed).changed.map(\.id) == [id])

    await #expect(throws: StoreProblem.contentsChanged) {
      _ = try await store.resume(id, in: changed, as: Work.self)
    }
    // New work on the new contents, next to the old work.
    let second = try await store.keep("new", on: original)
    #expect(second != id)
    #expect(try await store.find(opened(original)).same.map(\.id) == [second])
    #expect(try await store.documents().count == 2)

    // Back to the old contents, back to the old work, as soon as someone says that it is the same file.
    try Data("one".utf8).write(to: original, options: .atomic)
    #expect(try await store.find(opened(original)).sameContents.map(\.id) == [id])
  }

  /// What is known doesn't hide the rest. Only the app can tell which of it was ever worked on, or asked about.
  @Test func tellsOfEveryWorkThatMayBelongToAFile() async throws {
    let file = try folder.pdf("version 1")
    let copy = url("copy.pdf")
    try files.copyItem(at: file, to: copy)
    let store = try await PrivateStore.manual(folder, keys)
    let first = try await store.keep("first", on: file)
    try Data("version 2".utf8).write(to: file)
    let second = try await store.keep("second", on: file)
    try Data("version 3".utf8).write(to: file)
    #expect(try await store.find(opened(file)).changed.map(\.id) == [second, first], "the last one saved first")

    try Data("version 1".utf8).write(to: file)
    let onCopy = try await store.keep("on the copy", on: copy)
    let match = try await store.find(opened(file))
    #expect(match.same.map(\.id) == [first])
    #expect(match.sameContents.map(\.id) == [onCopy])
    #expect(match.changed.map(\.id) == [second])
  }

  /// Most apps write a new file and put it in the place of the old one. So another number doesn't mean that it is
  /// another document, and the same place doesn't mean that it is the same one.
  @Test func aNewVersionOftenIsAnotherFile() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("version 1")
    try await store.keep("mine", on: file)
    let before = try #require(try await store.documents().first)
    try Data("version 2".utf8).write(to: file, options: .atomic)
    try await store.keep("more", on: file)
    let after = try #require(try await store.documents().first)
    #expect(!before.isSameFile(as: after) && before.isInSamePlace(as: after))
    #expect(try !before.isSameFile(as: opened(file)) && !before.holdsTheSame(as: opened(file)))
    try files.moveItem(at: file, to: url("filed.pdf"))
    try await store.resume(after.id, in: opened(url("filed.pdf")), as: Work.self).close()
    let filed = try #require(try await store.documents().first)
    #expect(filed.isSameFile(as: after) && !filed.isInSamePlace(as: before))
  }

  /// Nora's form is filed away, and the next one is downloaded under the same name. It made room, and is not an older
  /// state of that one. One that was deleted or thrown away is.
  @Test(arguments: ["filed.pdf", ".Trash/form.pdf", nil]) func aFileThatLiesElsewhereByNowOnlyMadeRoom(
    _ place: String?
  ) async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("form")
    let noras = try await store.keep("Nora", on: file)
    if let place {
      try files.createDirectory(at: url(".Trash"), withIntermediateDirectories: true)
      try files.moveItem(at: file, to: url(place))
    } else {
      try files.removeItem(at: file)
    }
    try Data("the next form".utf8).write(to: file)
    let olives = try await store.keep("Olive", on: file)
    let all = try await store.documents()
    let (old, new) = (try #require(all.first { $0.id == noras }), try #require(all.first { $0.id == olives }))
    #expect(new.isInSamePlace(as: old) == (place != "filed.pdf"))
  }

  /// A bookmark goes by the place first. So whether the first file can still be found doesn't tell whether the one that is
  /// open now is a copy of it.
  @Test func aFileThatWasFiledAwayIsFoundUnlessAnotherLiesInItsPlace() async throws {
    let store = try await PrivateStore.manual(folder, keys)
    let file = try folder.pdf("form")
    try await store.keep("hers", on: file)
    let document = try #require(try await store.documents().first)
    try files.moveItem(at: file, to: url("filed.pdf"))
    #expect(document.locate()?.lastPathComponent == "filed.pdf")
    _ = try folder.pdf("form")
    #expect(document.locate()?.lastPathComponent == "a.pdf")
  }

  @Test func noticesASingleChangedByte() async throws {
    var contents = Data(repeating: 7, count: 20_000_000)
    let original = url("large.pdf")
    try contents.write(to: original)
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)
    contents[19_999_999] = 8
    try contents.write(to: original)
    #expect(try await store.find(opened(original)).changed.map(\.id) == [id])
  }

  @Test func prefersTheFileItselfOverItsOldPlace() async throws {
    let first = try folder.pdf("form", as: "first.pdf")
    let second = try folder.pdf("form", as: "second.pdf")
    let store = try await PrivateStore.manual(folder, keys)
    let firstWork = try await store.keep("first", on: first)
    let secondWork = try await store.keep("second", on: second)
    // The two change names.
    try files.moveItem(at: first, to: url("x"))
    try files.moveItem(at: second, to: first)
    try files.moveItem(at: url("x"), to: second)
    #expect(try await store.find(opened(first)).same.map(\.id) == [secondWork])
    #expect(try await store.find(opened(second)).same.map(\.id) == [firstWork])
  }

  @Test func sameNameOnAnotherDiskIsAnotherPlace() throws {
    var here = try opened(folder.pdf("form")).place
    var there = here
    there.volume = UUID().uuidString
    there.file = 1
    #expect(!here.isSamePath(as: there))
    #expect(!here.isSameFile(as: there))
    here.volume = nil
    here.file = nil
    #expect(here.isSamePath(as: there))
    #expect(!here.isSameFile(as: here))
  }

  @Test func goesThroughLinks() async throws {
    let original = try folder.pdf("one")
    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)
    try files.createSymbolicLink(at: url("link.pdf"), withDestinationURL: original)
    #expect(try await store.find(opened(url("link.pdf"))).same.map(\.id) == [id])
  }

  @Test func stopsReadingWhenItIsCancelled() async throws {
    let contents = Data(count: 64_000_000)
    let file = try folder.pdf("one")
    let task = Task {
      while !Task.isCancelled { await Task.yield() }
      return try OpenedFile(url: file, contents: contents)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { _ = try await task.value }
  }

  /// The promise the whole app makes: the person's file is never written to.
  @Test func neverTouchesTheOriginal() async throws {
    struct Facts: Equatable {
      var contents: Data
      var inode: UInt64
      var changed: [Int]
      var flags: UInt32
      var mode: UInt16
      var attributes: Int

      init(_ url: URL) throws {
        var facts = stat()
        #expect(stat(url.path(), &facts) == 0)
        inode = facts.st_ino
        changed = [
          facts.st_mtimespec.tv_sec, facts.st_mtimespec.tv_nsec, facts.st_ctimespec.tv_sec, facts.st_ctimespec.tv_nsec,
        ]
        flags = facts.st_flags
        mode = facts.st_mode
        attributes = listxattr(url.path(), nil, 0, 0)
        contents = try Data(contentsOf: url)
      }
    }
    let original = try folder.pdf("one")
    #expect(chmod(original.path(), 0o400) == 0)
    let before = try Facts(original)

    let store = try await PrivateStore.manual(folder, keys)
    let id = try await store.keep("mine", on: original)
    #expect(try await store.text(on: original) == "mine")
    _ = try await store.documents().first?.locate()
    let copy = try await store.begin(opened(original), copying: id, as: Work.self)
    _ = try await copy.attach(Data("x".utf8), named: "x.pdf")
    try await copy.close()
    try await store.forget(id)
    try await store.forgetEverything()
    #expect(try Facts(original) == before)
  }
}
