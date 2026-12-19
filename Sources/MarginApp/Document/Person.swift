import Foundation
import MarginUI
import Observation

/// The person's details and signatures. All windows share them.
@MainActor
@Observable
public final class Person {
  public private(set) var details: [DetailKind: String] = [:]
  public private(set) var signatures: [StoredSignature] = []
  @ObservationIgnored private let work: any WorkKeeping
  @ObservationIgnored private var last: Task<Void, Never>?
  @ObservationIgnored var onProblem: (any Error) -> Void = { _ in }

  public init(_ work: any WorkKeeping) { self.work = work }

  public func load() async {
    do {
      details = try await work.details()
      signatures = try await work.signatures()
    } catch { onProblem(error) }
  }

  public func set(_ details: [DetailKind: String]) {
    let kept = details.filter { !$0.value.isEmpty }
    guard kept != self.details else { return }
    self.details = kept
    inOrder { try await $0.keep(kept) }
  }

  public func add(_ strokes: [InkStroke]) {
    signatures.insert(StoredSignature(strokes: strokes), at: 0)
    keepSignatures()
  }

  /// The one used last is the one that is used next.
  public func prefer(_ id: StoredSignature.ID) {
    guard let index = signatures.firstIndex(where: { $0.id == id }), index > 0 else { return }
    signatures.insert(signatures.remove(at: index), at: 0)
    keepSignatures()
  }

  public func delete(_ id: StoredSignature.ID) {
    signatures.removeAll { $0.id == id }
    keepSignatures()
  }

  private func keepSignatures() {
    let signatures = signatures
    inOrder { try await $0.keep(signatures) }
  }

  /// One after another, so that an older change never ends up over a newer one.
  private func inOrder(_ keep: @escaping @Sendable (any WorkKeeping) async throws -> Void) {
    let before = last
    last = Task { [work, weak self] in
      await before?.value
      do { try await keep(work) } catch { self?.onProblem(error) }
    }
  }

  public func settled() async { await last?.value }
}
