import Foundation

/// Whether the newest changes are safe on disk.
public enum SaveStatus: Equatable, Sendable {
  case saved
  /// The changes are kept in memory and saving is tried again, unless the document was forgotten.
  case failed(StoreProblem)
}

/// Saves one open document: at most once per delay, one save at a time, and always the newest state.
///
/// The delay starts with the first change and isn't extended by later ones. Someone who draws without
/// a pause therefore never has more than that much at risk.
final class Session: Sendable {
  typealias Encode = @Sendable () throws -> Data

  private struct Box {
    /// Counts the changes, so it is clear which ones a finished save covered.
    var change: UInt64 = 0
    var saved: UInt64 = 0
    /// The last one that somebody made. Opening a document saves it again as it was, and nothing is lost if
    /// that can't be done.
    var made: UInt64 = 0
    var pending: Encode?
    var timer: Task<Void, Never>?
    var running: Task<Void, any Error>?
    var failures = 0
    var status = SaveStatus.saved
    var ended: StoreProblem?
    var claim: FileLock?
    var isKnown: Bool
    var endsWhenSaved = false
  }

  private enum Step {
    case done
    case failed(StoreProblem)
    case wait(Task<Void, any Error>)
    case own(Task<Void, any Error>)
  }

  let id: UUID
  let file: OpenedFile
  private let store: PrivateStore
  private let delay: Duration
  private let wait: @Sendable (Duration) async -> Void
  private let onStatus: @Sendable (SaveStatus) -> Void
  private let box: Guarded<Box>

  init(
    id: UUID, file: OpenedFile, store: PrivateStore, claim: FileLock?, isKnown: Bool, delay: Duration,
    wait: @escaping @Sendable (Duration) async -> Void = PrivateStore.Options().wait,
    onStatus: @escaping @Sendable (SaveStatus) -> Void
  ) {
    self.id = id
    self.file = file
    self.store = store
    self.delay = delay
    self.wait = wait
    self.onStatus = onStatus
    box = Guarded(Box(claim: claim, isKnown: isKnown))
  }

  var ended: StoreProblem? { box.use { $0.ended } }

  /// Throws why it ended. A save asks before it begins and again when only taking its place is left, because somebody can
  /// agree to lose the changes while they are being written.
  func isStillOpen() throws { if let ended { throw ended } }

  /// True once the store's list has this document. If it is missing there later, it was forgotten,
  /// unless that list is another one by then.
  var isKnown: Bool {
    get { box.use { $0.isKnown } }
    set { box.use { $0.isKnown = newValue } }
  }

  /// False where nothing could be written when it was opened, and after something deleted the claims.
  var hasClaim: Bool {
    // Looked up outside, because `update` waits for the box and must never wait for a disk.
    let claim = box.use { $0.claim }
    return claim?.isStillThere == true
  }

  func take(_ claim: FileLock?) {
    let isTooLate = box.use { box in
      if box.ended == nil { box.claim = claim }
      return box.ended != nil
    }
    if isTooLate { claim?.removeFile() }
  }

  /// Returns at once, so it can be called on every mouse movement.
  ///
  /// - Parameter isMade: False for what was there already when the document was opened.
  func update(isMade: Bool = true, _ encode: @escaping Encode) {
    let ended = box.use { box -> StoreProblem? in
      // Counted also when it is too late, so that the next `saveNow` doesn't claim it was saved.
      box.change &+= 1
      if isMade { box.made = box.change }
      if let ended = box.ended { return ended }
      box.pending = encode
      if box.timer == nil { box.timer = timer(after: delay) }
      return nil
    }
    if let ended { report(.failed(ended)) }
  }

  /// Returns when everything up to now is on disk, or throws what stopped it. It doesn't throw if all that
  /// couldn't be saved is what is there already.
  func saveNow() async throws {
    let target = box.use { $0.change }
    while true {
      let step = box.use { box -> Step in
        if box.saved >= target { return .done }
        if let ended = box.ended { return .failed(ended) }
        if let running = box.running { return .wait(running) }
        guard let encode = box.pending else { return .done }
        let number = box.change
        // Detached, so that closing a window or cancelling a task can't stop a save half way.
        let task = Task.detached { [self] in try await write(encode, number) }
        box.running = task
        return .own(task)
      }
      switch step {
      case .done: return
      case .failed(let problem): throw problem
      case .wait(let task): _ = await task.result
      case .own(let task):
        do { try await task.value } catch {
          if box.use({ $0.ended == nil && $0.made <= $0.saved }) { return }
          throw error
        }
      }
    }
  }

  func close() async throws {
    repeat {
      try await saveNow()
    } while !endIfSafe()
  }

  /// For a window that went away without closing its document.
  func closeWhenSaved() {
    let isSaved = box.use { box in
      box.endsWhenSaved = true
      return box.saved == box.change && box.running == nil
    }
    if isSaved { end(.closed) }
  }

  func end(_ why: StoreProblem) {
    let isNews = box.use { box in
      guard box.ended == nil else { return false }
      Self.end(&box, why)
      return true
    }
    if isNews, why != .closed { report(.failed(why)) }
  }

  private func endIfSafe() -> Bool {
    box.use { box in
      if box.ended != nil { return true }
      guard box.made <= box.saved, box.running == nil else { return false }
      Self.end(&box, .closed)
      return true
    }
  }

  private static func end(_ box: inout Box, _ why: StoreProblem) {
    box.ended = why
    box.pending = nil
    box.timer?.cancel()
    box.claim?.removeFile()
    box.claim = nil
  }

  private func write(_ encode: Encode, _ number: UInt64) async throws {
    do {
      let state = try encode()
      try await store.save(state, of: self, isRepeated: box.use { $0.made <= $0.saved })
      let isLast = box.use { box in
        box.running = nil
        box.failures = 0
        box.saved = max(box.saved, number)
        if box.saved == box.change { box.pending = nil }
        return box.endsWhenSaved && box.saved == box.change
      }
      report(.saved)
      if isLast { _ = endIfSafe() }
    } catch {
      let problem = error as? StoreProblem ?? .cannotBeEncoded
      let isOver = box.use { box in
        box.running = nil
        box.failures += 1
        // What was there already isn't there any more.
        if problem == .storeReplaced { box.made = box.change }
        // Nobody has it open any more, and nothing is lost.
        if box.endsWhenSaved, box.made <= box.saved { return true }
        // A full disk can get space again, so it keeps trying, less and less often.
        if box.ended == nil, box.timer == nil {
          box.timer = timer(after: min(delay * (1 << min(box.failures, 6)), .seconds(60)))
        }
        return false
      }
      if isOver { end(.closed) }
      // Why it ended matters more than what the last save ran into. Whoever let go of it doesn't wait for this one.
      let why = ended ?? problem
      if why != .closed { report(.failed(why)) }
      throw problem
    }
  }

  private func timer(after delay: Duration) -> Task<Void, Never> {
    Task.detached { [self] in
      await wait(delay)
      box.use { $0.timer = nil }
      try? await saveNow()
    }
  }

  private func report(_ status: SaveStatus) {
    let isNews = box.use { box in
      defer { box.status = status }
      return box.status != status
    }
    if isNews { onStatus(status) }
  }
}
