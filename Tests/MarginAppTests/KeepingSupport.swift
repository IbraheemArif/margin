import AppKit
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
      initialState: (kinds: [Kind](), problem: StoreProblem?.none))
    var kinds: [Kind] { state.withLock { $0.kinds } }
    func count(_ kind: Kind) -> Int { kinds.count { $0 == kind } }
    func forget() { state.withLock { $0.kinds = [] } }

    /// Makes every attempt to write fail from now on, or with nil work again.
    func fail(with problem: StoreProblem?) { state.withLock { $0.problem = problem } }

    fileprivate func began(_ kind: Kind) throws {
      try state.withLock { state in
        if let problem = state.problem { throw problem }
        state.kinds.append(kind)
      }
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
      atexit {
        for line in Thread.callStackSymbols { FileHandle.standardError.write(Data(("EXIT " + line + "\n").utf8)) }
      }
      // Nobody is there to answer an alert, so none may ever come up.
      Asking.answer = { saying in
        Issue.record("It asked: \(saying.title)")
        return true
      }
      defer {
        shelf.writes.fail(with: nil)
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

extension Sitting {
  var model: DocumentModel { hand.model }
  var state: WindowState { hand.controller.state }
  var bar: String {
    guard keeper.lasts else { return Words.current.bar.keptForNow }
    return switch model.saver.standing {
    case .nothingYet: ""
    case .keeping: Words.current.bar.keeping
    case .kept: Words.current.bar.kept
    case .failed: Words.current.bar.notKept
    }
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
