import CryptoKit
import Foundation

/// Everything the app remembers, encrypted on this Mac: the person's details and signatures, and for
/// each PDF the state of the work on it. It never writes to a PDF, and it never writes a log.
///
/// Everything here can be called from the main thread. The work happens on a queue of its own.
public actor PrivateStore {
  /// What to do when there are records and the key that opens them is gone or is another one.
  public enum LostKey: Sendable {
    /// Throw `keyMissing` or `keyDoesNotFit`, so the person can be told. Nothing is touched.
    case explain
    /// Set the old records aside and start with an empty store. Only after the person agreed to it.
    case startAgain
  }

  package struct Options: Sendable {
    package var saveDelay = Duration.seconds(1)
    /// Waits until the delay is over. A test says itself when that is.
    package var wait: @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    package var patience = Duration.seconds(10)
    package var format = Format.released
    package var now: @Sendable () -> Date = { Date() }
    package var step: @Sendable (Kind, WriteStep) throws -> Void = { _, _ in }

    package init() {}
  }

  private struct WeakSession {
    weak var session: Session?
  }

  // Reading and writing block, and the threads that Swift's tasks share must not be blocked.
  private let queue = DispatchSerialQueue(label: "private store", qos: .userInitiated)
  public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  private let records: Records
  private let options: Options

  private var cards: [UUID: Document] = [:]
  private var sessions: [UUID: WeakSession] = [:]
  /// Which list `cards` and `Session.isKnown` are about.
  private var epoch = 0

  // MARK: Opening

  /// - Parameters:
  ///   - folder: A folder that only this store uses. It is made if it isn't there.
  ///   - onReport: Called once for everything that was found damaged or missing, on any thread.
  public static func open(
    at folder: URL, keys: any KeyKeeper, ifKeyIsLost: LostKey = .explain,
    onReport: @escaping @Sendable (Report) -> Void = { _ in }
  ) async throws -> PrivateStore {
    try await open(at: folder, keys: keys, ifKeyIsLost: ifKeyIsLost, options: Options(), onReport: onReport)
  }

  package static func open(
    at folder: URL, keys: any KeyKeeper, ifKeyIsLost: LostKey = .explain, options: Options,
    onReport: @escaping @Sendable (Report) -> Void = { _ in }
  ) async throws -> PrivateStore {
    let store = PrivateStore(folder, keys, options, onReport)
    try await store.start(ifKeyIsLost)
    return store
  }

  private init(
    _ folder: URL, _ keys: any KeyKeeper, _ options: Options, _ onReport: @escaping @Sendable (Report) -> Void
  ) {
    records = Records(folder, keys, options, onReport)
    self.options = options
  }

  private func start(_ lostKey: LostKey) throws {
    do {
      _ = try locked { $0.counter }
    } catch let problem as StoreProblem where problem == .keyMissing || problem == .keyDoesNotFit {
      guard lostKey == .startAgain else { throw problem }
      try records.setEverythingAside()
      _ = try locked { $0.counter }
    }
  }

  // MARK: The person

  public func details() throws -> Details {
    try locked { try person(.details, &$0) } ?? Details()
  }

  /// Reads, changes and saves in one step, so that two windows can't undo each other's changes.
  public func changeDetails(_ change: @Sendable (inout Details) throws -> Void) throws {
    try locked { ledger in
      var details = try person(.details, &ledger) ?? Details()
      try change(&details)
      guard details.fits else { throw StoreProblem.tooLarge }
      try write(person: details, .details, &ledger)
    }
  }

  /// In the order the person put them. The first one is the one to offer.
  public func signatures() throws -> [Signature] {
    try locked { try person(.signatures, &$0) } ?? []
  }

  public func changeSignatures(_ change: @Sendable (inout [Signature]) throws -> Void) throws {
    try locked { ledger in
      var signatures: [Signature] = try person(.signatures, &ledger) ?? []
      try change(&signatures)
      guard signatures.count <= StoreLimits.signatures, signatures.allSatisfy(\.fits) else {
        throw StoreProblem.tooLarge
      }
      try write(person: signatures, .signatures, &ledger)
    }
  }

  // MARK: Documents

  /// Asks the Keychain for the key again, the next time it is needed. macOS or the person refused it once, and
  /// nothing here asks twice by itself.
  public func askForKeyAgain() { records.askForKeyAgain() }

  /// Puts the key of this store back into the Keychain after a save threw `keyDoesNotFit`, and deletes the one that is
  /// in its place. Only if the person asked for it.
  public func putKeyBack() throws { try locked { _ in try records.putKeyBack() } }

  /// Looks for saved work for a file. It never changes anything, and it never guesses: see `Match`. Work
  /// that can't be read right now is not found. `onReport` is told about it.
  public func find(_ file: OpenedFile) throws -> Match {
    Match(file, among: try documents())
  }

  /// Every document there is work for, the last one saved first.
  public func documents() throws -> [Document] {
    try locked { try documents(&$0) }.sorted { $0.revision > $1.revision }
  }

  /// Reads the work on a document as it was last saved, without opening or changing it. It is for a list that shows
  /// how each one stands, so `Part` only needs to have what the list shows.
  public nonisolated func glance<Part: Decodable & Sendable>(
    at document: DocumentID, as part: Part.Type = Part.self
  ) async throws -> Part {
    // Understanding a large one takes a while, and others can be saved meanwhile.
    try decodeState(try await saved(document.value))
  }

  private func saved(_ id: UUID) throws -> Data {
    try locked { ledger in
      guard ledger.entries[id]?.state == .present else { throw StoreProblem.noSuchDocument }
      return try work(id, &ledger).1
    }
  }

  /// Starts work on a file. Nothing is stored until the first `update`.
  public func begin<State>(
    _ file: OpenedFile, as state: State.Type = State.self,
    onStatus: @escaping @Sendable (SaveStatus) -> Void = { _ in }
  ) throws -> DocumentWork<State> {
    let session = try locked { _ in
      let id = UUID()
      return newSession(id, file, claim: try records.claim(id), isKnown: false, onStatus)
    }
    return DocumentWork(new: session, in: self)
  }

  /// Goes on with saved work. The file has to have exactly the contents the work belongs to.
  public func resume<State>(
    _ document: DocumentID, in file: OpenedFile, as state: State.Type = State.self,
    onStatus: @escaping @Sendable (SaveStatus) -> Void = { _ in }
  ) throws -> DocumentWork<State> {
    let (session, saved) = try locked { ledger in
      let id = document.value
      guard ledger.entries[id]?.state == .present else { throw StoreProblem.noSuchDocument }
      let claim = try records.claim(id)
      do {
        let (card, saved) = try work(id, &ledger)
        guard card.contents == file.contents, card.byteCount == file.byteCount else {
          throw StoreProblem.contentsChanged
        }
        return (newSession(id, file, claim: claim, isKnown: true, onStatus), saved)
      } catch {
        claim?.removeFile()
        throw error
      }
    }
    return try work(saved, session, isCopy: false)
  }

  /// Starts work on a file with a copy of the work on another one, which stays as it is. This is also
  /// the way to take work over to a file whose contents changed, once the person has agreed.
  ///
  /// Nothing of it is there before the first `update`. So if the app is stopped before the state was made to fit
  /// its new file, it is as if nobody had asked for it. Files that were added to the other one and can't be read
  /// any more are missing here too: ask `attachments`.
  public func begin<State>(
    _ file: OpenedFile, copying other: DocumentID, as state: State.Type = State.self,
    onStatus: @escaping @Sendable (SaveStatus) -> Void = { _ in }
  ) async throws -> DocumentWork<State> {
    do {
      if let open = sessions[other.value]?.session { try await saveNow(open) }
    } catch StoreProblem.closed, StoreProblem.forgotten {
      // Changes that came too late were never part of the saved work.
    }
    let (session, saved, used) = try locked { ledger in
      guard ledger.entries[other.value]?.state == .present else { throw StoreProblem.noSuchDocument }
      let (_, saved) = try work(other.value, &ledger)
      let id = UUID()
      return (
        newSession(id, file, claim: try records.claim(id), isKnown: false, onStatus), saved,
        ledger.attachments(of: other.value).map { AttachmentID($0.attachment) }
      )
    }
    do {
      for id in used {
        do {
          let attachment = try await attachment(id, of: other.value)
          // The copy keeps the same names for them, because the state refers to them by those.
          try await attach(attachment.contents, named: attachment.name, as: id, to: session)
        } catch let problem as StoreProblem where problem.isGone {
          // It has been reported.
          continue
        }
      }
      return try work(saved, session, isCopy: true)
    } catch {
      if session.isKnown { try? forget(DocumentID(session.id)) }
      session.end(.closed)
      throw error
    }
  }

  /// Reads a file that was added to a document, without opening the document.
  public nonisolated func attachment(_ id: AttachmentID, of document: DocumentID) async throws -> Attachment {
    try await attachment(id, of: document.value)
  }

  private func work<State>(_ saved: Data, _ session: Session, isCopy: Bool) throws -> DocumentWork<State> {
    do {
      return try DocumentWork(saved, session, in: self, isCopy: isCopy)
    } catch {
      session.end(.closed)
      throw error
    }
  }

  /// Returns when every change in every open document is on disk. Call it before quitting, from
  /// `applicationShouldTerminate` with `terminateLater`. One that fails doesn't stop the others.
  public func flush() async throws {
    var problem: (any Error)?
    for open in sessions.values {
      do {
        if let session = open.session { try await saveNow(session) }
      } catch StoreProblem.forgotten, StoreProblem.closed {
        // Not being saved is what was asked for.
        continue
      } catch {
        problem = problem ?? error
      }
    }
    if let problem { throw problem }
  }

  /// That the store was replaced is only said once, and after that the same work can be saved to the one
  /// that is there now. There may not be a second chance, because the app is quitting.
  private func saveNow(_ session: Session) async throws {
    do { try await session.saveNow() } catch StoreProblem.storeReplaced { try await session.saveNow() }
  }

  // MARK: Forgetting

  /// Deletes the work on a document, the files added to it, and anything of it that was set aside. If
  /// it is open here, it stops being saved. docs/storage/PROTECTION.md says what deleting can't promise.
  public func forget(_ document: DocumentID) throws { try forget([document]) }

  /// The same for several that belong together. Either all of them go or none does, also if the app is stopped in
  /// the middle: what was begun is finished when the store is next opened. If it throws `partlyForgotten`, they can't
  /// be opened or saved any more, and something of them is still on the disk.
  public func forget(_ documents: [DocumentID]) throws {
    try locked { ledger in
      var claims: [FileLock] = []
      defer { for claim in claims { claim.removeFile() } }
      var open: [Session] = []
      var found: [UUID] = []
      for id in Set(documents.map(\.value)) {
        // Open here is fine. Open in another process is not, because it would go on as if it was there.
        if let session = sessions[id]?.session, session.ended == nil {
          open.append(session)
        } else if let claim = try records.claim(id) {
          claims.append(claim)
        }
        found += ledger.ids(of: id)
      }
      // One that was opened and never changed has nothing to delete.
      guard !found.isEmpty || !open.isEmpty else { throw StoreProblem.noSuchDocument }
      var left: StoreProblem?
      do { try records.remove(found, &ledger) } catch let problem as StoreProblem {
        guard case .partlyForgotten = problem else { throw problem }
        left = problem
      }
      for document in documents { cards[document.value] = nil }
      for session in open { session.end(.forgotten) }
      if let left { throw left }
    }
  }

  /// Deletes every record, everything that was set aside, and the key. Open documents stop being
  /// saved. The store can be used again afterwards and then makes a new key.
  public func forgetEverything() throws {
    try records.forgetEverything(onceDecided: endAll)
  }

  /// The same for a store that doesn't open, because its key is gone or refused, or because a newer version made it.
  ///
  /// - Parameter mayAskForKey: False if the Keychain has just refused it. Each time could put the same question on the
  ///   screen.
  public static func forgetEverything(at folder: URL, keys: any KeyKeeper, mayAskForKey: Bool = true) async throws {
    try await forgetEverything(at: folder, keys: keys, mayAskForKey: mayAskForKey, options: Options())
  }

  package static func forgetEverything(
    at folder: URL, keys: any KeyKeeper, mayAskForKey: Bool = true, options: Options
  ) async throws {
    try await PrivateStore(folder, keys, options) { _ in }.forgetUnopened(mayAskForKey)
  }

  private func forgetUnopened(_ mayAskForKey: Bool) throws {
    try records.forgetEverything(mayAskForKey: mayAskForKey, onceDecided: endAll)
  }

  /// What was set aside, so the person can be told that it is still there.
  public func setAside() throws -> [Report] {
    try records.setAside()
  }

  /// Whether there is anything for `deleteSetAside` to delete.
  public func hasSetAside() throws -> Bool {
    try locked { try records.hasSetAside($0) }
  }

  /// Deletes what was set aside, with the files that were added to a document that was. A document that
  /// is open somewhere keeps its files, because it is going to be saved again.
  public func deleteSetAside() throws {
    try locked { try records.deleteSetAside(&$0) }
  }

  // MARK: For open documents

  /// - Parameter isRepeated: Nothing was changed since it was opened.
  func save(_ state: Data, of session: Session, isRepeated: Bool) throws {
    try locked { ledger in
      try check(session, ledger)
      let card = Card(
        place: session.file.place, contents: session.file.contents, byteCount: session.file.byteCount,
        savedAt: options.now())
      let revision = try records.write(
        .document, session.id, front: encode(card), body: state, isRepeated: isRepeated, &ledger,
        isWanted: session.isStillOpen)
      session.isKnown = true
      cards[session.id] = Document(
        id: DocumentID(session.id), card: card, revision: revision,
        mayBeOlder: ledger.entries[session.id]?.mayBeOlder == true)
    }
  }

  nonisolated func attach(_ contents: Data, named name: String, as id: AttachmentID, to session: Session) async throws {
    guard contents.count <= StoreLimits.attachmentBytes else { throw StoreProblem.tooLarge }
    let label = Label(owner: session.id, attachment: id.value, name: name)
    let front = try encode(label)
    guard front.count <= StoreLimits.frontBytes else { throw StoreProblem.tooLarge }
    let place = try await reserve(label, frontCount: front.count, bodyCount: contents.count, session)
    do {
      // A large file takes a while. Other documents can be saved in the meantime.
      try place.incoming.write(place.header, front: front, body: contents, key: place.key) {
        try options.step(.attachment, $0)
      }
      try await commit(place, session)
    } catch {
      place.incoming.discard()
      await giveUp(place)
      throw (error as? DiskError).map(StoreProblem.init) ?? error
    }
  }

  nonisolated func attachment(_ id: AttachmentID, of document: UUID) async throws -> Attachment {
    let recordID = Self.recordID(document, id.value)
    let (record, label) = try await attachmentRecord(recordID)
    do {
      return Attachment(name: label.name, contents: try record.body())
    } catch let error as Unreadable {
      try await attachmentFailed(recordID, error)
      throw StoreProblem.noSuchAttachment
    }
  }

  func attachments(of document: UUID) throws -> Set<AttachmentID> {
    try locked { Set($0.attachments(of: document).map { AttachmentID($0.attachment) }) }
  }

  func keepOnly(_ used: Set<AttachmentID>, of session: Session) throws {
    try locked { ledger in
      try check(session, ledger)
      let unused = ledger.attachments(of: session.id).filter { !used.contains(AttachmentID($0.attachment)) }
      try records.remove(unused.map(\.id), &ledger)
    }
  }

  // MARK: Attachments in steps

  /// The same attachment belongs to a copy of a document under the same name, so the two records are
  /// told apart by which document they belong to.
  private static func recordID(_ document: UUID, _ attachment: UUID) -> UUID {
    var hasher = SHA256()
    withUnsafeBytes(of: document.uuid) { hasher.update(bufferPointer: $0) }
    withUnsafeBytes(of: attachment.uuid) { hasher.update(bufferPointer: $0) }
    var bytes = UUID_NULL
    withUnsafeMutableBytes(of: &bytes) { $0.copyBytes(from: Array(hasher.finalize().prefix(16))) }
    return UUID(uuid: bytes)
  }

  private func reserve(
    _ label: Label, frontCount: Int, bodyCount: Int, _ session: Session
  ) throws -> Records.Reserved {
    try locked { ledger in
      try check(session, ledger)
      guard ledger.attachments(of: session.id).count < StoreLimits.attachmentsPerDocument else {
        throw StoreProblem.tooLarge
      }
      // The document comes first, so that an attachment never belongs to nothing.
      if ledger.entries[session.id] == nil {
        ledger.entries[session.id] = Ledger.Entry(kind: Kind.document.rawValue)
      }
      let entry = Ledger.Entry(kind: Kind.attachment.rawValue, owner: session.id, attachment: label.attachment)
      let reserved = try records.reserve(
        Self.recordID(session.id, label.attachment), entry, frontCount: frontCount, bodyCount: bodyCount, &ledger)
      session.isKnown = true
      return reserved
    }
  }

  private func commit(_ place: Records.Reserved, _ session: Session) throws {
    try locked { ledger in
      try check(session, ledger)
      try records.commit(place, &ledger, isWanted: session.isStillOpen)
    }
  }

  private func giveUp(_ place: Records.Reserved) {
    try? locked { ledger in
      let id = place.header.id
      guard ledger.entries[id]?.revision == 0 else { return }
      try records.remove([id], &ledger)
    }
  }

  private func attachmentRecord(_ id: UUID) throws -> (RecordFile, Label) {
    try locked { ledger in
      guard let found = try records.read(id, .attachment, &ledger, { ($0, try decode(Label.self, try $0.front())) })
      else {
        throw StoreProblem.noSuchAttachment
      }
      return found
    }
  }

  private func attachmentFailed(_ id: UUID, _ error: Unreadable) throws {
    try locked { ledger in
      guard ledger.entries[id]?.state == .present else { return }
      throw records.failed(id, .attachment, error, &ledger)
    }
  }

  /// Throws if the document was forgotten, here or by another process, since it was opened, or if it is
  /// open somewhere else. Nothing of a document may be written before this.
  private func check(_ session: Session, _ ledger: Ledger) throws {
    try session.isStillOpen()
    let entry = ledger.entries[session.id]
    if entry == nil && session.isKnown || entry?.state == .forgotten {
      session.end(.forgotten)
      throw StoreProblem.forgotten
    }
    if !session.hasClaim { session.take(try records.claim(session.id)) }
  }

  private func newSession(
    _ id: UUID, _ file: OpenedFile, claim: FileLock?, isKnown: Bool,
    _ onStatus: @escaping @Sendable (SaveStatus) -> Void
  ) -> Session {
    let session = Session(
      id: id, file: file, store: self, claim: claim, isKnown: isKnown, delay: options.saveDelay,
      wait: options.wait, onStatus: onStatus)
    sessions = sessions.filter { $0.value.session?.ended == nil && $0.value.session != nil }
    sessions[id] = WeakSession(session: session)
    return session
  }

  // MARK: Records

  private func locked<Result>(_ work: (inout Ledger) throws -> Result) throws -> Result {
    do {
      return try records.locked { ledger in
        if records.epoch != epoch {
          epoch = records.epoch
          cards = [:]
          for open in sessions.values { open.session?.isKnown = false }
        }
        return try work(&ledger)
      }
    } catch let replaced as Replaced {
      // Only if someone asked for it. Otherwise the windows still have the work, and it may be the only
      // copy that is left.
      if replaced.isForgotten { endAll() }
      throw StoreProblem.storeReplaced
    }
  }

  private func endAll() {
    for open in sessions.values { open.session?.end(.forgotten) }
    sessions = [:]
    cards = [:]
  }

  // Fixed, because there is one of each. They only have to differ from each other.
  private static let detailsID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
  private static let signaturesID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3))

  private static func personID(_ kind: Kind) -> UUID { kind == .details ? detailsID : signaturesID }

  private func person<Value: Codable>(_ kind: Kind, _ ledger: inout Ledger) throws -> Value? {
    try records.read(Self.personID(kind), kind, &ledger) { try decode(Value.self, try $0.body()) }
  }

  private func write(person value: some Codable, _ kind: Kind, _ ledger: inout Ledger) throws {
    _ = try records.write(kind, Self.personID(kind), front: Data(), body: encode(value), &ledger)
  }

  private func work(_ id: UUID, _ ledger: inout Ledger) throws -> (Card, Data) {
    let found = try records.read(id, .document, &ledger) { (try decode(Card.self, try $0.front()), try $0.body()) }
    guard let found else { throw StoreProblem.noSuchDocument }
    return found
  }

  private func documents(_ ledger: inout Ledger) throws -> [Document] {
    var documents: [Document] = []
    for (id, entry) in ledger.entries where entry.kind == Kind.document.rawValue && entry.state == .present {
      if let known = cards[id], known.revision == entry.revision {
        documents.append(known)
        continue
      }
      do {
        let read = try records.read(id, .document, &ledger) {
          (try decode(Card.self, try $0.front()), $0.header.revision)
        }
        let mayBeOlder = ledger.entries[id]?.mayBeOlder == true
        let found = read.map { Document(id: DocumentID(id), card: $0, revision: $1, mayBeOlder: mayBeOlder) }
        if let found { documents.append(found) }
        cards[id] = found
      } catch StoreProblem.unreadable {
        // It has been reported, and one damaged record must not hide the others.
        continue
      } catch let problem as StoreProblem {
        // Neither must one that can't be read for another reason. It stays where it is.
        let why: Report.Why =
          switch problem {
          case .diskFailed: .unreachable
          case .madeByNewerVersion: .newerVersion
          default: .damaged
          }
        records.tell(Report(what: .document, why: why, isSetAside: false), about: id.uuidString)
      }
    }
    return documents
  }
}
