import Foundation
import MarginCore
import MarginUI
import Observation
import PrivateStore

/// Keeps the work on one document, without anyone having to ask for it.
///
/// Whatever was done and isn't safe on disk is held by one of these, whether or not a window shows it. So there is one
/// question to ask before something goes: whether it is settled.
///
/// A change is written down within about a second. Changes that follow each other, such as a line of
/// typing, share one save. Nothing a person does waits for any of it.
@MainActor
@Observable
public final class Saver {
  /// How much of the work is safe, for the bar.
  public enum Standing: Equatable, Sendable {
    /// Nothing was done that could be kept.
    case nothingYet
    /// Something has changed since the last save.
    case keeping
    case kept
    /// It couldn't be saved, and is tried again.
    case failed
  }

  public private(set) var standing = Standing.nothingYet {
    didSet { if isSlow, standing != .keeping { isSlow = false } }
  }
  /// Saving takes longer than anyone would want to wait without a word.
  private var isSlow = false
  /// When everything that was done was last safe.
  @ObservationIgnored private(set) var savedAt: Date?
  /// What stopped the last attempt. Nil once one has arrived.
  @ObservationIgnored private(set) var problem: (any Error)?
  /// The document in the store. Nil until there is something to keep.
  public var document: DocumentID? { work?.document }
  /// False if what is kept of it is gone when the app quits.
  public var lasts: Bool { work?.lastsAfterQuitting ?? keeper.lasts }

  @ObservationIgnored private let keeper: Keeper
  @ObservationIgnored private let file: OpenedFile
  private var work: (any OpenWork)?
  /// Files and photos that are kept beside the state, each of them once.
  @ObservationIgnored private var attached: [ContentDigest: AttachmentID] = [:]
  @ObservationIgnored private var changes = 0
  @ObservationIgnored private var saved = 0
  /// Only what the list of documents shows is different.
  @ObservationIgnored private var isTouched = false
  @ObservationIgnored private var failures = 0
  @ObservationIgnored private var waiting: Task<Void, Never>?
  @ObservationIgnored private var running: Task<Void, any Error>?
  @ObservationIgnored private var isEnded = false
  @ObservationIgnored private var lastChange = ContinuousClock.now
  @ObservationIgnored private var resting: Task<Void, Never>?
  /// Goes up each time it is let go of, so that a save that was on its way then knows.
  @ObservationIgnored private var stay = 0

  /// The work as it is now, with the files that were added to it.
  @ObservationIgnored var content: () -> Content? = { nil }
  /// Called when it begins to fail, when it fails for another reason, and with nil when it works again.
  @ObservationIgnored var onProblem: ((any Error)?) -> Void = { _ in }
  @ObservationIgnored private var told: String?
  /// Called when the document is kept for the first time since it was opened, and after that whenever
  /// nothing has changed for a moment.
  @ObservationIgnored var onKept: () -> Void = {}
  @ObservationIgnored private var wasKept = false

  package struct Content {
    var state: WorkState
    var added: [(digest: ContentDigest, name: String, contents: Data)]
    /// The one of them that is the document itself, if it has no file of its own.
    var own: ContentDigest?
  }

  /// How long a change may wait for others.
  private static let delay = Duration.milliseconds(700)
  private static let longestPause = Duration.seconds(20)
  /// The bar says that all is saved only after a moment without a change. Saves happen in between while
  /// someone types slowly, and the word would come and go with every letter.
  private static let rest = Duration.seconds(1.4)
  /// And that something is being saved only if it takes this long.
  private static let patience = Duration.seconds(1)
  /// So many files may stay that only Undo could need. It attaches them again if they are gone.
  static let spareFiles = 100

  /// What it was in memory, until it is in the store.
  @ObservationIgnored private var before: DocumentID?

  init(_ file: OpenedFile, in keeper: Keeper, wasInMemory document: DocumentID? = nil) {
    (self.file, self.keeper, before) = (file, keeper, document)
  }

  /// Goes on with work that was kept. What was kept here before has to be closed first.
  func take(_ restored: RestoredWork) {
    work = restored.work
    attached = Dictionary(
      restored.state.added.map { ($0.digest, $0.id) }, uniquingKeysWith: { first, _ in first })
    saved = changes
    isTouched = false
    (savedAt, problem) = (restored.state.glance.changedAt, nil)
    standing = .kept
    if restored.isCopy { changed() }
    follow()
  }

  /// What the bar says: no more than is so. After a change it says nothing until that is safe, or takes long.
  package var status: String {
    let words = Words.current.bar
    return switch standing {
    case _ where !lasts: words.notOnThisMac
    case .nothingYet: ""
    case .keeping: isSlow ? words.saving : ""
    case .kept: words.saved
    case .failed: words.notSaved
    }
  }

  /// Whether anything is kept of the document, or is about to be. Nothing is while it is asked whose work there is.
  var isInUse: Bool { work != nil || isTouched || standing != .nothingYet }

  /// False while it is in memory although the store is open by now. It moves there with the next save.
  private var isInPlace: Bool { lasts == keeper.lasts }

  /// Whether nothing would be lost if the app were gone now, as far as it can be helped: while the store doesn't open,
  /// `lasts` is false.
  var isSettled: Bool { isEnded || saved == changes && isInPlace }

  // MARK: Saving

  /// Something is different. It returns at once.
  func changed() {
    // Counted also while it is being forgotten. That may not work, and then it is still here.
    changes += 1
    lastChange = .now
    guard !isEnded else { return }
    if standing != .failed, standing != .keeping { standing = .keeping }
    saveSoon(after: Self.delay)
  }

  /// Something is different that only the list of documents shows, such as that it was opened. It is saved like the
  /// rest, but nobody is told or asked if it can't be, because nothing is lost.
  func touch() {
    isTouched = true
    saveSoon(after: Self.delay)
  }

  /// Things may be kept somewhere else now than before.
  func follow() {
    guard !isInPlace else { return }
    if standing != .failed { standing = .keeping }
    saveSoon(after: Self.delay)
  }

  /// Something may have changed that stopped it before. Whoever asked for this hears about it if it hasn't.
  func tryAgain() {
    guard standing == .failed || isTouched else { return }
    told = nil
    waiting?.cancel()
    waiting = nil
    saveSoon(after: .zero)
  }

  private func saveSoon(after delay: Duration) {
    guard waiting == nil, !isEnded else { return }
    waiting = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      self?.waiting = nil
      try? await self?.save()
    }
  }

  /// Returns when everything up to now is safe, or throws what stopped it.
  func save() async throws {
    let wanted = changes
    var isReplaced = false
    while !isEnded, saved < wanted || isTouched || !isInPlace {
      let task =
        running
        ?? Task {
          defer { running = nil }
          try await write()
        }
      running = task
      do { try await task.value } catch StoreProblem.storeReplaced where !isReplaced {
        // It is said once, and the next attempt goes to the store that is there now.
        isReplaced = true
      }
    }
  }

  private func write() async throws {
    let stay = stay
    let isOnlyTouched = isSettled
    isTouched = false
    let late = Task { [weak self] in
      try? await Task.sleep(for: Self.patience)
      if let self, !Task.isCancelled, standing == .keeping { isSlow = true }
    }
    defer { late.cancel() }
    do {
      // The store has opened since, and what is there already stays beside it. From here on nobody but this one has the
      // work that was in memory.
      if !isInPlace {
        if let work {
          keeper.takeFromMemory(work.document)
          before = work.document
        }
        (work, attached) = (nil, [:])
      }
      while work == nil {
        let new = try await keeper.work.begin(file)
        guard stay == self.stay else { return await new.abandon() }
        // It may have opened just now.
        if new.lastsAfterQuitting == keeper.lasts { work = new } else { await new.abandon() }
      }
      if let old = before, let work, work.lastsAfterQuitting {
        keeper.moved(old, to: work.document)
        before = nil
      }
      // Files first. A state that names one that isn't there couldn't be opened again. The store may
      // have been deleted since, and those files with it.
      if !attached.isEmpty, let there = try await work?.attachments() {
        attached = attached.filter { there.contains($0.value) }
      }
      var collected = content()
      while let next = collected?.added.first(where: { attached[$0.digest] == nil }) {
        let id = try await work?.attach(next.contents, named: next.name)
        guard stay == self.stay else { return }
        attached[next.digest] = id
        // Something may have been done meanwhile.
        collected = content()
      }
      guard let work, var content = collected else {
        // Whoever worked on it is gone, without closing it.
        if stay == self.stay { isEnded = true }
        return
      }
      content.state.added = content.added.compactMap { item in
        attached[item.digest].map { .init(id: $0, digest: item.digest, name: item.name) }
      }
      content.state.glance.file = content.own.flatMap { attached[$0] }
      content.state.glance.continues = content.state.glance.continues.map(keeper.number)
      content.state.unanswered = content.state.unanswered.map(keeper.number)
      let now = changes
      work.update(content.state)
      try await work.flush()
      guard stay == self.stay else { return }
      saved = max(saved, now)
      await letGoOfFiles(except: Set(content.state.added.map(\.id)), in: work)
      guard stay == self.stay else { return }
      if !isOnlyTouched { savedAt = .now }
      succeeded()
    } catch {
      if stay == self.stay { failed(error, isOnlyTouched: isOnlyTouched) }
      throw error
    }
  }

  /// Someone may exchange photos all day. Only once a state is safe that doesn't name them any more can they go: until
  /// then the one before it is on disk, and couldn't be opened without them.
  private func letGoOfFiles(except named: Set<AttachmentID>, in work: any OpenWork) async {
    guard attached.count > named.count + Self.spareFiles else { return }
    attached = attached.filter { named.contains($0.value) }
    try? await work.keepOnly(named)
  }

  private func succeeded() {
    failures = 0
    problem = nil
    if !wasKept { onKept() }
    wasKept = true
    if told != nil {
      told = nil
      onProblem(nil)
    }
    guard isSettled else { return saveSoon(after: Self.delay) }
    resting?.cancel()
    resting = Task { [weak self, lastChange] in
      try? await Task.sleep(until: lastChange + Self.rest, clock: .continuous)
      guard let self, !Task.isCancelled, isSettled else { return }
      standing = .kept
      onKept()
    }
  }

  private func failed(_ error: any Error, isOnlyTouched: Bool) {
    guard !isEnded else { return }
    failures += 1
    let problem = error as? StoreProblem
    isTouched = isTouched || isOnlyTouched
    guard problem != .storeReplaced else { return saveSoon(after: Self.delay) }
    // That it was forgotten elsewhere has to be known, whatever was to be saved.
    if !isOnlyTouched || problem == .forgotten {
      self.problem = error
      standing = .failed
      if told != "\(error)" {
        told = "\(error)"
        onProblem(error)
      }
    }
    // Trying again won't bring back what someone forgot.
    guard problem != .forgotten else { return isTouched = false }
    saveSoon(after: min(Self.delay * (1 << min(failures, 6)), Self.longestPause))
  }

  /// Lets go of what it was kept as. The next change makes new work of it, wherever that is kept then.
  private func letGo() {
    leave()
    saved = changes
    (savedAt, problem) = (nil, nil)
    standing = .nothingYet
  }

  /// It was forgotten while it was open, and is to be kept again all the same.
  func keepAgain() {
    letGo()
    changed()
  }

  // MARK: The end

  /// Saves until nothing is left, also what is done in the meantime.
  func settle() async throws {
    while !isSettled { try await save() }
  }

  /// Hands over what it was kept as, for whoever closes it. Everything has to be settled.
  func release() -> (any OpenWork)? {
    let work = work
    letGo()
    return work
  }

  /// Saves what is left, and lets another window open it. If it throws, nothing was given up.
  func close() async throws {
    try await settle()
    if isTouched { try? await save() }
    guard let work = release() else { return }
    // Everything that was done is safe. What isn't is at most what the list shows.
    do { try await work.close() } catch { await work.abandon() }
  }

  /// Lets another window open it without the last changes, because the person agreed to that.
  func giveUp() async { await release()?.abandon() }

  /// Saves nothing while `forget` deletes what these keep, and nothing after that if it was begun. Returns what stopped
  /// it before all of it was gone, and throws only if nothing was deleted.
  static func stop(_ savers: [Saver], for forget: () async throws -> Void) async throws -> StoreProblem? {
    for saver in savers { saver.isEnded = true }
    let left: StoreProblem?
    do { left = try await leftover(of: forget) } catch {
      for saver in savers {
        saver.isEnded = false
        guard !saver.isSettled else { continue }
        saver.standing = .keeping
        saver.saveSoon(after: delay)
      }
      throw error
    }
    for saver in savers { saver.leave() }
    return left
  }

  private func leave() {
    stay += 1
    isTouched = false
    resting?.cancel()
    waiting?.cancel()
    (waiting, work, attached) = (nil, nil, [:])
  }
}
