import Foundation

/// One open document and the saving of it. Only one of these can exist for a document at a time, in
/// this process or another, so two windows can never save over each other.
///
/// `State` is the app's own description of the work. It should say which version of itself it is, and
/// throw when it is asked to decode a newer one: the record is then left alone instead of being saved
/// again without the parts this version doesn't know. Arrays and values inside each other can go about 500
/// levels deep.
public final class DocumentWork<State: Codable & Sendable>: Sendable {
  /// What was saved before, or nil for a document that is new.
  public let restored: State?
  public var document: DocumentID { DocumentID(session.id) }

  private let session: Session
  private let store: PrivateStore

  init(new session: Session, in store: PrivateStore) {
    restored = nil
    self.session = session
    self.store = store
  }

  /// - Parameter isCopy: The state is that of another document. Nothing of it is saved before the first
  ///   `update`, because it may have to be changed for this one first. Otherwise what was there is saved again,
  ///   so that the document counts as the last one used and its place is up to date if the file was moved.
  init(_ saved: Data, _ session: Session, in store: PrivateStore, isCopy: Bool) throws {
    restored = try decodeState(saved)
    self.session = session
    self.store = store
    if !isCopy { session.update(isMade: false) { saved } }
  }

  deinit { session.closeWhenSaved() }

  /// Call this with every change. It returns at once, and the newest state is saved about a second
  /// later, away from the main thread.
  public func update(_ state: State) {
    session.update { try Self.encode(state) }
  }

  /// Returns when every change so far is on disk. `PrivateStore.flush` does it for all documents.
  public func flush() async throws { try await session.saveNow() }

  /// Saves what is left and lets another window open the document. If it throws, nothing was given up
  /// and it can be called again.
  public func close() async throws { try await session.close() }

  /// Lets another window open the document without the changes that couldn't be saved. Only for when the person
  /// has agreed to that.
  public func abandon() { session.end(.closed) }

  /// Keeps a copy of a file that the state refers to, such as a PDF whose pages were added. Put the
  /// result in the state. Cancelling the task stops it and leaves nothing behind.
  public func attach(_ contents: Data, named name: String) async throws -> AttachmentID {
    let id = AttachmentID()
    try await store.attach(contents, named: name, as: id, to: session)
    return id
  }

  public func attachment(_ id: AttachmentID) async throws -> Attachment {
    try await store.attachment(id, of: session.id)
  }

  /// Every file that is kept for this document.
  public func attachments() async throws -> Set<AttachmentID> {
    try await store.attachments(of: session.id)
  }

  /// Deletes the other ones. Undo may still need a file that no page uses, so only do this when
  /// nothing can bring it back, such as just after opening.
  public func keepOnly(_ used: Set<AttachmentID>) async throws {
    try await store.keepOnly(used, of: session)
  }

  // MARK: Encoding

  private static func encode(_ state: State) throws -> Data {
    do {
      return try withRoomToNest {
        // Not a property list. That writes "nothing" as a certain text, and reads the same text as
        // nothing when a person typed it.
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
          positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        let data = try encoder.encode(Envelope(state: state))
        // There are values that can be written and not read. Better to say now that it can't be saved
        // than to say that it was and never open it again.
        _ = try stateDecoder.decode(Envelope<State>.self, from: data)
        return data
      }
    } catch {
      // The original error can quote the value that failed.
      throw StoreProblem.cannotBeEncoded
    }
  }
}

/// Not every coder takes a bare number or text.
private struct Envelope<State> {
  let state: State
}

extension Envelope: Encodable where State: Encodable {}
extension Envelope: Decodable where State: Decodable {}

private var stateDecoder: JSONDecoder {
  let decoder = JSONDecoder()
  decoder.nonConformingFloatDecodingStrategy = .convertFromString(
    positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
  return decoder
}

/// Reads a state, or the part of one that a smaller type asks for.
func decodeState<State: Decodable & Sendable>(_ data: Data) throws -> State {
  do {
    return try withRoomToNest {
      // The first stores were written with property lists.
      let isPropertyList = data.starts(with: Data("bplist".utf8))
      return isPropertyList
        ? try PropertyListDecoder().decode(Envelope<State>.self, from: data).state
        : try stateDecoder.decode(Envelope<State>.self, from: data).state
    }
  } catch {
    throw StoreProblem.notUnderstood
  }
}

extension DocumentWork: CustomStringConvertible, CustomReflectable {
  public var description: String { "DocumentWork" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}
