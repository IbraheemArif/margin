import Foundation
import Testing

@testable import MarginApp

@Suite("Work that others help with")
struct HelpedWorkTests {
  private struct Fault: Error {}
  private static func thread() -> UInt { UInt(bitPattern: pthread_self()) }

  @Test("Every result comes once and in its turn, however many help", arguments: [0, 1, 3, 40])
  func order(helpers: Int) async throws {
    for count in [0, 1, 2, 7, 300] {
      var taken: [Int] = []
      try await HelpedWork.each(of: count, helpers: helpers) { index in
        if index % 5 == 0 { await Task.yield() }
        return index * index
      } take: { index, made in
        #expect(made == index * index)
        taken.append(index)
      }
      #expect(taken == Array(0..<count))
    }
  }

  /// As in the middle of a long copy: every thread that tasks share is held by somebody else.
  @Test("It is done also if nobody has time to help, and a single page is done on the spot")
  func alone() async throws {
    var threads: Set<UInt> = []
    let before = Self.thread()
    try await HelpedWork.each(of: 1, helpers: 5) { _ in
      Self.thread()
    } take: {
      threads.insert($1)
    }
    #expect(threads == [before])
    try await HelpedWork.each(of: 50, helpers: 0) { _ in
      Self.thread()
    } take: {
      threads.insert($1)
    }
    #expect(threads == [before])
  }

  @Test("A fault ends it, and nothing is taken after that")
  func fault() async {
    var taken: [Int] = []
    await #expect(throws: Fault.self) {
      try await HelpedWork.each(of: 100, helpers: 4) { index in
        if index == 20 { throw Fault() }
        return index
      } take: { index, _ in
        taken.append(index)
      }
    }
    #expect(taken == Array(0..<20))
  }

  /// How long that takes in seconds says more about what else the Mac does, so the pages are counted that somebody still
  /// begins after it.
  @Test("Whoever is called off stops, also while somebody else is at the page that is waited for", arguments: [0, 4])
  func stopping(helpers: Int) async throws {
    let (begun, isOff) = (Counter(), Counter())
    let task = Task.detached {
      try await HelpedWork.each(of: 100_000, helpers: helpers) { index in
        begun.add(1)
        // A page that takes a while, and doesn't ask whether anybody still wants it. It holds none of the threads that
        // tasks share: on a Mac with three of them nobody could call it off until all pages were done.
        await withCheckedContinuation { goOn in
          DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(2)) { goOn.resume() }
        }
        return index
      } take: { _, _ in
      }
    }
    while begun.add(0) < 20 { try await Task.sleep(for: .milliseconds(2)) }
    task.cancel()
    isOff.add(begun.add(0))
    await #expect(throws: CancellationError.self) { try await task.value }
    // Each of them is at one page, and can have begun another just before.
    let atEnd = begun.add(0)
    #expect(atEnd - isOff.add(0) <= (helpers + 1) * 2 + 2)
    try await Task.sleep(for: .milliseconds(50))
    #expect(begun.add(0) - atEnd <= helpers + 1, "somebody goes on")
  }

  @Test("No more than a few results wait for their turn")
  func room() async throws {
    let count = Counter()
    var most = 0
    try await HelpedWork.each(of: 200, helpers: 3) { index in
      count.add(1)
      return index
    } take: { _, _ in
      most = max(most, count.add(-1) + 1)
    }
    // Twice as many as there are at work.
    #expect(most <= 8 + 4)
  }
}

private final class Counter: @unchecked Sendable {
  private let lock = NSLock()
  private var value = 0
  @discardableResult
  func add(_ change: Int) -> Int {
    lock.withLock {
      value += change
      return value
    }
  }
}
