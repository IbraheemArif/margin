/// Where pages are read.
package enum ReadingQueue {
  // Vision uses several cores for each scan, and the picture of one takes up to 60 MB.
  private static let threads = OwnThreads("FormReading", atOnce: 4)

  package static func run<Answer: Sendable>(
    _ work: @escaping @Sendable (_ isCancelled: @escaping @Sendable () -> Bool) throws -> Answer
  ) async throws -> Answer { try await threads.run(work) }
}
