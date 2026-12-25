/// Whether anybody still waits for what is being made.
///
/// On a thread that no task runs on nobody is ever cancelled, so whoever hands work over to one says here how to ask.
package struct Stopping: Sendable {
  // The function has to be in something. Optimized, Swift 6.3 crashes when it is the value by itself.
  @TaskLocal private static var current: Stopping?
  private let isAsked: @Sendable () -> Bool

  /// Does the work, and `check` asks meanwhile.
  package static func asking<Made>(_ isAsked: @escaping @Sendable () -> Bool, _ work: () throws -> Made) rethrows
    -> Made
  { try $current.withValue(Stopping(isAsked: isAsked)) { try work() } }

  /// Throws `CancellationError` once nobody waits for this any more, whichever thread it is on.
  package static func check() throws {
    try Task.checkCancellation()
    if current?.isAsked() == true { throw CancellationError() }
  }
}
