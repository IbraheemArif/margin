import Foundation

/// Asked again and again while working, so that neither a person who changed their mind nor a page built
/// to take forever has to wait for the end.
///
/// It counts the work done and not the time gone by, so a busy Mac doesn't turn away an ordinary page. It
/// belongs to the thread it was made on. Only `isCancelled` may be asked from anywhere.
struct Watch: Sendable {
  let isCancelled: @Sendable () -> Bool
  private let end: UInt64

  init(isCancelled: @escaping @Sendable () -> Bool = { false }, limit: Duration = Limits.work) {
    self.isCancelled = isCancelled
    end = Self.work + UInt64(max(0, limit.components.seconds)) * 1_000_000_000
  }

  /// Processor time of this thread, in nanoseconds.
  private static var work: UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

  var isOver: Bool { isCancelled() || Self.work > end }

  func check() throws {
    if isCancelled() { throw CancellationError() }
    if Self.work > end { throw FormReadingError.tooComplex }
  }
}
