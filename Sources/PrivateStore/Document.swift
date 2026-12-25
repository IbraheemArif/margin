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
  /// When it was last saved, which opening it does too. For showing only. Nothing depends on the clock being
  /// right.
  public var savedAt: Date { card.savedAt }

  let card: Card
  /// Higher than that of everything saved before. Two with the same one are the same version of the same work.
  public let revision: UInt64
  /// The list of what was saved last was lost, and an older version put in the place of the last one would look the same.
  /// Say so when it is opened. It is true until something in it is changed.
  public let mayBeOlder: Bool

  init(id: DocumentID, card: Card, revision: UInt64, mayBeOlder: Bool = false) {
    self.id = id
    self.card = card
    self.revision = revision
    self.mayBeOlder = mayBeOlder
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

  /// Where it was when the work was last saved.
  package var lastPlace: URL { URL(filePath: card.place.path) }
}

/// Every work that may belong to a PDF that was just opened. Each list begins with the one saved last, and
/// no work is in two of them.
public struct Match: Equatable, Sendable {
  /// The same file with the same contents, also if it was renamed or moved. Its work can be shown without
  /// asking. If there is more than one, it was begun twice, and only the person knows which is meant.
  public var same: [Document] = []
  /// Files with the same contents that can't be proven to be the same one: a copy, the same file on another
  /// disk or written again, or the same blank form for someone else. Nothing can tell these apart, so ask.
  public var sameContents: [Document] = []
  /// The file that was worked on, or another one in its place, and the contents are different now. The old
  /// work may not fit it any more, so don't show it without asking.
  public var changed: [Document] = []

  public var isEmpty: Bool { same.isEmpty && sameContents.isEmpty && changed.isEmpty }
}

extension Match {
  package init(_ file: OpenedFile, among documents: [Document]) {
    for document in documents.sorted(by: { $0.revision > $1.revision }) {
      let isSameFile = document.isSameFile(as: file)
      if document.holdsTheSame(as: file) {
        // The place isn't enough. The same blank form is downloaded again for the next person, and gets the
        // name that the last one had.
        if isSameFile { same.append(document) } else { sameContents.append(document) }
      } else if isSameFile || document.card.place.isSamePath(as: file.place) {
        changed.append(document)
      }
    }
  }
}

extension Document {
  /// Whether the file holds exactly what the work belongs to.
  public func holdsTheSame(as file: OpenedFile) -> Bool {
    card.contents == file.contents && card.byteCount == file.byteCount
  }

  /// Whether it is the very file that was worked on, whatever is in it by now.
  public func isSameFile(as file: OpenedFile) -> Bool { card.place.isSameFile(as: file.place) }

  /// Whether the work on both is about the very same file with the same contents.
  public func isSameFile(as other: Document) -> Bool {
    card.place.isSameFile(as: other.card.place) && card.contents == other.card.contents
      && card.byteCount == other.card.byteCount
  }

  /// Whether the files lay in the same place when the work on them was last saved, or were the same one. If the other
  /// one is somewhere else by now, it only made room for this one, and belongs to somebody of its own.
  ///
  /// It may wait for the disk that the other one was on, so ask `wasInSamePlace` before.
  public func isInSamePlace(as other: Document) -> Bool {
    if card.place.isSameFile(as: other.card.place) { return true }
    return card.place.isSamePath(as: other.card.place) && !other.card.place.wasLeft
  }

  /// The same as far as it was noted, without asking any disk. If it isn't so, neither is the other.
  public func wasInSamePlace(as other: Document) -> Bool {
    wasSameFile(as: other) || card.place.isSamePath(as: other.card.place)
  }

  /// Whether the work on both is about the very same file, whatever was in it. No disk is asked for that either.
  public func wasSameFile(as other: Document) -> Bool { card.place.isSameFile(as: other.card.place) }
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
