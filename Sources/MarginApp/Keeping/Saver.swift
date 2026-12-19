import Foundation
import MarginCore
import Observation
import PrivateStore

/// Keeps the work on one open document, without anyone having to ask for it.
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

  public private(set) var standing = Standing.nothingYet
  /// The document in the store. Nil until there is something to keep.
  public var document: DocumentID? { work?.document }

  @ObservationIgnored private let keeper: Keeper
  @ObservationIgnored private let file: OpenedFile
  @ObservationIgnored private var work: (any OpenWork)?
  /// Files and photos that are kept beside the state, each of them once.
  @ObservationIgnored private var attached: [ContentDigest: AttachmentID] = [:]
  @ObservationIgnored private var changes = 0
  @ObservationIgnored private var saved = 0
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
  }

  /// How long a change may wait for others.
  private static let delay = Duration.milliseconds(700)
  private static let longestPause = Duration.seconds(20)
  /// The bar says that all is kept only after a moment without a change. Saves happen in between while
  /// someone types slowly, and the words would come and go with every letter.
  private static let rest = Duration.seconds(1.4)

  init(_ file: OpenedFile, in keeper: Keeper) {
    (self.file, self.keeper) = (file, keeper)
  }

  /// Goes on with work that was kept. What was kept here before has to be closed first.
  func take(_ restored: RestoredWork) {
    work = restored.work
    attached = Dictionary(
      restored.state.added.map { ($0.digest, $0.id) }, uniquingKeysWith: { first, _ in first })
    saved = changes
    standing = .kept
  }

  /// Whether nothing would be lost if the app were gone now.
  var isSettled: Bool { isEnded || saved == changes }

  // MARK: Saving

  /// Something is different. It returns at once.
  func changed() {
    guard !isEnded else { return }
    changes += 1
    lastChange = .now
    if standing != .failed, standing != .keeping { standing = .keeping }
    saveSoon(after: Self.delay)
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
    while saved < wanted, !isEnded {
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
    do {
      if work == nil {
        let new = try await keeper.work.begin(file)
        guard stay == self.stay else { return try await new.close() }
        work = new
      }
      // Files first. A state that names one that isn't there couldn't be opened again. The store may
      // have been deleted since, and those files with it.
      if !attached.isEmpty, let there = try await work?.attachments() {
        attached = attached.filter { there.contains($0.value) }
      }
      while let next = content()?.added.first(where: { attached[$0.digest] == nil }) {
        let id = try await work?.attach(next.contents, named: next.name)
        guard stay == self.stay else { return }
        attached[next.digest] = id
      }
      guard let work, var content = content() else {
        // Whoever worked on it is gone, without closing it.
        if stay == self.stay { isEnded = true }
        return
      }
      content.state.added = content.added.compactMap { item in
        attached[item.digest].map { .init(id: $0, digest: item.digest, name: item.name) }
      }
      let now = changes
      work.update(content.state)
      try await work.flush()
      guard stay == self.stay else { return }
      saved = max(saved, now)
      succeeded()
    } catch {
      if stay == self.stay { failed(error) }
      throw error
    }
  }

  private func succeeded() {
    failures = 0
    if !wasKept { onKept() }
    wasKept = true
    if told != nil {
      told = nil
      onProblem(nil)
    }
    guard saved == changes else { return saveSoon(after: Self.delay) }
    resting?.cancel()
    resting = Task { [weak self, lastChange] in
      try? await Task.sleep(until: lastChange + Self.rest, clock: .continuous)
      guard let self, !Task.isCancelled, saved == changes else { return }
      standing = .kept
      onKept()
    }
  }

  private func failed(_ error: any Error) {
    guard !isEnded else { return }
    failures += 1
    guard error as? StoreProblem != .storeReplaced else { return saveSoon(after: Self.delay) }
    standing = .failed
    if told != "\(error)" {
      told = "\(error)"
      onProblem(error)
    }
    // Trying again won't bring back what someone forgot.
    guard error as? StoreProblem != .forgotten else { return }
    saveSoon(after: min(Self.delay * (1 << min(failures, 6)), Self.longestPause))
  }

  /// Lets go of what it was kept as. The next change makes new work of it, wherever that is kept then.
  func letGo() {
    leave()
    saved = changes
    standing = .nothingYet
  }

  /// Keeps it as new work from now on.
  func moveHouse() {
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
    try await release()?.close()
  }

  /// Saves nothing while `forget` deletes what these keep, and nothing after that if it worked.
  static func stop(_ savers: [Saver], for forget: () async throws -> Void) async throws {
    for saver in savers { saver.isEnded = true }
    do { try await forget() } catch {
      for saver in savers {
        saver.isEnded = false
        if saver.saved < saver.changes { saver.saveSoon(after: delay) }
      }
      throw error
    }
    for saver in savers { saver.leave() }
  }

  private func leave() {
    stay += 1
    resting?.cancel()
    waiting?.cancel()
    (waiting, work, attached) = (nil, nil, [:])
  }
}
