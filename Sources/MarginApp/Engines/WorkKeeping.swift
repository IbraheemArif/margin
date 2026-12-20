import Foundation
import MarginUI
import PrivateStore

/// The person's details that a blank can ask for. The names are those of the fields in the settings.
public enum DetailKind: String, Sendable, Codable, CaseIterable {
  case name, phone, email, address, city, postcode, birthDate
  /// Parts of the name. Unless they were saved by themselves, they are taken from it.
  case givenName, familyName
  /// *City, state and ZIP code* in one line. It is put together from the city and the postcode, and never saved.
  case cityAndPostcode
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
  /// All that is kept of it, also without opening it, so that nothing about it changes.
  func state(of document: DocumentID) async throws -> WorkState

  /// Starts new work on a file. Nothing is kept until its first `update`.
  func begin(_ file: OpenedFile) async throws -> any OpenWork
  /// Starts with a copy of the work on another document, which stays as it is. Nothing of it is kept until its first
  /// `update` either. Files that can't be read any more are missing in it.
  func begin(_ file: OpenedFile, copying other: DocumentID) async throws -> any OpenWork
  /// Goes on with work that was kept. The file has to hold what it held then.
  func resume(_ document: DocumentID, in file: OpenedFile) async throws -> any OpenWork

  /// Reads a file that is kept with a document, without opening it.
  func attachment(_ id: AttachmentID, of document: DocumentID) async throws -> Data

  /// Deletes all of these in one step. If this or one of the other two that delete throws
  /// `StoreProblem.partlyForgotten`, something was deleted, and otherwise nothing was.
  func forget(_ documents: [DocumentID]) async throws
  func forgetEverything() async throws
  /// Whether anything is there that can't be opened any more, because it was damaged or exchanged or its key is gone.
  func hasSetAside() async throws -> Bool
  func deleteSetAside() async throws

  /// All that were saved of each kind, with the one to offer first at the front.
  func details() async throws -> [DetailKind: [String]]
  /// Puts these in the place of everything of their kinds. Other kinds stay, also ones the caller doesn't know.
  func change(_ details: [DetailKind: [String]]) async throws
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
  /// The same as for the place it is kept in. This is the one to ask about a document: the place may be another one by
  /// now.
  var lastsAfterQuitting: Bool { get }

  /// Takes the newest state. It returns at once, and `flush` says when it is safe.
  func update(_ state: WorkState)
  /// Returns when the last update is safe, or throws what stopped it.
  func flush() async throws
  /// The same, and lets another window open the document. If it throws, nothing was given up.
  func close() async throws
  /// Lets go of it without what couldn't be saved.
  func abandon() async

  /// Keeps a file that was added. It may not be there any more the next time.
  func attach(_ contents: Data, named name: String) async throws -> AttachmentID
  func attachment(_ id: AttachmentID) async throws -> Data
  /// The files that are there.
  func attachments() async throws -> Set<AttachmentID>
  /// Deletes every other file that was added.
  func keepOnly(_ used: Set<AttachmentID>) async throws
}
