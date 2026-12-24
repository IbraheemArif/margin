import Foundation

/// How quick this Mac is, for limits of time. A limit in seconds is about the Mac as much as about the app, and those that
/// test in the cloud take twice as long for everything.
package enum Pace {
  /// What `known` takes on the Mac that the limits were written on, an M4.
  private static let usual = Duration.milliseconds(16)

  /// A limit, and longer on a slower Mac by as much as that one is slower. Never more than four times: what takes that
  /// much longer isn't the fault of the Mac.
  package static func limit(_ limit: Duration) -> Duration { limit * min(max(known / usual, 1), 4) }

  /// How long this thread worked on something, without the time that other tests had it meanwhile. Only for work that is
  /// done on the spot: what waits for a disk or for another thread isn't in it.
  package static func work(_ work: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try work()
    return .nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
  }

  /// A piece of work that never changes, the best of a few times.
  private static var known: Duration {
    (0..<5).map { _ in
      work {
        var places: [String: Int] = [:]
        for number in 0..<20_000 { places["Page \(number &* 7_919 % 20_000)"] = number }
        precondition(places.keys.sorted().count == 20_000)
      }
    }.min() ?? usual
  }
}
