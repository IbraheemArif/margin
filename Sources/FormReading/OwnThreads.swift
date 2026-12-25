import Foundation
import os

/// Threads that no task runs on, for work that waits for something on the spot, such as for Vision or a disk.
///
/// Vision does part of its work on the threads that Swift runs tasks on. There is one for each core, so a handful of
/// scans read on them at the same time would hold them all, each waiting for work that none of them can do any more.
/// Nothing in the app would go on after that, not even saving.
package struct OwnThreads: Sendable {
  /// Has some work done on a thread, at once or when it is its turn.
  package typealias Start = @Sendable (QualityOfService, _ work: @escaping @Sendable () -> Void) -> Void
  private let start: Start

  /// - Parameter atOnce: How many of them work at the same time. The others wait for their turn, and hold nothing.
  package init(_ name: String, atOnce: Int) {
    let queue = OperationQueue()
    queue.name = name
    queue.maxConcurrentOperationCount = atOnce
    self.init { quality, work in
      let operation = BlockOperation(block: work)
      operation.qualityOfService = quality
      queue.addOperation(operation)
    }
  }

  package init(_ start: @escaping Start) { self.start = start }

  /// Who waits for the answer, until the work begins.
  private struct Turn<Answer: Sendable>: Sendable {
    var waiting: CheckedContinuation<Answer, any Error>?
    var isCancelled = false

    mutating func begin() -> CheckedContinuation<Answer, any Error>? {
      defer { waiting = nil }
      return waiting
    }
  }

  /// Does some work when it is its turn. Whoever is cancelled before that doesn't have to wait for it. Once the work
  /// has begun, this only returns when it is over, because the page is in use until then.
  package func run<Answer: Sendable>(
    _ work: @escaping @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> Answer
  ) async throws -> Answer {
    let turn = OSAllocatedUnfairLock(initialState: Turn<Answer>())
    let priority = Task.currentPriority
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { waiting in
        let isTooLate = turn.withLock { turn in
          if !turn.isCancelled { turn.waiting = waiting }
          return turn.isCancelled
        }
        if isTooLate { return waiting.resume(throwing: CancellationError()) }
        start(priority > .medium ? .userInitiated : priority < .medium ? .utility : .default) {
          guard let waiting = turn.withLock({ $0.begin() }) else { return }
          waiting.resume(with: autoreleasepool { Result { try work { turn.withLock { $0.isCancelled } } } })
        }
      }
    } onCancel: {
      let waiting = turn.withLock { turn in
        turn.isCancelled = true
        return turn.begin()
      }
      waiting?.resume(throwing: CancellationError())
    }
  }
}
