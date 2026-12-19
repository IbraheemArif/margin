import Foundation
import os

/// Where pages are read: on threads that no task runs on.
///
/// Vision does part of its work on the threads that Swift runs tasks on. There is one for each core, so a handful of
/// scans read on them at the same time would hold them all, each waiting for work that none of them can do any more.
package enum ReadingQueue {
  private static let queue: OperationQueue = {
    let queue = OperationQueue()
    queue.name = "FormReading"
    // Vision uses several cores for each scan, and the picture of one takes up to 60 MB.
    queue.maxConcurrentOperationCount = 4
    return queue
  }()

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
  package static func run<Answer: Sendable>(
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
        let operation = BlockOperation {
          guard let waiting = turn.withLock({ $0.begin() }) else { return }
          waiting.resume(with: autoreleasepool { Result { try work { turn.withLock { $0.isCancelled } } } })
        }
        operation.qualityOfService = priority > .medium ? .userInitiated : priority < .medium ? .utility : .default
        queue.addOperation(operation)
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
