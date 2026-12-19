import Foundation
import MarginUI
import Observation
import PrivateStore

/// Where the app keeps work, details and signatures. Every window and the settings share one.
///
/// That is the encrypted store on this Mac. It may not open, because its key is gone or the disk is
/// broken. Until it does, everything is kept in memory, the windows say so, and what was done in the
/// meantime moves into the store once it opens.
@MainActor
@Observable
public final class Keeper {
  /// Where things are kept right now.
  public private(set) var work: any WorkKeeping
  /// False if what is done now is gone when the app quits.
  public var lasts: Bool { work.lastsAfterQuitting }

  typealias Open =
    @Sendable (PrivateStore.LostKey, @escaping @Sendable (Report) -> Void) async throws
    -> PrivateStore

  @ObservationIgnored private let open: Open?
  @ObservationIgnored private var opening: Task<Void, Never>?
  /// Why it isn't open.
  @ObservationIgnored private(set) var problem: (any Error)?
  @ObservationIgnored private var reports: [Report] = []
  @ObservationIgnored private var leaving: [UUID: Task<Void, Never>] = [:]
  @ObservationIgnored private var listeners: [Listener] = []

  /// Shows something in whichever window the person looks at.
  @ObservationIgnored var say: (Notice) -> Void = { _ in }
  /// It isn't so any more.
  @ObservationIgnored var unsay: (_ id: String) -> Void = { _ in }

  private struct Listener {
    weak var one: (any KeeperListening)?
  }

  /// Keeps everything in one place, whatever happens.
  public init(_ work: any WorkKeeping = WorkInMemory()) {
    (self.work, open) = (work, nil)
  }

  /// Keeps everything in a store, once `start` has opened it.
  public convenience init(at folder: URL, keys: any KeyKeeper) {
    self.init(at: folder, keys: keys, options: PrivateStore.Options())
  }

  package init(at folder: URL, keys: any KeyKeeper, options: PrivateStore.Options) {
    work = WorkInMemory()
    open = { lostKey, onReport in
      try await PrivateStore.open(
        at: folder, keys: keys, ifKeyIsLost: lostKey, options: options, onReport: onReport)
    }
  }

  /// Those who show what is kept. They are told when it is kept somewhere else.
  func add(_ listener: any KeeperListening) {
    listeners.removeAll { $0.one == nil }
    listeners.append(Listener(one: listener))
  }

  func remove(_ listener: any KeeperListening) {
    listeners.removeAll { $0.one == nil || $0.one === listener }
  }

  private var everyone: [any KeeperListening] { listeners.compactMap(\.one) }

  // MARK: Opening the store

  /// Opens the store. macOS may ask the person about its key first, and nothing waits for that.
  public func start() { openStore(.explain) }

  /// - Parameter lostKey: `startAgain` only if the person agreed to it.
  func openStore(_ lostKey: PrivateStore.LostKey) {
    guard let open, !lasts, opening == nil else { return }
    opening = Task {
      do {
        await move(into: try await opened(lostKey, open))
      } catch {
        problem = error
        say(.storeIsClosed(error) { [weak self] lostKey in self?.openStore(lostKey) })
      }
      opening = nil
    }
  }

  private func opened(_ lostKey: PrivateStore.LostKey, _ open: Open) async throws -> PrivateStore {
    let store = try await open(lostKey) { [weak self] report in
      Task { @MainActor in self?.heard(report) }
    }
    problem = nil
    unsay(Notice.store)
    return store
  }

  private func use(_ store: PrivateStore) -> WorkInStore {
    let new = WorkInStore(store) { [weak self] in
      Task { @MainActor in self?.storeWasReplaced() }
    }
    work = new
    return new
  }

  /// Waits until it is clear whether the store opens, but not for long: what was asked for can be
  /// shown without it, and the work on it follows.
  public func isReady(within limit: Duration = .seconds(2)) async {
    guard let opening else { return }
    await finished(within: limit) { await opening.value }
  }

  /// Waits until everything that was in memory is in the store. While that isn't open there is nothing
  /// to wait for: macOS may be asking the person about the key.
  func hasMoved() async {
    if lasts { await opening?.value }
  }

  /// What was done in the meantime goes into the store, beside whatever is there already.
  private func move(into store: PrivateStore) async {
    let memory = work as? WorkInMemory
    let new = use(store)
    // Whose window is closed goes first, so that those that are open find it there.
    let everything = await memory?.everything() ?? []
    // Asked only now: one that is open may have been kept for the first time a moment ago.
    let open = Set(everyone.compactMap(\.openDocument))
    for kept in everything where !open.contains(kept.id) {
      do { try await move(kept.state, kept.file, kept.added, to: new) } catch { say(.notKept(error)) }
    }
    for listener in everyone { await listener.storeOpened() }
    for listener in everyone { listener.keptElsewhere() }
  }

  /// Work on a document whose window is closed.
  private func move(
    _ state: WorkState, _ file: OpenedFile, _ added: [AttachmentID: Data], to new: WorkInStore
  ) async throws {
    if !state.glance.hasWork, try await new.find(file) != .none { return }
    let work = try await new.begin(file)
    var state = state
    for index in state.added.indices {
      guard let contents = added[state.added[index].id] else { continue }
      state.added[index].id = try await work.attach(contents, named: state.added[index].name)
    }
    work.update(state)
    try await work.close()
  }

  // MARK: What the store says

  private func heard(_ report: Report) {
    reports.append(report)
    guard reports.count == 1 else { return }
    // Several of them come together, and are said in one sentence.
    Task {
      try? await Task.sleep(for: .milliseconds(200))
      for (report, count) in Dictionary(reports.map { ($0, 1) }, uniquingKeysWith: +)
        .sorted(by: { $0.value > $1.value })
      { say(.report(report, count: count)) }
      reports = []
    }
  }

  private func storeWasReplaced() {
    say(.storeWasReplaced)
    for listener in everyone { listener.storeWasReplaced() }
  }

  // MARK: Windows that are closing

  /// The window is gone, and what was done in it is still being saved.
  func finish(_ work: @escaping @MainActor () async -> Void) {
    let id = UUID()
    leaving[id] = Task {
      await work()
      leaving[id] = nil
    }
  }

  func everyWindowHasClosed() async {
    for task in leaving.values { await task.value }
  }

  /// Whether something was done that is gone when the app quits.
  var wouldLoseWork: Bool {
    get async { await (work as? WorkInMemory)?.holdsWork ?? false }
  }

  // MARK: Forgetting

  public func forget(_ document: DocumentID) async throws {
    await everyWindowHasClosed()
    try await work.forget(document)
  }

  /// Deletes everything that is kept, also in a store that doesn't open.
  public func forgetEverything() async throws {
    await everyWindowHasClosed()
    guard !lasts, let open else { return try await work.forgetEverything() }
    let isLost = [.keyMissing, .keyDoesNotFit].contains(problem as? StoreProblem)
    let store = try await opened(isLost ? .startAgain : .explain, open)
    try await store.forgetEverything()
    try await work.forgetEverything()
    _ = use(store)
  }
}

/// Shows something that is kept, and has to know when the store comes or goes.
@MainActor
protocol KeeperListening: AnyObject {
  /// The document it has open, if it is one.
  var openDocument: DocumentID? { get }
  /// The store is open now. Until then everything was kept in memory.
  func storeOpened() async
  /// Everything that was in memory is in the store.
  func keptElsewhere()
  /// Something else removed the store, or put another one in its place.
  func storeWasReplaced()
}

extension KeeperListening {
  var openDocument: DocumentID? { nil }
  func storeOpened() async {}
  func keptElsewhere() {}
  func storeWasReplaced() {}
}

/// Waits for something, but not for ever. Returns nil if it took too long, and lets it go on.
@MainActor
@discardableResult
func finished<Result: Sendable>(
  within limit: Duration, _ work: @escaping @MainActor () async -> Result
) async -> Result? {
  await withCheckedContinuation { done in
    var isDone = false
    @MainActor func finish(_ result: Result?) {
      guard !isDone else { return }
      isDone = true
      done.resume(returning: result)
    }
    Task { finish(await work()) }
    Task {
      try? await Task.sleep(for: limit)
      finish(nil)
    }
  }
}
