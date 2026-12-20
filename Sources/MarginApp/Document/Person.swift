import Foundation
import MarginUI
import Observation
import PrivateStore

/// The person's details and signatures. All windows share them.
@MainActor
@Observable
public final class Person {
  /// All that were saved of each kind, with the one to offer first at the front. One that is being changed in the
  /// settings may be empty for a moment.
  public private(set) var every: [DetailKind: [String]] = [:]
  public private(set) var signatures: [StoredSignature] = []
  @ObservationIgnored private let keeper: Keeper
  /// What is kept, as far as this knows.
  @ObservationIgnored private var kept = (details: [DetailKind: [String]](), signatures: [StoredSignature]())
  @ObservationIgnored private var waiting: Task<Void, Never>?
  @ObservationIgnored private var running: Task<Void, any Error>?
  @ObservationIgnored private var failures = 0
  /// What was said about it last.
  @ObservationIgnored private var told: String?

  public init(_ keeper: Keeper) {
    self.keeper = keeper
    keeper.add(self)
  }

  // MARK: Changing them

  /// The ones that are offered first.
  public var details: [DetailKind: String] { every.compactMapValues { values in values.first { !$0.isEmpty } } }

  public func set(_ details: [DetailKind: String]) { set(every: details.mapValues { [$0] }) }

  func set(every details: [DetailKind: [String]]) {
    guard details != every else { return }
    every = details
    keepSoon()
  }

  /// As many as fit in a menu that someone still reads.
  static let mostOfAKind = 12

  func isSaved(_ value: String, as kind: DetailKind) -> Bool {
    values(for: kind).contains { Self.same($0, value) }
  }

  /// Whether it is the same, however it is broken into lines.
  private static func same(_ a: String, _ b: String) -> Bool {
    func words(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    return words(a).caseInsensitiveCompare(words(b)) == .orderedSame
  }

  /// What can be offered for a kind, the likeliest first. The parts of a name come from the names.
  func values(for kind: DetailKind) -> [String] {
    if kind == .cityAndPostcode {
      let both = [details[.city], details[.postcode]].compactMap { $0 }
      return both.count == 2 ? [both.joined(separator: " ")] : []
    }
    var values = (every[kind] ?? []).filter { !$0.isEmpty }
    if kind == .givenName || kind == .familyName {
      for name in every[.name] ?? [] {
        let parts = name.split(separator: " ")
        guard parts.count > 1, let last = parts.last else { continue }
        let part = kind == .familyName ? String(last) : parts.dropLast().joined(separator: " ")
        if !values.contains(part) { values.append(part) }
      }
    }
    return values
  }

  /// Saves one more, which is then the first to be offered. Returns false if there are as many as can be saved. Letting
  /// go of one is up to the person.
  @discardableResult
  func save(_ value: String, as kind: DetailKind) -> Bool {
    guard !value.isEmpty, !isSaved(value, as: kind) else { return true }
    let others = (every[kind] ?? []).filter { !$0.isEmpty }
    guard others.count < Self.mostOfAKind else { return false }
    every[kind] = [value] + others
    keepSoon()
    return true
  }

  /// The one used last is offered first the next time.
  func prefer(_ value: String, as kind: DetailKind) {
    guard var values = every[kind], let index = values.firstIndex(where: { Self.same($0, value) }), index > 0 else {
      return
    }
    values.insert(values.remove(at: index), at: 0)
    every[kind] = values
    keepSoon()
  }

  private var filled: [DetailKind: [String]] {
    every.mapValues { $0.filter { !$0.isEmpty } }.filter { !$0.value.isEmpty }
  }

  /// How many signatures can be kept.
  static let mostSignatures = StoreLimits.signatures
  var isFull: Bool { signatures.count >= Self.mostSignatures }

  /// Returns false if there are as many as can be kept. Letting go of the oldest one is up to the person.
  @discardableResult
  public func add(_ strokes: [InkStroke]) -> Bool {
    guard !isFull else { return false }
    signatures.insert(StoredSignature(strokes: strokes), at: 0)
    keepSoon()
    return true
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
      for kind in DetailKind.allCases where (filled[kind] ?? []) == (kept.details[kind] ?? []) {
        every[kind] = new.details[kind]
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

  private var isChanged: Bool { filled != kept.details || signatures != kept.signatures }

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
        if told != "\(error)" {
          keeper.say(
            .personNotKept(error) { [weak self] in
              self?.told = nil
              self?.keeper.helpWithKey(after: error)
            })
        }
        told = "\(error)"
        keepSoon(after: .seconds(min(1 << failures, 20)))
        throw error
      }
      if failures > 0 { keeper.unsay("person") }
      (failures, told) = (0, nil)
    }
  }

  /// Writes only what was changed here. What couldn't be read stays as it is. Each thing is kept by itself, so that
  /// one that can't be doesn't hold up the others.
  private func write() async throws {
    let (details, signatures) = (filled, signatures)
    var problem: (any Error)?
    for kind in DetailKind.allCases where details[kind] != kept.details[kind] {
      do {
        try await keeper.work.change([kind: details[kind] ?? []])
        kept.details[kind] = details[kind]
      } catch { problem = problem ?? error }
    }
    if signatures != kept.signatures {
      do {
        try await keeper.work.keep(signatures, insteadOf: Set(kept.signatures.map(\.id)))
        kept.signatures = signatures
      } catch { problem = problem ?? error }
    }
    if let problem { throw problem }
  }

  /// They were deleted with everything else.
  func wereForgotten() {
    waiting?.cancel()
    waiting = nil
    (every, signatures, kept) = ([:], [], ([:], []))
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

  func keyMayBeThere() {
    guard failures > 0 else { return }
    waiting?.cancel()
    waiting = nil
    keepSoon(after: .zero)
  }
}
