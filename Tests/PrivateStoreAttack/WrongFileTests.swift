import Foundation
import Testing

@testable import PrivateStore

/// Work that ends up on a file it doesn't belong to, or that is there and isn't mentioned.
struct WrongFileTests {
  let place: Place
  let files = FileManager.default

  init() throws { place = try Place() }

  /// Someone fills in a form for Anna, files it away under her name, and downloads the same blank form
  /// for Ben. The browser gives it the old name in the old place. Anna's file still exists.
  @Test func aNewCopyInTheOldPlaceIsNotTheFileThatWasMovedAway() async throws {
    let downloaded = try place.pdf("form.pdf", "the same blank form")
    let store = try await place.open()
    let annas = try await store.keep("Anna's address", on: downloaded)
    let moved = place.url.appending(path: "Anna.pdf")
    try files.moveItem(at: downloaded, to: moved)
    let bens = try place.pdf("form.pdf", "the same blank form")

    // Anna's own file is still known, so the store can tell that the new one is another file.
    guard case .same(let document) = try await store.find(opened(moved)) else {
      Issue.record("The moved file isn't found")
      return
    }
    #expect(document.id == annas)

    #expect(try await store.shown(for: bens) == nil, "Anna's work is shown on Ben's form")
    #expect(try await store.shown(for: moved) == "Anna's address", "Anna's file has lost its work")
  }

  /// Two windows on one file that has no work yet. Both save. When the file is opened again, only one
  /// of the two is offered, and nothing says that there is another.
  @Test func twoWorksOnOneFileAreBothMentioned() async throws {
    let file = try place.pdf("one.pdf", "one")
    let store = try await place.open()
    let first = try await store.begin(opened(file), as: Work.self)
    let second = try await store.begin(opened(file), as: Work.self)
    first.update(Work(text: "an hour of work"))
    try await first.close()
    second.update(Work(text: "one stray mark"))
    try await second.close()

    let match = try await store.find(opened(file))
    guard case .same(let document) = match else { return }
    #expect(
      document.id != second.document,
      "The last one saved is handed over as the only one, and the hour of work isn't mentioned")
  }
}
