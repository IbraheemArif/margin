import Foundation

/// A random number, which says nothing about the document.
public struct DocumentID: Hashable, Codable, Sendable, LosslessStringConvertible {
  let value: UUID

  init(_ value: UUID) { self.value = value }

  package init() { value = UUID() }

  public init?(_ description: String) {
    guard let value = UUID(uuidString: description) else { return nil }
    self.value = value
  }

  public var description: String { value.uuidString }

  public init(from decoder: any Decoder) throws { value = try decoder.singleValueContainer().decode(UUID.self) }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(value)
  }
}

/// A file that was added to a document. Keep this in the state that uses it.
public struct AttachmentID: Hashable, Codable, Sendable {
  let value: UUID

  init(_ value: UUID) { self.value = value }

  package init() { value = UUID() }

  public init(from decoder: any Decoder) throws { value = try decoder.singleValueContainer().decode(UUID.self) }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(value)
  }
}

public struct Attachment: Equatable, Sendable {
  public let name: String
  public let contents: Data

  package init(name: String, contents: Data) {
    self.name = name
    self.contents = contents
  }
}

/// A PDF there is saved work for.
public struct Document: Identifiable, Equatable, Sendable {
  public let id: DocumentID
  /// The file's name when the work was last saved.
  public var name: String { card.place.name }
  /// For showing only. Nothing depends on the clock being right.
  public var savedAt: Date { card.savedAt }

  let card: Card
  let revision: UInt64

  init(id: DocumentID, card: Card, revision: UInt64) {
    self.id = id
    self.card = card
    self.revision = revision
  }

  /// For work that is kept somewhere else than in a store, and is found by the same rules.
  /// - Parameter revision: Higher than that of everything saved before.
  package init(id: DocumentID, of file: OpenedFile, savedAt: Date, revision: UInt64) {
    let card = Card(place: file.place, contents: file.contents, byteCount: file.byteCount, savedAt: savedAt)
    self.init(id: id, card: card, revision: revision)
  }

  /// Where the file is now, or nil if it can't be found.
  ///
  /// In a sandboxed app, call `startAccessingSecurityScopedResource()` on the result before reading
  /// it. What is there can have changed, so pass it through `PrivateStore.find` like any other file.
  public func locate() -> URL? { card.place.locate() }
}

/// What is known about a PDF that was just opened.
public enum Match: Equatable, Sendable {
  case none
  /// The same file with the same contents, also if it was renamed or moved. Its work can be shown.
  case same(Document)
  /// The same file with the same contents, and more than one work on it, the last one saved first. That
  /// happens when it was open in two windows. Ask which one.
  case several([Document])
  /// A file with the same contents, newest work first, that can't be proven to be the same one: a copy,
  /// the same file on another disk or written again, or the same blank form for someone else. Nothing
  /// can tell these apart, so ask.
  case sameContents([Document])
  /// The file that was worked on, or another one in its place, and the contents are different now.
  /// The old work may not fit it any more, so don't show it without asking.
  case changed(Document)
}

extension Match {
  package init(_ file: OpenedFile, among documents: [Document]) {
    let newestFirst = documents.sorted { $0.revision > $1.revision }
    let alike = newestFirst.filter { $0.card.contents == file.contents && $0.card.byteCount == file.byteCount }
    let sameFile = { (document: Document) in document.card.place.isSameFile(as: file.place) }
    let samePath = { (document: Document) in document.card.place.isSamePath(as: file.place) }
    let works = alike.filter(sameFile)

    // The place isn't enough. The same blank form is downloaded again for the next person, and gets the
    // name that the last one had.
    if works.count > 1 {
      self = .several(works)
    } else if let document = works.first {
      self = .same(document)
    } else if !alike.isEmpty {
      self = .sameContents(alike)
    } else if let document = newestFirst.first(where: sameFile) ?? newestFirst.first(where: samePath) {
      self = .changed(document)
    } else {
      self = .none
    }
  }
}

/// The small part of a document's record, which can be read without its state.
struct Card: Codable, Equatable, Sendable {
  var place: Place
  /// SHA-256 of the PDF the work belongs to.
  var contents: Data
  var byteCount: Int
  var savedAt: Date
}

/// The small part of an attachment's record.
struct Label: Codable, Equatable, Sendable {
  var owner: UUID
  var attachment: UUID
  var name: String
}

extension Document: CustomStringConvertible, CustomReflectable {
  public var description: String { "Document" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension Attachment: CustomStringConvertible, CustomReflectable {
  public var description: String { "Attachment" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}
