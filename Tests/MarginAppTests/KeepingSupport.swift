import AppKit
import CryptoKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing
import os

@testable import MarginApp
@testable import PrivateStore

/// Every test of a whole app on a real store, one after another like all that work a window. The
/// store is always in a folder of the test, and its key only in memory.
@MainActor
final class Shelf {
  let files: SampleFiles
  var place: StorePlace
  /// What the store writes: `document`, `attachment` and so on.
  let writes = Writes()
  private var open: Sitting?

  final class Writes: Sendable {
    private let state = OSAllocatedUnfairLock(
      initialState: (kinds: [Kind](), problem: StoreProblem?.none, pause: UInt32(0)))
    var kinds: [Kind] { state.withLock { $0.kinds } }
    func count(_ kind: Kind) -> Int { kinds.count { $0 == kind } }
    func forget() { state.withLock { $0.kinds = [] } }

    /// Makes every attempt to write fail from now on, or with nil work again.
    func fail(with problem: StoreProblem?) { state.withLock { $0.problem = problem } }

    /// Makes every one take this long from now on.
    func slowDown(by microseconds: UInt32) { state.withLock { $0.pause = microseconds } }

    fileprivate func began(_ kind: Kind) throws {
      let pause = try state.withLock { state in
        if let problem = state.problem { throw problem }
        state.kinds.append(kind)
        return state.pause
      }
      if pause > 0 { usleep(pause) }
    }
  }

  init() throws {
    files = try SampleFiles()
    place = StorePlace(in: files.folder)
    place.options.step = { [writes] kind, step in
      if step == .created { try writes.began(kind) }
    }
  }

  /// Opens the app. The one before has to have quit.
  func sit() -> Sitting {
    let sitting = Sitting(at: place)
    open = sitting
    return sitting
  }

  /// Does something with the whole app, from the run loop and not from a task.
  static func work(_ work: @escaping @MainActor (Shelf) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let shelf = try Shelf()
      // Nobody is there to answer an alert, so none may ever come up.
      Asking.answer = { saying in
        Issue.record("It asked: \(saying.title)")
        return true
      }
      defer {
        shelf.writes.fail(with: nil)
        shelf.writes.slowDown(by: 0)
        Asking.answer = { _ in true }
        shelf.open?.quit()
        Asking.answer = nil
        shelf.files.delete()
      }
      try work(shelf)
    }
  }

  /// Does something to the store itself while the app isn't running.
  @discardableResult
  func inStore<Answer: Sendable>(
    _ work: @escaping @MainActor (PrivateStore) async throws -> Answer
  ) throws -> Answer {
    var answer: Result<Answer, any Error>?
    let place = place
    Task {
      do {
        let store = try await PrivateStore.open(
          at: place.folder, keys: place.keys, options: place.options)
        answer = .success(try await work(store))
      } catch { answer = .failure(error) }
    }
    while answer == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    return try #require(answer).get()
  }

  func copy(_ file: URL, to name: String) throws -> URL {
    let copy = files.folder.appending(path: name)
    try FileManager.default.copyItem(at: file, to: copy)
    return copy
  }
}

extension Shelf {
  /// Every work in the store as text, read by someone who only has the folder and the key.
  private func works() throws -> [String] {
    try inStore { store in
      var works: [String] = []
      for document in try await store.documents() {
        guard let state = try? await store.glance(at: document.id, as: WorkState.self) else { continue }
        works.append(String(decoding: try JSONEncoder().encode(state.work), as: UTF8.self))
      }
      return works
    }
  }

  func isKept(_ mark: Mark.ID) throws -> Bool { try works().contains { $0.contains(mark.uuidString) } }

  /// Puts the same bytes in the place of a file as another one, as a service that syncs does.
  func writeAnew(_ file: URL) throws {
    let new = files.folder.appending(path: UUID().uuidString)
    try Data(contentsOf: file).write(to: new)
    #expect(rename(new.path, file.path) == 0)
  }

  /// What is in one of the store's folders.
  func names(_ folder: String) -> [String] {
    let path = place.folder.appending(path: folder).path
    return (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
  }
}

/// A Keychain that says no until it is told otherwise, and counts how often it was asked.
final class LateKeys: KeyKeeper {
  private let real: any KeyKeeper
  private let state = OSAllocatedUnfairLock(initialState: (refuses: true, asked: 0))
  /// Whether it can't delete the key either.
  private let holdsOn: Bool

  init(_ real: any KeyKeeper, holdsOn: Bool = false) { (self.real, self.holdsOn) = (real, holdsOn) }

  var asked: Int { state.withLock { $0.asked } }
  func agree() { state.withLock { $0.refuses = false } }

  private func ask() throws {
    let refuses = state.withLock { state in
      state.asked += 1
      return state.refuses
    }
    if refuses { throw StoreProblem.keyRefused }
  }

  func load() throws -> SymmetricKey? {
    try ask()
    return try real.load()
  }
  func create() throws -> SymmetricKey {
    try ask()
    return try real.create()
  }
  func delete() throws {
    if holdsOn { throw StoreProblem.keychainFailed(-1) }
    try real.delete()
  }
  func putBack(_ key: SymmetricKey) throws -> Bool { try real.putBack(key) }
}

extension Sitting {
  var model: DocumentModel { hand.model }
  var state: WindowState { hand.controller.state }
  var bar: String { model.saver.status }
  /// Everything that is said in any window at this moment.
  var said: [MarginMessage] {
    windows.all.flatMap { window in
      window.state.notices.map(\.message) + [window.model?.message].compactMap { $0 }
    }
  }

  /// Does something slow and goes on when it is over. Returns what it threw.
  @discardableResult
  func finish(_ work: @escaping @MainActor () async throws -> Void) -> (any Error)? {
    var result: Result<Void, any Error>?
    Task {
      do { result = .success(try await work()) } catch { result = .failure(error) }
    }
    hand.wait(15) { result != nil }
    if case .failure(let error) = result { return error }
    return nil
  }

  @discardableResult
  func waitUntilKept(_ most: Double = 10) -> Bool {
    hand.wait(most) { model.saver.standing == .kept }
  }

  /// Reads something from the store while the window goes on.
  func ask<Answer: Sendable>(_ question: @escaping @MainActor (any WorkKeeping) async throws -> Answer)
    throws -> Answer
  {
    var answer: Result<Answer, any Error>?
    Task {
      do { answer = .success(try await question(keeper.work)) } catch { answer = .failure(error) }
    }
    hand.wait { answer != nil }
    return try #require(answer).get()
  }

  var documents: [Document] {
    get throws { try ask { try await $0.documents() } }
  }

  /// Draws a box somewhere on the first page, and returns which one it is.
  @discardableResult
  func drawBox(_ x: CGFloat = 100, on hand: Hand? = nil) -> Mark.ID {
    let hand = hand ?? self.hand
    let box = Mark.box(CGRect(x: x, y: 200, width: 80, height: 40))
    hand.model.add(box, to: hand.model.packet.pages[0].id)
    return box.id
  }
}

extension Hand {
  func boxes(_ page: Int = 0) -> [Mark.ID] { model.packet.pages[page].marks.map(\.id) }
}
