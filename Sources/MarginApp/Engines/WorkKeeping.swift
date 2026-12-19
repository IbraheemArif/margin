import Foundation
import MarginUI
import PrivateStore

/// The person's details that a blank can ask for. The names are those of the fields in the settings.
public enum DetailKind: String, Sendable, Codable, CaseIterable {
  case name, phone, email, address, city, postcode, birthDate
}

public struct StoredSignature: Identifiable, Equatable, Sendable, Codable {
  public var id: UUID
  public var strokes: [InkStroke]

  public init(id: UUID = UUID(), strokes: [InkStroke]) {
    self.id = id
    self.strokes = strokes
  }
}

/// Keeps work, details and signatures, and really deletes them when asked.
///
/// Work belongs to a file and not to what is in it: two people's copies of one blank form hold the
/// same bytes. `Match` says what a file can be, and only the person can decide the rest.
public protocol WorkKeeping: Sendable {
  /// False if everything is gone when the app quits. The window says so, and quitting asks first.
  var lastsAfterQuitting: Bool { get }

  func find(_ file: OpenedFile) async throws -> Match
  /// Every document there is work on, the last one changed first.
  func documents() async throws -> [Document]
  /// How a document stands, without opening it.
  func glance(at document: DocumentID) async throws -> WorkGlance

  /// Starts new work on a file. Nothing is kept until its first `update`.
  func begin(_ file: OpenedFile) async throws -> any OpenWork
  /// Starts with a copy of the work on another document, which stays as it is.
  func begin(_ file: OpenedFile, copying other: DocumentID) async throws -> any OpenWork
  /// Goes on with work that was kept. The file has to hold what it held then.
  func resume(_ document: DocumentID, in file: OpenedFile) async throws -> any OpenWork

  func forget(_ document: DocumentID) async throws
  func forgetEverything() async throws

  func details() async throws -> [DetailKind: String]
  /// Changes these details, or with nil deletes them. Others stay, also ones the caller doesn't know.
  func change(_ details: [DetailKind: String?]) async throws
  func signatures() async throws -> [StoredSignature]
  /// Puts these in the place of the ones the caller knew. Any others stay.
  func keep(_ signatures: [StoredSignature], insteadOf known: Set<StoredSignature.ID>) async throws
}

/// The work on one open document. There is only ever one of these for a document, so two windows
/// can't write over each other.
public protocol OpenWork: Sendable {
  var document: DocumentID { get }
  /// What was kept before, or nil for new work.
  var restored: WorkState? { get }

  /// Takes the newest state. It returns at once, and `flush` says when it is safe.
  func update(_ state: WorkState)
  /// Returns when the last update is safe, or throws what stopped it.
  func flush() async throws
  /// The same, and lets another window open the document. If it throws, nothing was given up.
  func close() async throws

  /// Keeps a file that was added. It may not be there any more the next time.
  func attach(_ contents: Data, named name: String) async throws -> AttachmentID
  func attachment(_ id: AttachmentID) async throws -> Data
  /// The files that are there.
  func attachments() async throws -> Set<AttachmentID>
  /// Deletes every other file that was added.
  func keepOnly(_ used: Set<AttachmentID>) async throws
}
