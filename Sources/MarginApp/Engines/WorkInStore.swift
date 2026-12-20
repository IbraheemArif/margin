import Foundation
import MarginUI
import PrivateStore

// The core has a signature too: one that is ready to be put on a page.
import struct PrivateStore.Signature

/// Keeps everything in the encrypted store on this Mac.
public struct WorkInStore: WorkKeeping {
  public let lastsAfterQuitting = true
  private let store: PrivateStore
  /// Something else removed the store while the app was using it. The store says so only once, to
  /// whoever asks first.
  private let onReplaced: @Sendable () -> Void

  public init(_ store: PrivateStore, onReplaced: @escaping @Sendable () -> Void = {}) {
    self.store = store
    self.onReplaced = onReplaced
  }

  private func asking<Answer>(_ work: () async throws -> Answer) async throws -> Answer {
    do { return try await work() } catch StoreProblem.storeReplaced {
      onReplaced()
      throw StoreProblem.storeReplaced
    }
  }

  // MARK: Documents

  public func find(_ file: OpenedFile) async throws -> Match {
    try await asking { try await store.find(file) }
  }

  public func documents() async throws -> [Document] {
    try await asking { try await store.documents() }
  }

  public func glance(at document: DocumentID) async throws -> WorkGlance {
    try await asking {
      try await store.glance(at: document, as: WorkState.OnlyGlance.self).glance
    }
  }

  public func state(of document: DocumentID) async throws -> WorkState {
    try await asking { try await store.glance(at: document, as: WorkState.self) }
  }

  public func begin(_ file: OpenedFile) async throws -> any OpenWork {
    try await asking { opened(try await store.begin(file, onStatus: heard)) }
  }

  public func begin(_ file: OpenedFile, copying other: DocumentID) async throws -> any OpenWork {
    try await asking { opened(try await store.begin(file, copying: other, onStatus: heard)) }
  }

  public func resume(_ document: DocumentID, in file: OpenedFile) async throws -> any OpenWork {
    try await asking { opened(try await store.resume(document, in: file, onStatus: heard)) }
  }

  public func attachment(_ id: AttachmentID, of document: DocumentID) async throws -> Data {
    try await asking { try await store.attachment(id, of: document).contents }
  }

  public func forget(_ documents: [DocumentID]) async throws {
    try await asking { try await store.forget(documents) }
  }

  public func forgetEverything() async throws {
    try await asking { try await store.forgetEverything() }
  }

  public func hasSetAside() async throws -> Bool {
    try await asking { try await store.hasSetAside() }
  }

  public func deleteSetAside() async throws {
    try await asking { try await store.deleteSetAside() }
  }

  /// The Keychain said no once, and isn't asked again before this.
  func askForKeyAgain() async { await store.askForKeyAgain() }

  /// Another key has taken the place of the store's own in the Keychain, and somebody wants it back.
  func putKeyBack() async throws { try await asking { try await store.putKeyBack() } }

  /// The store also tries again by itself what it couldn't save.
  private func heard(_ status: SaveStatus) {
    if status == .failed(.storeReplaced) { onReplaced() }
  }

  private func opened(_ work: DocumentWork<WorkState>) -> any OpenWork {
    Opened(work: work, store: self)
  }

  private struct Opened: OpenWork {
    let work: DocumentWork<WorkState>
    let store: WorkInStore

    var lastsAfterQuitting: Bool { store.lastsAfterQuitting }
    var document: DocumentID { work.document }
    var restored: WorkState? { work.restored }
    func update(_ state: WorkState) { work.update(state) }
    func flush() async throws { try await work.flush() }
    func close() async throws { try await work.close() }
    func abandon() { work.abandon() }

    func attach(_ contents: Data, named name: String) async throws -> AttachmentID {
      try await store.asking { try await work.attach(contents, named: name) }
    }

    func attachment(_ id: AttachmentID) async throws -> Data {
      try await store.asking { try await work.attachment(id).contents }
    }

    func attachments() async throws -> Set<AttachmentID> {
      try await store.asking { try await work.attachments() }
    }

    func keepOnly(_ used: Set<AttachmentID>) async throws {
      try await store.asking { try await work.keepOnly(used) }
    }
  }

  // MARK: The person

  public func details() async throws -> [DetailKind: [String]] {
    let kept = try await asking { try await store.details() }
    let known = DetailKind.allCases.map { kind in
      (kind, kept.list.filter { $0.kind == kind.stored }.map(\.value))
    }
    return Dictionary(uniqueKeysWithValues: known.filter { !$0.1.isEmpty })
  }

  public func change(_ details: [DetailKind: [String]]) async throws {
    try await asking {
      try await store.changeDetails { kept in
        for (kind, values) in details {
          let before = kept.list.filter { $0.kind == kind.stored }
          let place = kept.list.firstIndex { $0.kind == kind.stored } ?? kept.list.count
          kept.list.removeAll { $0.kind == kind.stored }
          let new = values.map { value in before.first { $0.value == value } ?? Detail(kind.stored, value) }
          kept.list.insert(contentsOf: new, at: min(place, kept.list.count))
        }
      }
    }
  }

  public func signatures() async throws -> [StoredSignature] {
    try await asking { try await store.signatures() }.map(StoredSignature.init)
  }

  public func keep(
    _ signatures: [StoredSignature], insteadOf known: Set<StoredSignature.ID>
  ) async throws {
    try await asking {
      try await store.changeSignatures { kept in
        // One that is there already isn't turned into numbers again.
        kept =
          signatures.map { new in kept.first { $0.id == new.id } ?? Signature(new) }
          + kept.others(than: signatures, known)
      }
    }
  }
}

extension DetailKind {
  var stored: Detail.Kind {
    switch self {
    case .name: .fullName
    case .phone: .phone
    case .email: .email
    case .address: .street
    case .city: .city
    case .postcode: .postcode
    case .birthDate: .dateOfBirth
    case .givenName: .firstName
    case .familyName: .lastName
    case .cityAndPostcode: Detail.Kind(rawValue: "cityAndPostcode")
    }
  }
}

// The pad measures from its top, in points, and knows how wide the ink is. The store measures from
// the foot, and from 0 to 1.

/// Wider than any ink, and a power of two, so that nothing is rounded on the way.
private let widestInk = 8.0

extension Signature {
  fileprivate init(_ signature: StoredSignature) {
    self.init(
      id: signature.id,
      strokes: signature.strokes.map { stroke in
        stroke.points.map {
          Point(x: $0.x, y: -$0.y, pressure: min(max($0.width / widestInk, 0), 1))
        }
      })
  }
}

extension StoredSignature {
  fileprivate init(_ signature: Signature) {
    self.init(
      id: signature.id,
      strokes: signature.strokes.map { stroke in
        InkStroke(
          points: stroke.map { InkPoint(x: $0.x, y: -$0.y, width: $0.pressure * widestInk) })
      })
  }
}
