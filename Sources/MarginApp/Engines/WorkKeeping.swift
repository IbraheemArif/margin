import Foundation
import MarginCore
import MarginUI

/// The person's details that a blank can ask for. The names are those of the fields in the settings.
public enum DetailKind: String, Sendable, Codable, CaseIterable {
  case name, phone, email, address, city, postcode, birthDate
}

/// Everything to keep about one document. It never includes the document itself.
public struct KeptWork: Sendable {
  /// A file or photo that was added. Its place may be gone the next time, so its bytes are kept.
  public struct Added: Sendable {
    public var name: String
    public var digest: ContentDigest
    public var contents: Data
  }

  /// What the person said about blanks: which aren't any, and which were missed.
  public struct Blanks: Sendable, Equatable, Codable {
    public var ignored: [UUID: Set<String>] = [:]
    public var added: [UUID: [FormBlank]] = [:]
    public init() {}
  }

  /// Of the document, so that the work is found again wherever the file has gone.
  public var digest: ContentDigest
  public var name: String
  public var url: URL
  public var work: SavedWork
  public var added: [Added]
  public var blanks: Blanks
  /// How it stands, for the list of recent documents.
  public var waiting: Int
  public var heldDetails: Int
  public var heldPages: Int
  public var sentAt: Date?
  public var changedAt: Date
  /// A small picture of the first page, as a PNG.
  public var cover: Data?
  /// Height divided by width of the first page.
  public var aspect: Double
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
public protocol WorkKeeping: Sendable {
  /// False if everything is gone when the app quits. The window says so, and quitting asks first.
  var lastsAfterQuitting: Bool { get }

  func work(on document: ContentDigest) async throws -> KeptWork?
  func keep(_ work: KeptWork) async throws
  /// The last one changed first.
  func documents() async throws -> [KeptWork]
  func forget(_ document: ContentDigest) async throws
  func forgetEverything() async throws

  func details() async throws -> [DetailKind: String]
  func keep(_ details: [DetailKind: String]) async throws
  func signatures() async throws -> [StoredSignature]
  func keep(_ signatures: [StoredSignature]) async throws
}
