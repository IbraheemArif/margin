import Foundation
import PrivateStore
import os

/// Keeps everything until the app quits, and writes nothing anywhere.
///
/// The app uses it while the store can't be opened. Writing private things to disk in some other
/// way would break a promise it makes. Work is found by the same rules as in the store.
public actor WorkInMemory: WorkKeeping {
  public nonisolated let lastsAfterQuitting = false

  fileprivate struct Kept {
    var file: OpenedFile
    var state: WorkState
    var savedAt: Date
    var revision: UInt64
  }

  /// Shared with the open documents, which hand over a new state without waiting.
  fileprivate struct Shelf: Sendable {
    var works: [DocumentID: Kept] = [:]
    var added: [DocumentID: [AttachmentID: Data]] = [:]
    var open: Set<DocumentID> = []
    var revision: UInt64 = 0
  }

  private let shelf = OSAllocatedUnfairLock(initialState: Shelf())
  private var known: [DetailKind: [String]] = [:]
  private var names: [StoredSignature] = []

  public init(details: [DetailKind: String] = [:], signatures: [StoredSignature] = []) {
    known = details.mapValues { [$0] }
    names = signatures
  }

  // MARK: Documents

  public func find(_ file: OpenedFile) -> Match { Match(file, among: documents()) }

  public func documents() -> [Document] {
    shelf.withLock { shelf in
      shelf.works.sorted { $0.value.revision > $1.value.revision }.map { id, kept in
        Document(id: id, of: kept.file, savedAt: kept.savedAt, revision: kept.revision)
      }
    }
  }

  public func glance(at document: DocumentID) throws -> WorkGlance { try state(of: document).glance }

  public func state(of document: DocumentID) throws -> WorkState {
    try shelf.withLock { shelf in
      guard let kept = shelf.works[document] else { throw StoreProblem.noSuchDocument }
      return kept.state
    }
  }

  /// Whether more is kept than the names of files that were only looked at.
  var holdsWork: Bool {
    shelf.withLock { $0.works.values.contains { $0.state.glance.hasWork } } || !known.isEmpty
      || !names.isEmpty
  }

  struct Left: Sendable {
    let document: DocumentID
    let file: OpenedFile
    let state: WorkState
    let added: [AttachmentID: Data]
  }

  /// Hands over everything that no window has open, the oldest first. It isn't here any more then.
  nonisolated func takeWhatIsClosed() -> [Left] {
    shelf.withLock { shelf in
      let closed = shelf.works.filter { !shelf.open.contains($0.key) }
        .sorted { $0.value.revision < $1.value.revision }
      return closed.map { id, kept in
        defer { (shelf.works[id], shelf.added[id]) = (nil, nil) }
        return Left(document: id, file: kept.file, state: kept.state, added: shelf.added[id] ?? [:])
      }
    }
  }

  /// Lets go of one that is open, for whoever takes it somewhere else.
  nonisolated func drop(_ document: DocumentID) {
    shelf.withLock { shelf in
      (shelf.works[document], shelf.added[document]) = (nil, nil)
      shelf.open.remove(document)
    }
  }

  public func begin(_ file: OpenedFile) -> any OpenWork {
    let id = DocumentID()
    shelf.withLock { _ = $0.open.insert(id) }
    return Opened(document: id, restored: nil, file: file, shelf: shelf)
  }

  public func begin(_ file: OpenedFile, copying other: DocumentID) throws -> any OpenWork {
    let id = DocumentID()
    let state = try shelf.withLock { shelf in
      guard let kept = shelf.works[other] else { throw StoreProblem.noSuchDocument }
      shelf.open.insert(id)
      shelf.added[id] = shelf.added[other]
      return kept.state
    }
    return Opened(document: id, restored: state, file: file, shelf: shelf)
  }

  public func resume(_ document: DocumentID, in file: OpenedFile) throws -> any OpenWork {
    let state = try shelf.withLock { shelf in
      guard let kept = shelf.works[document] else { throw StoreProblem.noSuchDocument }
      guard shelf.open.insert(document).inserted else { throw StoreProblem.openElsewhere }
      return kept.state
    }
    return Opened(document: document, restored: state, file: file, shelf: shelf)
  }

  public func attachment(_ id: AttachmentID, of document: DocumentID) throws -> Data {
    guard let data = shelf.withLock({ $0.added[document]?[id] }) else { throw StoreProblem.noSuchAttachment }
    return data
  }

  public func forget(_ documents: [DocumentID]) { documents.forEach(drop) }

  public func forgetEverything() {
    shelf.withLock { $0 = Shelf(revision: $0.revision) }
    known = [:]
    names = []
  }

  public func hasSetAside() -> Bool { false }
  public func deleteSetAside() {}

  // MARK: The person

  public func details() -> [DetailKind: [String]] { known }
  public func change(_ details: [DetailKind: [String]]) {
    for (kind, values) in details { known[kind] = values.isEmpty ? nil : values }
  }
  public func signatures() -> [StoredSignature] { names }
  public func keep(_ signatures: [StoredSignature], insteadOf known: Set<StoredSignature.ID>) {
    names = signatures + names.others(than: signatures, known)
  }
}

extension Array where Element: Identifiable {
  /// Those that somebody who knew only `known` can't have meant to delete.
  func others(
    than new: [some Identifiable<Element.ID>], _ known: Set<Element.ID>
  ) -> [Element] {
    let new = Set(new.map(\.id))
    return filter { !known.contains($0.id) && !new.contains($0.id) }
  }
}

private final class Opened: OpenWork {
  let lastsAfterQuitting = false
  let document: DocumentID
  let restored: WorkState?
  private let file: OpenedFile
  private let shelf: OSAllocatedUnfairLock<WorkInMemory.Shelf>
  private let isOpen = OSAllocatedUnfairLock(initialState: true)

  init(
    document: DocumentID, restored: WorkState?, file: OpenedFile,
    shelf: OSAllocatedUnfairLock<WorkInMemory.Shelf>
  ) {
    (self.document, self.restored, self.file, self.shelf) = (document, restored, file, shelf)
  }

  deinit { close() }

  /// What was forgotten or closed isn't kept any more.
  private func change(_ work: @Sendable (inout WorkInMemory.Shelf) -> Void) {
    shelf.withLock { [document] in if $0.open.contains(document) { work(&$0) } }
  }

  func update(_ state: WorkState) {
    change { shelf in
      shelf.revision += 1
      shelf.works[document] = .init(
        file: file, state: state, savedAt: .now, revision: shelf.revision)
    }
  }

  func flush() throws {
    guard shelf.withLock({ $0.open.contains(document) }) else { throw StoreProblem.forgotten }
  }

  /// Only once. Somebody else may have opened it since.
  func close() {
    let wasOpen = isOpen.withLock { isOpen in
      defer { isOpen = false }
      return isOpen
    }
    if wasOpen { shelf.withLock { [document] in _ = $0.open.remove(document) } }
  }

  func abandon() { close() }

  func attach(_ contents: Data, named name: String) -> AttachmentID {
    let id = AttachmentID()
    change { $0.added[document, default: [:]][id] = contents }
    return id
  }

  func attachment(_ id: AttachmentID) throws -> Data {
    guard let data = shelf.withLock({ $0.added[document]?[id] }) else {
      throw StoreProblem.noSuchAttachment
    }
    return data
  }

  func attachments() -> Set<AttachmentID> {
    shelf.withLock { Set(($0.added[document] ?? [:]).keys) }
  }

  func keepOnly(_ used: Set<AttachmentID>) {
    change { $0.added[document] = $0.added[document]?.filter { used.contains($0.key) } }
  }
}
