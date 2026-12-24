import Foundation

/// How quick this Mac is, for limits of time. A limit in seconds is about the Mac as much as about the app, and those that
/// test in the cloud take twice as long for everything.
enum Pace {
  /// What `known` takes on the Mac that the limits were written on, an M4.
  private static let usual = Duration.milliseconds(16)

  /// A limit, and longer on a slower Mac by as much as that one is slower. Never more than four times: what takes that
  /// much longer isn't the fault of the Mac.
  static func limit(_ limit: Duration) -> Duration { limit * min(max(known / usual, 1), 4) }

  /// A piece of work that never changes, the best of a few times.
  private static var known: Duration {
    (0..<5).map { _ in
      ContinuousClock().measure {
        var places: [String: Int] = [:]
        for number in 0..<20_000 { places["Page \(number &* 7_919 % 20_000)"] = number }
        precondition(places.keys.sorted().count == 20_000)
      }
    }.min() ?? usual
  }
}

/// How long some work goes on after it was called off, or nil if it was done to the end.
///
/// Both moments are taken where they happen, and neither by the test. All tests share a few threads, and if others hold
/// them it can take many seconds until a test hears that something has ended.
func timeToStop(after wait: Duration, _ work: @escaping @Sendable () async throws -> Void) async -> Duration? {
  let clock = ContinuousClock()
  let begins = DispatchSemaphore(value: 0)
  let task = Task.detached { () -> ContinuousClock.Instant? in
    begins.signal()
    do { try await work() } catch { return error is CancellationError ? clock.now : nil }
    return nil
  }
  let calledOff = await withCheckedContinuation { (answer: CheckedContinuation<ContinuousClock.Instant, Never>) in
    Thread.detachNewThread {
      begins.wait()
      Thread.sleep(forTimeInterval: wait / .seconds(1))
      let now = clock.now
      task.cancel()
      answer.resume(returning: now)
    }
  }
  return await task.value.map { $0 - calledOff }
}

/// Waits until something has happened that nobody asks for, such as a save after its delay. True as soon as it has. The
/// minute is only for a fault: while other tests hold every thread, a second can pass without a chance for anybody.
@MainActor
func isSoon(_ isDone: () async throws -> Bool) async throws -> Bool {
  let end = ContinuousClock.now + .seconds(60)
  while try await !isDone() {
    guard ContinuousClock.now < end else { return false }
    try await Task.sleep(for: .milliseconds(20))
  }
  return true
}
