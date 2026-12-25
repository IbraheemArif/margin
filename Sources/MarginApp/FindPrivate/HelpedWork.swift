import Foundation
import MarginCore

/// Goes through pages one after another, while others who have time work ahead.
///
/// All tasks of the app share a few threads. If others hold them, such as a long copy, work that is handed out to several
/// tasks doesn't even begin, and whoever waits for it can't stop either. So whoever calls this works on the pages as well,
/// and with a single page does all of it on the spot.
enum HelpedWork {
  /// - Parameters:
  ///   - helpers: How many others may work at the same time.
  ///   - make: Called here and on other threads.
  ///   - take: Called here with each result in turn. No more than a few of them wait for that at a time.
  static func each<Made: Sendable>(
    of count: Int, helpers: Int = SeveralPages.threads - 1, _ make: @escaping @Sendable (Int) async throws -> Made,
    take: (Int, Made) -> Void
  ) async throws {
    let work = SharedWork<Made>(count: count, room: (helpers + 1) * 2)
    for _ in 0..<max(min(helpers, count - 1), 0) {
      Task {
        while let index = await work.next() { work.put(await result(of: index, make), at: index) }
      }
    }
    defer { work.stop() }
    var taken = 0
    while taken < count {
      try Task.checkCancellation()
      if let made = work.take(taken) {
        take(taken, try made.get())
        taken += 1
      } else if let index = work.claim() {
        work.put(await result(of: index, make), at: index)
      } else {
        // Somebody else is at it.
        await withTaskCancellationHandler {
          await work.waitFor(taken)
        } onCancel: {
          work.stop()
        }
      }
    }
  }

  private static func result<Made>(
    of index: Int, _ make: @Sendable (Int) async throws -> Made
  ) async -> Result<Made, any Error> {
    do { return .success(try await make(index)) } catch { return .failure(error) }
  }
}

/// Which pages somebody is at, and what came of them.
private final class SharedWork<Made: Sendable>: @unchecked Sendable {
  private let count: Int
  private let room: Int
  private let lock = NSLock()
  private var begun = 0
  private var taken = 0
  private var made: [Int: Result<Made, any Error>] = [:]
  private var isStopped = false
  /// Whoever waits for one result.
  private var waiting: (index: Int, goOn: CheckedContinuation<Void, Never>)?
  /// Helpers for whom there was no room.
  private var resting: [CheckedContinuation<Void, Never>] = []

  init(count: Int, room: Int) { (self.count, self.room) = (count, room) }

  /// The next one that nobody has begun, if there is room for what comes of it.
  func claim() -> Int? {
    lock.withLock {
      guard !isStopped, begun < count, begun < taken + room else { return nil }
      defer { begun += 1 }
      return begun
    }
  }

  /// The same for a helper, who waits until there is room. Nil if nothing is left to do.
  func next() async -> Int? {
    while true {
      if let index = claim() { return index }
      await withCheckedContinuation { (rest: CheckedContinuation<Void, Never>) in
        let goesOn = lock.withLock { () -> Bool in
          guard !isStopped, begun < count, begun >= taken + room else { return true }
          resting.append(rest)
          return false
        }
        if goesOn { rest.resume() }
      }
      if lock.withLock({ isStopped || begun >= count }) { return nil }
    }
  }

  func put(_ result: Result<Made, any Error>, at index: Int) {
    let goOn = lock.withLock { () -> CheckedContinuation<Void, Never>? in
      made[index] = result
      guard waiting?.index == index else { return nil }
      defer { waiting = nil }
      return waiting?.goOn
    }
    goOn?.resume()
  }

  func take(_ index: Int) -> Result<Made, any Error>? {
    let (result, rested) = lock.withLock { () -> (Result<Made, any Error>?, [CheckedContinuation<Void, Never>]) in
      guard let result = made.removeValue(forKey: index) else { return (nil, []) }
      taken = index + 1
      defer { resting = [] }
      return (result, resting)
    }
    for one in rested { one.resume() }
    return result
  }

  func waitFor(_ index: Int) async {
    await withCheckedContinuation { goOn in
      let isThere = lock.withLock { () -> Bool in
        if isStopped || made[index] != nil { return true }
        waiting = (index, goOn)
        return false
      }
      if isThere { goOn.resume() }
    }
  }

  /// Nobody begins another one, and nobody waits any more.
  func stop() {
    let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
      isStopped = true
      defer { (waiting, resting) = (nil, []) }
      return resting + [waiting?.goOn].compactMap(\.self)
    }
    for one in all { one.resume() }
  }
}
