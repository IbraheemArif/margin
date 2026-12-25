import Foundation
import os

/// Asks disks that may not answer, such as a server that is gone.
///
/// macOS has no limit for such a question: whoever asked waits until the disk is there again, and nobody can call them
/// back. So each is asked on a thread of its own, which is left behind if it takes too long.
package enum SilentDisk {
  /// How long a disk may take that somebody else's file has to wait for. One that has only gone to sleep mostly needs
  /// longer, and see `Original.isAny(of:_:)` for why nothing is lost with that.
  package static let patience = Duration.seconds(3)

  /// What nobody has heard anything of yet, although it was asked long ago.
  private static let late = OSAllocatedUnfairLock(initialState: Set<String>())
  /// So many threads at once are no trouble for macOS, and hardly any document is made of more files.
  private static let most = 200

  /// Asks the same about several things at the same time. It waits on the spot, so it doesn't belong on the main thread
  /// nor on those that tasks run on.
  ///
  /// - Parameter name: What is asked about. While an earlier question about it is still open nobody waits a second time.
  /// - Returns: The answers in the same order, and nil for whatever took too long.
  package static func answers<Thing: Sendable, Answer: Sendable>(
    about things: [Thing], called name: @Sendable (Thing) -> String, within limit: Duration = patience,
    _ question: @escaping @Sendable (Thing) -> Answer
  ) -> [Answer?] {
    var answers: [Answer?] = []
    for start in stride(from: 0, to: things.count, by: most) {
      let part = things[start..<min(start + most, things.count)]
      answers += Round<Answer>(part.map(name), except: late).ask(within: limit) { question(part[start + $0]) }
    }
    return answers
  }

  /// The same about one thing.
  package static func answer<Answer: Sendable>(
    about name: String, within limit: Duration = patience, _ question: @escaping @Sendable () -> Answer
  ) -> Answer? {
    answers(about: [name], called: { $0 }, within: limit) { _ in question() }[0]
  }

  /// Several questions that are waited for together.
  private final class Round<Answer: Sendable>: @unchecked Sendable {
    private let names: [String]
    private let late: OSAllocatedUnfairLock<Set<String>>
    private let condition = NSCondition()
    private var answers: [Answer?]
    /// The ones that nothing was heard of yet.
    private var open: Set<Int>
    private var isOver = false

    init(_ names: [String], except late: OSAllocatedUnfairLock<Set<String>>) {
      (self.names, self.late) = (names, late)
      answers = Array(repeating: nil, count: names.count)
      let silent = late.withLock { $0 }
      open = Set(names.indices.filter { !silent.contains(names[$0]) })
    }

    func ask(within limit: Duration, _ question: @escaping @Sendable (Int) -> Answer) -> [Answer?] {
      for index in open {
        let thread = Thread { [self] in autoreleasepool { heard(question(index), about: index) } }
        thread.qualityOfService = .userInitiated
        thread.start()
      }
      let end = Date().addingTimeInterval(limit / .seconds(1))
      return condition.withLock {
        while !open.isEmpty, condition.wait(until: end) {}
        isOver = true
        let silent = open.map { names[$0] }
        late.withLock { $0.formUnion(silent) }
        return answers
      }
    }

    private func heard(_ answer: Answer, about index: Int) {
      condition.withLock {
        if isOver {
          // Nobody waits for it any more, and the disk can be asked again.
          _ = late.withLock { $0.remove(names[index]) }
        } else {
          answers[index] = answer
          open.remove(index)
          if open.isEmpty { condition.signal() }
        }
      }
    }
  }

  // MARK: Tests

  /// The function in a struct: a lock that holds it by itself wraps it once more with each look at it, and after some
  /// thousand questions the thread has no room left for calling it.
  private struct Listener {
    var hears: (@Sendable (URL) -> Void)?
  }
  private static let listener = OSAllocatedUnfairLock(initialState: Listener())

  /// Called for each file before its disk is asked, on the thread that then waits for it. Tests make a disk silent here,
  /// and see who asks one.
  package static var onAsk: (@Sendable (URL) -> Void)? {
    get { listener.withLock { $0.hears } }
    set { listener.withLock { $0.hears = newValue } }
  }

  package static func isAsked(_ file: URL) { onAsk?(file) }
}
