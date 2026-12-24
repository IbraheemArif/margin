import Foundation

/// Works on several pages at once and hands over what came of each in the order of the pages.
///
/// Whoever calls it waits, and gets every result on its own thread. So what is made of them is the same however many
/// threads there are. At most twice as many results as threads are there at a time, however many pages there are.
public enum SeveralPages {
  /// As many as this Mac has room for. Drawing a page as a picture and reading it takes about 150 MB while it lasts, and
  /// the window has to go on answering beside it.
  public static var threads: Int {
    let facts = ProcessInfo.processInfo
    let room = Int(facts.physicalMemory / 2_000_000_000)
    return min(max(facts.activeProcessorCount - 1, 1), max(room, 2), 8)
  }

  /// Throws what the first of the pages threw, or `CancellationError` once the task it is called in is cancelled. When it
  /// returns nobody works on anything any more.
  ///
  /// - Parameters:
  ///   - make: Called on other threads. It is told which of the threads it is on, counted from 0, and which page is
  ///     meant, and can ask whether anybody still wants it.
  ///   - take: Called with each result in turn.
  static func each<Made>(
    of count: Int, threads: Int = threads,
    make: @escaping @Sendable (_ thread: Int, _ index: Int, _ isWanted: @escaping @Sendable () -> Bool) throws -> Made,
    take: (_ index: Int, _ made: Made) throws -> Void
  ) throws {
    let threads = min(threads, count)
    let line = Line<Made>(count: count, room: threads * 2)
    let queue = DispatchQueue(label: "SeveralPages", qos: .userInitiated, attributes: .concurrent)
    let group = DispatchGroup()
    for thread in 0..<threads {
      queue.async(group: group) {
        while let index = line.next() {
          line.put(autoreleasepool { Result { try make(thread, index) { line.isWanted } } }, at: index)
        }
      }
    }
    defer {
      line.stop()
      group.wait()
    }
    for index in 0..<count { try take(index, line.take(index).get()) }
  }
}

/// The results between the threads that make them and the one that takes them.
private final class Line<Made>: @unchecked Sendable {
  private let count: Int
  private let room: Int
  private let changed = NSCondition()
  private var begun = 0
  private var taken = 0
  private var made: [Int: Result<Made, any Error>] = [:]
  private var isStopped = false

  init(count: Int, room: Int) { (self.count, self.room) = (count, room) }

  var isWanted: Bool {
    changed.lock()
    defer { changed.unlock() }
    return !isStopped
  }

  /// The next page that nobody has begun, as soon as there is room for what comes of it.
  func next() -> Int? {
    changed.lock()
    defer { changed.unlock() }
    while !isStopped, begun < count, begun >= taken + room { changed.wait() }
    guard !isStopped, begun < count else { return nil }
    defer { begun += 1 }
    return begun
  }

  func put(_ result: Result<Made, any Error>, at index: Int) {
    changed.lock()
    defer { changed.unlock() }
    if !isStopped { made[index] = result }
    changed.broadcast()
  }

  func take(_ index: Int) throws -> Result<Made, any Error> {
    changed.lock()
    defer { changed.unlock() }
    while true {
      try Task.checkCancellation()
      if let result = made.removeValue(forKey: index) {
        taken = index + 1
        changed.broadcast()
        return result
      }
      // Nobody wakes it when its task is cancelled.
      changed.wait(until: Date(timeIntervalSinceNow: 0.03))
    }
  }

  func stop() {
    changed.lock()
    defer { changed.unlock() }
    isStopped = true
    made = [:]
    changed.broadcast()
  }
}
