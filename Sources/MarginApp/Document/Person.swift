import Foundation
import MarginUI
import Observation

/// The person's details and signatures. All windows share them.
@MainActor
@Observable
public final class Person {
  public private(set) var details: [DetailKind: String] = [:]
  public private(set) var signatures: [StoredSignature] = []
  @ObservationIgnored private let keeper: Keeper
  /// What is kept, as far as this knows.
  @ObservationIgnored private var kept = (details: [DetailKind: String](), signatures: [StoredSignature]())
  @ObservationIgnored private var waiting: Task<Void, Never>?
  @ObservationIgnored private var running: Task<Void, any Error>?
  @ObservationIgnored private var failures = 0

  public init(_ keeper: Keeper) {
    self.keeper = keeper
    keeper.add(self)
  }

  // MARK: Changing them

  public func set(_ details: [DetailKind: String]) {
    let filled = details.filter { !$0.value.isEmpty }
    guard filled != self.details else { return }
    self.details = filled
    keepSoon()
  }

  public func add(_ strokes: [InkStroke]) {
    signatures.insert(StoredSignature(strokes: strokes), at: 0)
    keepSoon()
  }

  /// The one used last is the one that is used next.
  public func prefer(_ id: StoredSignature.ID) {
    guard let index = signatures.firstIndex(where: { $0.id == id }), index > 0 else { return }
    signatures.insert(signatures.remove(at: index), at: 0)
    keepSoon()
  }

  public func delete(_ id: StoredSignature.ID) {
    signatures.removeAll { $0.id == id }
    keepSoon()
  }

  // MARK: Keeping them

  /// Reads what is kept. What was changed here since the last time stays changed.
  public func load() async {
    do {
      let new = (details: try await keeper.work.details(), signatures: try await keeper.work.signatures())
      for kind in DetailKind.allCases where details[kind] == kept.details[kind] {
        details[kind] = new.details[kind]
      }
      let deleted = Set(kept.signatures.map(\.id)).subtracting(signatures.map(\.id))
      let added = signatures.filter { mine in
        !kept.signatures.contains { $0.id == mine.id } && !new.signatures.contains { $0.id == mine.id }
      }
      signatures = added + new.signatures.filter { !deleted.contains($0.id) }
      kept = new
      if isChanged { keepSoon() }
    } catch {
      keeper.say(.personNotRead(error))
    }
  }

  private var isChanged: Bool { details != kept.details || signatures != kept.signatures }

  /// A line of typing is one save and not one for each letter.
  private func keepSoon(after delay: Duration = .milliseconds(600)) {
    guard waiting == nil else { return }
    waiting = Task { [weak self] in
      try? await Task.sleep(for: delay)
      guard !Task.isCancelled else { return }
      self?.waiting = nil
      try? await self?.save()
    }
  }

  /// Returns when everything up to now is kept, or throws what stopped it.
  public func save() async throws {
    while isChanged {
      let task =
        running
        ?? Task {
          defer { running = nil }
          try await write()
        }
      running = task
      do { try await task.value } catch {
        failures += 1
        if failures == 1 { keeper.say(.personNotKept(error)) }
        keepSoon(after: .seconds(min(1 << failures, 20)))
        throw error
      }
      if failures > 0 { keeper.unsay("person") }
      failures = 0
    }
  }

  /// Writes only what was changed here. What couldn't be read stays as it is.
  private func write() async throws {
    let (details, signatures) = (details, signatures)
    var changes: [DetailKind: String?] = [:]
    for kind in DetailKind.allCases where details[kind] != kept.details[kind] {
      changes[kind] = .some(details[kind])
    }
    if !changes.isEmpty {
      try await keeper.work.change(changes)
      kept.details = details
    }
    if signatures != kept.signatures {
      try await keeper.work.keep(signatures, insteadOf: Set(kept.signatures.map(\.id)))
      kept.signatures = signatures
    }
  }

  /// They were deleted with everything else.
  func wereForgotten() {
    waiting?.cancel()
    waiting = nil
    (details, signatures, kept) = ([:], [], ([:], []))
  }
}

extension Person: KeeperListening {
  func storeOpened() async {
    // What was typed while the store was closed is all that is kept in memory.
    kept = ([:], [])
    await load()
  }

  /// They are still here, so they are kept again.
  func storeWasReplaced() {
    kept = ([:], [])
    Task { await load() }
  }
}
