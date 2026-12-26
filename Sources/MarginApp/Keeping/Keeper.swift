import Foundation
import MarginUI
import Observation
import PrivateStore

/// Where the app keeps work, details and signatures. Every window and the settings share one.
///
/// That is the encrypted store on this Mac. It may not open, because its key is gone or the disk is
/// broken. Until it does, everything is kept in memory, the windows say so, and what was done in the
/// meantime moves into the store once it opens. Each document that is open moves by itself, with its `Saver`.
/// Those whose window is closed by then have nobody left but this.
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

  /// Deletes everything in a store that doesn't open.
  typealias Forget = @Sendable (_ mayAskForKey: Bool) async throws -> Void

  @ObservationIgnored private let open: Open?
  @ObservationIgnored private let forgetUnopened: Forget
  @ObservationIgnored private var opening: Task<Void, Never>?
  /// Where everything was kept while the store was closed.
  @ObservationIgnored private let memory: WorkInMemory?
  /// Work of closed windows on its way from there into the store.
  @ObservationIgnored private var leftBehind: [Saver] = []
  /// What was in memory until the store opened, and what it is there.
  private var newNumbers: [DocumentID: DocumentID] = [:]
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
    (self.work, memory, open, forgetUnopened) = (work, nil, nil, { _ in })
  }

  /// Keeps everything in a store, once `start` has opened it.
  public convenience init(at folder: URL, keys: any KeyKeeper) {
    self.init(at: folder, keys: keys, options: PrivateStore.Options())
  }

  package init(at folder: URL, keys: any KeyKeeper, options: PrivateStore.Options) {
    let memory = WorkInMemory()
    (work, self.memory) = (memory, memory)
    open = { lostKey, onReport in
      try await PrivateStore.open(
        at: folder, keys: keys, ifKeyIsLost: lostKey, options: options, onReport: onReport)
    }
    forgetUnopened = { mayAskForKey in
      try await PrivateStore.forgetEverything(
        at: folder, keys: keys, mayAskForKey: mayAskForKey, options: options)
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
        use(try await opened(lostKey, open))
        await moveEverything()
      } catch {
        problem = error
        sayClosed(error)
      }
      opening = nil
    }
  }

  private func sayClosed(_ error: any Error) {
    say(
      .storeIsClosed(error) { [weak self] in
        self?.sayClosed(error)
      } open: { [weak self] in
        self?.openStore($0)
      })
  }

  private func opened(_ lostKey: PrivateStore.LostKey, _ open: Open) async throws -> PrivateStore {
    let store = try await open(lostKey) { [weak self] report in
      Task { @MainActor in self?.heard(report) }
    }
    problem = nil
    unsay(Notice.store)
    return store
  }

  private func use(_ store: PrivateStore) {
    work = WorkInStore(store) { [weak self] in
      Task { @MainActor in self?.storeWasReplaced() }
    }
  }

  /// Waits until it is clear whether the store opens, but not for long: what was asked for can be
  /// shown without it, and the work on it follows.
  public func isReady(within limit: Duration = .seconds(2)) async {
    guard let opening else { return }
    await finished(within: limit) { await opening.value }
  }

  /// Waits until everyone knows that the store is open. While it isn't there is nothing to wait for: macOS may be
  /// asking the person about the key.
  func hasMoved() async {
    if lasts { await opening?.value }
  }

  /// What was done in the meantime goes into the store, beside whatever is there already.
  private func moveEverything() async {
    // Whose window is closed goes first, so that those that are open find it there.
    await moveWhatIsClosed()
    for listener in everyone { await listener.storeOpened() }
    for listener in everyone { listener.keptElsewhere() }
  }

  /// Takes over what is in memory and in no window, if the store is open. It returns after the first attempt, and tries
  /// again by itself for as long as it takes.
  func moveWhatIsClosed() async {
    guard lasts, let memory else { return }
    // All of it at once, so that nothing is left here that nobody knows about if the app is asked to quit meanwhile.
    let new = memory.takeWhatIsClosed().filter { $0.state.glance.hasWork }.map(saver)
    leftBehind += new
    for saver in new {
      saver.changed()
      try? await saver.save()
    }
  }

  /// Somebody holds this and takes it to the store.
  func takeFromMemory(_ document: DocumentID) { memory?.drop(document) }

  /// It has another number in the store than it had in memory, and other work may name it by the old one.
  func moved(_ document: DocumentID, to new: DocumentID) { newNumbers[document] = new }
  func number(of document: DocumentID) -> DocumentID { newNumbers[document] ?? document }

  private func saver(for kept: WorkInMemory.Left) -> Saver {
    let saver = Saver(kept.file, in: self, wasInMemory: kept.document)
    let added = kept.state.added.compactMap { item in
      kept.added[item.id].map { (digest: item.digest, name: item.name, contents: $0) }
    }
    let own = kept.state.added.first { $0.id == kept.state.glance.file }?.digest
    saver.content = { Saver.Content(state: kept.state, added: added, own: own) }
    saver.onProblem = { [weak self, weak saver] error in
      guard let self else { return }
      if let error { return sayNotKept(error) }
      // It is one message for all of them.
      if !leftBehind.contains(where: { $0 !== saver && $0.standing == .failed }) { unsay(Notice.leftBehind) }
    }
    saver.onKept = { [weak self, weak saver] in
      guard let self, let saver else { return }
      // It is settled, and this only lets go of it.
      finish { try? await saver.close() }
      leftBehind.removeAll { $0 === saver }
      for listener in everyone { listener.keptElsewhere() }
    }
    return saver
  }

  private func sayNotKept(_ error: any Error) {
    say(
      Notice.notKept(error, id: Notice.leftBehind) { [weak self] in self?.helpWithKey(after: error) })
  }

  /// Somebody pressed the button of a message that says that something can't be saved. Does what it promised if it is
  /// about the key, and returns false if it isn't.
  ///
  /// Without that the Keychain isn't asked twice after it said no, because macOS may put each time the same question on
  /// the screen. Nor is another key replaced that has taken the place of this one: it may open something else.
  @discardableResult
  func helpWithKey(after error: any Error) -> Bool {
    let problem = error as? StoreProblem
    guard problem == .keyRefused || problem == .keyDoesNotFit else { return false }
    Task {
      let store = work as? WorkInStore
      // If it can't be put back, the next save says so again.
      if problem == .keyRefused { await store?.askForKeyAgain() } else { try? await store?.putKeyBack() }
      for listener in everyone { listener.keyMayBeThere() }
      for saver in leftBehind { saver.tryAgain() }
    }
    return true
  }

  // MARK: What the store says

  private func heard(_ report: Report) {
    let isAboutWork = report.what == .document || report.what == .attachment
    if isAboutWork, report.isSetAside || report.why == .missing {
      for listener in everyone { listener.recordWasLost() }
    }
    reports.append(report)
    guard reports.count == 1 else { return }
    // Several of them come together, and are said in as few sentences as there are things to do.
    Task {
      try? await Task.sleep(for: .milliseconds(200))
      let found = Notice.found(reports)
      reports = []
      found.reversed().forEach(say)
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

  /// Returns when all work that isn't in a window is safe, or throws what stopped it.
  func settle() async throws {
    await moveWhatIsClosed()
    var problem: (any Error)?
    for saver in leftBehind {
      do { try await saver.settle() } catch { problem = problem ?? error }
    }
    if let problem { throw problem }
  }

  /// Whether something was done that is gone when the app quits, because the store doesn't open.
  var wouldLoseWork: Bool {
    get async { await (work as? WorkInMemory)?.holdsWork ?? false }
  }

  // MARK: Forgetting

  /// Deletes all of these in one step.
  func forget(_ documents: [DocumentID]) async throws {
    await everyWindowHasClosed()
    try await work.forget(documents)
  }

  /// Deletes everything that is kept, also in a store that doesn't open.
  public func forgetEverything() async throws {
    await everyWindowHasClosed()
    guard !lasts, let open else {
      let left = try await Saver.stop(leftBehind) { try await work.forgetEverything() }
      leftBehind = []
      if let left { throw left }
      return
    }
    // Whatever stops it from opening doesn't have to stop this.
    let left = try await leftover { try await forgetUnopened(problem as? StoreProblem != .keyRefused) }
    try await work.forgetEverything()
    if let left { throw left }
    // It is empty now, so nothing is in the way any more. If something is, that isn't about what was forgotten.
    do { use(try await opened(.explain, open)) } catch {
      problem = error
      sayClosed(error)
    }
  }
}

/// Deletes something, and returns what stopped it before all of it was gone. It throws only if nothing was deleted.
@MainActor
func leftover(of forget: () async throws -> Void) async throws -> StoreProblem? {
  do { try await forget() } catch let problem as StoreProblem {
    guard case .partlyForgotten = problem else { throw problem }
    return problem
  }
  return nil
}

/// Shows something that is kept, and has to know when the store comes or goes.
@MainActor
protocol KeeperListening: AnyObject {
  /// The store is open now. Until then everything was kept in memory.
  func storeOpened() async
  /// Everything that was in memory is in the store.
  func keptElsewhere()
  /// Something else removed the store, or put another one in its place.
  func storeWasReplaced()
  /// The Keychain is asked for the key again.
  func keyMayBeThere()
  /// A record of some document can't be used any more. What a window shows may be all that is left of it.
  func recordWasLost()
}

extension KeeperListening {
  func storeOpened() async {}
  func keptElsewhere() {}
  func storeWasReplaced() {}
  func keyMayBeThere() {}
  func recordWasLost() {}
}

/// Waits for something, but not for ever. Returns nil if it took too long, and lets it go on.
///
/// The clock is that of the main thread. A task that sleeps needs one of the threads that tasks run on to wake up, and
/// this is for the moment in which something holds them.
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
    DispatchQueue.main.asyncAfter(deadline: .now() + limit / .seconds(1)) { MainActor.assumeIsolated { finish(nil) } }
  }
}
