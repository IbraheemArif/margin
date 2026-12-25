import FormReading
import Foundation
import MarginCore
import os

/// Threads for whatever waits for a disk of the person's.
///
/// A server that is gone, a file that is still in the cloud or a stick that is dying says nothing for minutes or for
/// good, and macOS never calls off whoever asked it. So everything that touches a file that somebody chose is done here:
/// not on the main thread, where the window would stand still, and not on the threads that tasks run on. There is one of
/// those for each core, and if disks held them all nothing would go on any more, not even saving or quitting.
///
/// They are threads of their own and none of a queue, because macOS gives no more than 64 to all queues of an app. One
/// that never hears anything is left behind, and costs next to nothing.
enum DiskThreads {
  private static let own = OwnThreads { quality, work in detach(quality, work) }
  /// Five seconds are more than nearly every good file needs. With one, large photos lost their places while they were
  /// still being worked on, the next ones began beside them, and a hundred at once took almost twice the memory.
  private static let reading = taking(
    Places(atOnce: ProcessInfo.processInfo.activeProcessorCount, patience: .seconds(5)))

  static func taking(_ places: Places) -> OwnThreads { OwnThreads { quality, work in places.take(quality, work) } }

  /// Does something at once that mostly waits for a disk. `Stopping.check` says whether somebody still waits for it.
  static func run<Answer: Sendable>(_ work: @escaping @Sendable () throws -> Answer) async throws -> Answer {
    try await own.run { isCancelled in try Stopping.asking(isCancelled, work) }
  }

  /// Reads a whole file and makes something of it, which is work for the Mac as well. Somebody can open hundreds at once,
  /// so they take turns. One that takes long doesn't keep its place, or silent ones would hold up all the others.
  static func read<Answer: Sendable>(_ work: @escaping @Sendable () throws -> Answer) async throws -> Answer {
    try await reading.run { isCancelled in try Stopping.asking(isCancelled, work) }
  }

  fileprivate static func detach(_ quality: QualityOfService, _ work: @escaping @Sendable () -> Void) {
    let thread = Thread(block: work)
    thread.name = name
    thread.qualityOfService = quality
    thread.start()
  }

  /// What they are called, so that they can be told from others.
  static let name = "Disk"
}

/// So many work at the same time, and who takes long doesn't count any more.
final class Places: Sendable {
  private struct State {
    var waiting: [(quality: QualityOfService, work: @Sendable () -> Void)] = []
    var taken = 0
  }

  private let state = OSAllocatedUnfairLock(initialState: State())
  private let atOnce: Int
  private let patience: DispatchTimeInterval
  private static let clock = DispatchQueue(label: "Places")

  init(atOnce: Int, patience: DispatchTimeInterval) { (self.atOnce, self.patience) = (atOnce, patience) }

  func take(_ quality: QualityOfService, _ work: @escaping @Sendable () -> Void) {
    state.withLock { $0.waiting.append((quality, work)) }
    fill()
  }

  private func fill() {
    while let next = state.withLock({ state -> (quality: QualityOfService, work: @Sendable () -> Void)? in
      guard state.taken < atOnce, !state.waiting.isEmpty else { return nil }
      state.taken += 1
      return state.waiting.removeFirst()
    }) {
      let isTaken = OSAllocatedUnfairLock(initialState: true)
      // When it is done or when it has taken too long, whichever is first.
      let leave: @Sendable () -> Void = { [self] in
        let wasTaken = isTaken.withLock { isTaken in
          defer { isTaken = false }
          return isTaken
        }
        guard wasTaken else { return }
        state.withLock { $0.taken -= 1 }
        fill()
      }
      DiskThreads.detach(next.quality) {
        next.work()
        leave()
      }
      Self.clock.asyncAfter(deadline: .now() + patience, execute: leave)
    }
  }
}
