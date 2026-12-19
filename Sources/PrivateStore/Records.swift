import CryptoKit
import Foundation

/// The store that was in use isn't there any more, and whatever is there now is another one.
struct Replaced: Error {
  /// True if another copy of the app forgot everything. False if something else deleted the store or put
  /// an older one back, which nobody asked the app to do.
  let isForgotten: Bool
}

/// The encrypted records in one folder, and the list of them. It knows nothing about documents being
/// open, and it isn't safe to use from two threads: `PrivateStore` owns it.
final class Records {
  private struct Loaded {
    let key: StoreKey
    /// The list as it was last read or saved, without changes that couldn't be saved.
    let list: Ledger
    /// False if the list had to be made again and couldn't be written, as in a read-only folder.
    var isOnDisk = true
  }

  // Fixed, because there is only one of each. Nothing depends on them being secret.
  private static let ledgerID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
  private static let forgettingID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4))

  private let folder: Folder
  private let keys: any KeyKeeper
  private let options: PrivateStore.Options
  private let onReport: @Sendable (Report) -> Void

  /// Nil while nothing is stored yet.
  private var loaded: Loaded?
  private var told: Set<String> = []
  /// Whether all of the folders and the lock were there before this look at the store. They are made
  /// before anything is saved and stay when everything is forgotten.
  private var wasFolderComplete = true

  /// Goes up when the list is not simply a later one of the list before. What is missing in it was then
  /// not necessarily forgotten.
  private(set) var epoch = 0

  init(
    _ folder: URL, _ keys: any KeyKeeper, _ options: PrivateStore.Options,
    _ onReport: @escaping @Sendable (Report) -> Void
  ) {
    self.folder = Folder(folder.path(percentEncoded: false))
    self.keys = keys
    self.options = options
    self.onReport = onReport
  }

  /// Runs with the store to itself, and with the list as it is on disk at this moment.
  func locked<Result>(_ work: (inout Ledger) throws -> Result) throws -> Result {
    try withLock {
      var ledger = try currentLedger()
      return try work(&ledger)
    }
  }

  private func withLock<Result>(_ work: () throws -> Result) throws -> Result {
    do {
      wasFolderComplete = try folder.make() && Disk.exists(folder.lock)
      let lock = try waitForLock()
      return try withExtendedLifetime(lock) { try work() }
    } catch let error as DiskError {
      throw StoreProblem(error)
    }
  }

  private func waitForLock() throws -> FileLock? {
    let limit = ContinuousClock.now + options.patience
    while true {
      do throws(DiskError) {
        if let lock = try FileLock(folder.lock) { return lock }
      } catch  where error.code == ENOENT {
        // A folder that can't be written to and has no lock. Nobody can change anything in it.
        return nil
      }
      guard ContinuousClock.now < limit else { throw StoreProblem.busy }
      usleep(2_000)
    }
  }

  private func currentLedger() throws -> Ledger {
    guard let known = loaded, known.isOnDisk else { return try load() }
    // Another process was asked to forget everything and didn't get to the end.
    if try isToForgetEverything(known.key) {
      loaded = nil
      throw Replaced(isForgotten: true)
    }
    let ledger: Ledger
    do {
      ledger = try readLedger(known.key)
    } catch Unreadable.disk(let code) {
      throw StoreProblem.diskFailed(code)
    } catch Unreadable.newerVersion {
      // Whoever tries again is told so. What is open stays open, because nothing has happened to it.
      loaded = nil
      throw StoreProblem.storeReplaced
    } catch let error as Unreadable {
      let ids = try recordIDs()
      // If the records are still there, only the list is lost, and it can be made again from them.
      guard error == .damaged || ids.contains(where: { isReadable($0, known.key) }) else {
        loaded = nil
        throw Replaced(isForgotten: wasForgotten(known.key, isListThere: error != .absent))
      }
      return try makeAgain(ids, known.key, because: error.reason ?? .damaged)
    }
    guard ledger.mark == known.list.mark, ledger.counter >= known.list.counter else {
      // Either the whole store is an older one now, or only its list is.
      let ids = try recordIDs()
      if ledger.mark == known.list.mark, isOlder(ledger, than: headers(ids, known.key)) {
        return try makeAgain(ids, known.key, because: .older)
      }
      loaded = nil
      throw Replaced(isForgotten: false)
    }
    // Another process had to make it again.
    if ledger.timesMade != known.list.timesMade { epoch += 1 }
    loaded = Loaded(key: known.key, list: ledger)
    return ledger
  }

  /// Only forgetting everything takes the key away. If that can't be told, the open work is kept.
  private func wasForgotten(_ key: StoreKey, isListThere: Bool) -> Bool {
    do {
      guard let found = try keys.load(), StoreKey(found).id == key.id else { return true }
    } catch {
      return false
    }
    // A key that was handed over is always there. The next best sign is a store that is empty and whole.
    return !keys.isOnlyMadeByAStore && !isListThere && wasFolderComplete && !wasUsed
  }

  private func recordIDs() throws -> [UUID] { try Disk.names(in: folder.records).compactMap(UUID.init) }

  private func isReadable(_ id: UUID, _ key: StoreKey) -> Bool {
    (try? RecordFile(folder.record(id), key: key, format: options.format))?.header.id == id
  }

  private func readLedger(_ key: StoreKey) throws -> Ledger {
    let record = try RecordFile(folder.ledger, key: key, format: options.format)
    guard record.header.id == Self.ledgerID, record.header.kind == .ledger else { throw Unreadable.damaged }
    let body = try record.body()
    guard let ledger = try? JSONDecoder().decode(Ledger.self, from: body) else { throw Unreadable.damaged }
    return ledger
  }

  private func key() throws -> StoreKey {
    if let key = loaded?.key { return key }
    return StoreKey(try keys.load() ?? keys.create())
  }

  /// If this throws, the list is as it was, in memory too.
  @discardableResult
  func save(_ ledger: inout Ledger) throws -> StoreKey {
    let key = try key()
    // Saved without its key, nothing could ever be opened again.
    if loaded != nil, try keys.putBack(key.original) {
      onReport(Report(what: .key, why: .missing, isSetAside: false))
    }
    var next = ledger
    next.counter &+= 1
    let body = try encode(next)
    guard body.count <= StoreLimits.ledgerBytes else { throw StoreProblem.tooLarge }
    let header = header(.ledger, Self.ledgerID, next.counter, next, bodyCount: body.count)
    try replace(folder.ledger, in: folder.root, header, front: Data(), body: body, key, sync: .complete)
    ledger = next
    loaded = Loaded(key: key, list: next)
    if !wasUsed { markAsUsed(true) }
    return key
  }

  private func header(
    _ kind: Kind, _ id: UUID, _ revision: UInt64, _ ledger: Ledger, frontCount: Int = 0, bodyCount: Int,
    ticket: UInt64? = nil
  ) -> Header {
    Header(
      format: options.format.current, kind: kind, id: id, revision: revision, frontCount: frontCount,
      bodyCount: bodyCount, store: ledger.mark, ticket: ticket ?? .random(in: .min ... .max))
  }

  // MARK: Reading and writing

  /// Returns nil if there is no such record. One that can't be read is set aside and reported, and
  /// after that there is no such record.
  func read<Value>(
    _ id: UUID, _ kind: Kind, _ ledger: inout Ledger, _ use: (RecordFile) throws -> Value
  ) throws -> Value? {
    guard let entry = ledger.entries[id], entry.state == .present, let key = loaded?.key else { return nil }
    do {
      let (record, isNews) = try open(id, kind, entry, key, &ledger)
      // If this can't be saved, the next one to look finds the same and does it again.
      if isNews { _ = try? save(&ledger) }
      return try use(record)
    } catch let error as Unreadable {
      if error == .absent, entry.revision == 0 { return nil }
      throw failed(id, kind, error, &ledger)
    }
  }

  /// Opens the record that the list expects. If it is one the list didn't get to hear of, the list is
  /// brought up to date, and the caller has to save it.
  private func open(
    _ id: UUID, _ kind: Kind, _ entry: Ledger.Entry, _ key: StoreKey, _ ledger: inout Ledger
  ) throws -> (RecordFile, isNews: Bool) {
    let record = try RecordFile(folder.record(id), key: key, format: options.format)
    guard record.header.id == id, record.header.kind == kind else { throw Unreadable.damaged }
    switch entry.fit(record.header) {
    case .current: return (record, false)
    case .older: throw Unreadable.older
    case .stranger: throw Unreadable.unexpected
    case .next:
      try adopt(record, entry, &ledger)
      return (record, true)
    }
  }

  private func adopt(_ record: RecordFile, _ entry: Ledger.Entry, _ ledger: inout Ledger) throws {
    let id = record.header.id
    ledger.entries[id] = entry.kind == Ledger.Entry.unread ? try newEntry(record) : entry.saved(record.header)
    ledger.counter = max(ledger.counter, record.header.revision)
  }

  private func newEntry(_ record: RecordFile) throws -> Ledger.Entry {
    var entry = Ledger.Entry(kind: record.header.kind.rawValue).saved(record.header)
    if record.header.kind == .attachment {
      let label = try decode(Label.self, try record.front())
      entry.owner = label.owner
      entry.attachment = label.attachment
    }
    return entry
  }

  func failed(_ id: UUID, _ kind: Kind, _ error: Unreadable, _ ledger: inout Ledger) -> StoreProblem {
    switch error {
    case .newerVersion: .madeByNewerVersion
    case .disk(let code): .diskFailed(code)
    case .absent, .damaged, .anotherKey, .older, .unexpected: setAside(id, kind, error.reason ?? .damaged, &ledger)
    }
  }

  @discardableResult
  private func setAside(_ id: UUID, _ kind: Kind, _ why: Report.Why, _ ledger: inout Ledger) -> StoreProblem {
    let report = setAside(id.uuidString, at: folder.record(id), kind.reported, why)
    ledger.entries[id]?.state = .gone
    // If this can't be saved, the next one to look finds the same and does it again.
    _ = try? save(&ledger)
    return .unreadable(report)
  }

  @discardableResult
  private func setAside(_ name: String, at path: String, _ what: Report.What, _ why: Report.Why) -> Report {
    let aside = AsideName(record: name, what: what, why: why)
    let isSetAside = (try? Disk.move(path, to: "\(folder.aside)/\(aside.text)", replacing: false)) != nil
    let report = Report(what: what, why: why, isSetAside: isSetAside)
    // What couldn't be moved is found again every time, and once is enough to say it.
    if isSetAside { onReport(report) } else { tell(report, about: name) }
    return report
  }

  /// For what stays where it is and is found again every time.
  func tell(_ report: Report, about name: String) {
    if told.insert("\(name) \(report.why)").inserted { onReport(report) }
  }

  /// Replaces a record, or makes it. The old one is there until the new one is whole.
  func write(
    _ kind: Kind, _ id: UUID, front: Data, body: Data, _ ledger: inout Ledger
  ) throws -> UInt64 {
    guard front.count <= StoreLimits.frontBytes, body.count <= kind.bodyLimit else { throw StoreProblem.tooLarge }
    try makeWay(kind, id, &ledger)
    var entry = Ledger.Entry(kind: kind.rawValue)
    if let listed = ledger.entries[id], listed.state == .present, listed.next != nil { entry = listed }
    ledger.entries[id] = entry
    // The list on disk has to expect it first: that there is such a record, its next ticket, and the
    // count. A record that isn't expected was therefore never just saved, and was put there.
    if loaded?.isOnDisk != true || loaded?.list.counter != ledger.counter || loaded?.list.entries[id] != entry {
      try save(&ledger)
    }
    let key = try key()
    let revision = ledger.counter &+ 1
    let header = header(
      kind, id, revision, ledger, frontCount: front.count, bodyCount: body.count, ticket: entry.next)
    // The list is written next and waits until everything has reached the disk, so here it is enough
    // that the order is kept.
    try replace(folder.record(id), in: folder.records, header, front: front, body: body, key, sync: .ordered)
    ledger.counter = revision
    ledger.entries[id] = entry.saved(header)
    try save(&ledger)
    return revision
  }

  /// Makes sure that what is about to be replaced is the last version of the same record. Anything else
  /// might be the only copy of something, and is set aside first.
  private func makeWay(_ kind: Kind, _ id: UUID, _ ledger: inout Ledger) throws {
    guard let entry = ledger.entries[id], entry.state == .present, let key = loaded?.key else {
      guard Disk.exists(folder.record(id)) else { return }
      let problem = setAside(id, kind, .unexpected, &ledger)
      guard !Disk.exists(folder.record(id)) else { throw problem }
      return
    }
    do {
      let (old, _) = try open(id, kind, entry, key, &ledger)
      _ = try old.front()
      if ledger.entries[id]?.next == nil { ledger.entries[id] = entry.saved(old.header) }
    } catch Unreadable.absent {
      return
    } catch let error as Unreadable {
      let problem = failed(id, kind, error, &ledger)
      guard case .unreadable(let report) = problem, report.isSetAside else { throw problem }
    }
  }

  private func replace(
    _ path: String, in parent: String, _ header: Header, front: Data, body: Data, _ key: StoreKey,
    sync: Descriptor.Sync
  ) throws {
    do {
      let incoming = try Incoming(in: folder.incoming)
      do {
        try incoming.write(header, front: front, body: body, key: key) { try options.step(header.kind, $0) }
        try incoming.finish(as: path, in: parent, sync: sync) { try options.step(header.kind, $0) }
      } catch {
        incoming.discard()
        throw error
      }
    } catch let error as DiskError {
      throw StoreProblem(error)
    }
  }

  /// Two steps, so that a crash in between can't leave a document half forgotten.
  func remove(_ ids: [UUID], _ ledger: inout Ledger) throws {
    guard !ids.isEmpty else { return }
    for id in ids { ledger.entries[id]?.state = .forgotten }
    do {
      try save(&ledger)
    } catch StoreProblem.diskFull {
      // There is no space to write down the plan, and deleting is what makes space.
    }
    try finishRemoving(Set(ids), &ledger)
    try save(&ledger)
  }

  private func finishRemoving(_ ids: Set<UUID>, _ ledger: inout Ledger) throws {
    for id in ids { try Disk.remove(folder.record(id)) }
    let names = Set(ids.map(\.uuidString))
    for name in try Disk.names(in: folder.aside) where AsideName(name).map({ names.contains($0.record) }) == true {
      try Disk.remove("\(folder.aside)/\(name)")
    }
    // A process that was killed while it saved one of them has left a whole copy there.
    removeLeftovers(in: folder.incoming)
    for id in ids { ledger.entries[id] = nil }
  }

  // MARK: Attachments

  struct Reserved: Sendable {
    let header: Header
    let entry: Ledger.Entry
    let key: StoreKey
    let incoming: Incoming
  }

  /// Lists a record before it is written. The writing can then happen without the store waiting.
  func reserve(
    _ id: UUID, _ entry: Ledger.Entry, frontCount: Int, bodyCount: Int, _ ledger: inout Ledger
  ) throws -> Reserved {
    ledger.entries[id] = entry
    let key = try save(&ledger)
    let header = header(
      .attachment, id, ledger.counter, ledger, frontCount: frontCount, bodyCount: bodyCount, ticket: entry.next)
    return Reserved(header: header, entry: entry, key: key, incoming: try Incoming(in: folder.incoming))
  }

  func commit(_ reserved: Reserved, _ ledger: inout Ledger) throws {
    let id = reserved.header.id
    try reserved.incoming.finish(as: folder.record(id), in: folder.records, sync: .ordered) {
      try options.step(.attachment, $0)
    }
    // Not the entry from the list, which may have been made again while the file was written.
    ledger.entries[id] = reserved.entry.saved(reserved.header)
    try save(&ledger)
  }

  // MARK: One window at a time

  /// Returns nil where nobody could save anyway, so that the work can still be looked at there.
  func claim(_ id: UUID) throws -> FileLock? {
    let lock: FileLock?
    do throws(DiskError) {
      lock = try FileLock("\(folder.claims)/\(id.uuidString)")
    } catch {
      guard StoreProblem(error) == .readOnly || error.code == ENOENT else { throw error }
      // If records can be written and claims can't, two windows could save over each other.
      guard access(folder.records, W_OK) == 0 else { return nil }
      throw StoreProblem.readOnly
    }
    guard let lock else { throw StoreProblem.openElsewhere }
    return lock
  }

  // MARK: What was set aside

  func setAside() throws -> [Report] {
    try withLock { try Disk.names(in: folder.aside).compactMap { AsideName($0)?.report } }
  }

  func deleteSetAside(_ ledger: inout Ledger) throws {
    for name in try Disk.names(in: folder.aside) { try Disk.remove("\(folder.aside)/\(name)") }
    var ids: [UUID] = []
    var claims: [FileLock] = []
    defer { for claim in claims { claim.removeFile() } }
    for (id, entry) in ledger.entries where entry.state == .gone {
      if entry.kind == Kind.document.rawValue {
        // A window that has it open still has the work, and will save it again with its added files.
        guard let claim = try? claim(id) else { continue }
        claims.append(claim)
      }
      ids += ledger.ids(of: id)
    }
    try remove(ids, &ledger)
  }

  /// For when the key is lost and the person has agreed to go on without the old records.
  func setEverythingAside() throws {
    try withLock {
      for id in try recordIDs() {
        let what = (Header.claimedKind(folder.record(id)) ?? .document).reported
        let aside = AsideName(record: id.uuidString, what: what, why: .anotherKey)
        try Disk.move(folder.record(id), to: "\(folder.aside)/\(aside.text)", replacing: false)
      }
      // The list goes last. As long as it is there, the store still says that the key is lost.
      if Disk.exists(folder.ledger) {
        let aside = AsideName(record: "index", what: .index, why: .anotherKey)
        try Disk.move(folder.ledger, to: "\(folder.aside)/\(aside.text)", replacing: false)
      }
      markAsUsed(false)
      try Disk.syncFolder(folder.aside)
      try Disk.syncFolder(folder.root)
      // Another key is fine for a new store. Something that isn't a key at all never will be.
      do { _ = try keys.load() } catch StoreProblem.keyDoesNotFit { try keys.delete() }
    }
  }

  // MARK: Forgetting everything

  /// - Parameter onceDecided: Called when nothing can stop it any more.
  func forgetEverything(onceDecided: () -> Void) throws {
    try withLock {
      // Without a key there is nothing that a note could be needed for.
      if let key = loaded?.key ?? (try? keys.load()).map(StoreKey.init) {
        let note = header(.forgetting, Self.forgettingID, 1, Ledger(), bodyCount: 0)
        do {
          try replace(folder.forgetting, in: folder.root, note, front: Data(), body: Data(), key, sync: .complete)
        } catch StoreProblem.diskFull {
          // It goes on without the note, because deleting is what makes space.
        }
      }
      onceDecided()
      try finishForgetting()
    }
  }

  /// Whether the person asked for everything to be forgotten and that wasn't finished. Anything else
  /// under that name is set aside: a file with the right name must not be enough to delete it all.
  private func isToForgetEverything(_ key: StoreKey?) throws -> Bool {
    guard Disk.exists(folder.forgetting) else { return false }
    if let key {
      do {
        let note = try RecordFile(folder.forgetting, key: key, format: options.format)
        guard note.header.id == Self.forgettingID, note.header.kind == .forgetting else { throw Unreadable.damaged }
        _ = try note.front()
        return true
      } catch Unreadable.newerVersion {
        throw StoreProblem.madeByNewerVersion
      } catch Unreadable.disk(let code) where code != EACCES {
        throw StoreProblem.diskFailed(code)
      } catch {
        // Not written by the app.
      }
    } else if Header.claimedKind(folder.forgetting) == .forgetting {
      // The key goes first, so this is what a crash just after that looks like. The note can't be checked
      // any more, but what it deletes can't be opened by anyone either.
      return true
    }
    setAside("forgetting", at: folder.forgetting, .request, .unexpected)
    return false
  }

  /// Also runs when the store is opened, if the app was stopped while it was forgetting.
  private func finishForgetting() throws {
    loaded = nil
    // The key goes first. Whatever stops the rest, what is left can't be opened any more.
    var failure: (any Error)?
    do { try keys.delete() } catch { failure = error }
    for folder in [folder.records, folder.aside, folder.incoming, folder.claims] {
      for name in try Disk.names(in: folder) {
        do {
          try Disk.remove("\(folder)/\(name)")
        } catch {
          // What isn't the store's own can stay if it has to. It must not stop the store for good.
          if UUID(uuidString: name) != nil || AsideName(name) != nil { failure = failure ?? error }
        }
      }
    }
    try Disk.remove(folder.ledger)
    if let failure { throw failure }
    markAsUsed(false)
    try Disk.remove(folder.forgetting)
    try Disk.syncFolder(folder.root)
  }

  // MARK: The first look at a folder

  /// Whether anything was ever saved here. It is in the lock, because that file stays when the records
  /// are deleted.
  private var wasUsed: Bool { Disk.size(folder.lock) > 0 }

  private func markAsUsed(_ isUsed: Bool) {
    guard let file = try? Descriptor(folder.lock, O_WRONLY | O_NOFOLLOW | O_NONBLOCK) else { return }
    _ = ftruncate(file.number, isUsed ? 1 : 0)
  }

  private func load() throws -> Ledger {
    epoch += 1
    if Disk.exists(folder.forgetting), try isToForgetEverything(try keys.load().map(StoreKey.init)) {
      try finishForgetting()
    }
    for folder in [folder.incoming, folder.claims] { removeLeftovers(in: folder) }
    let ids = try recordIDs()
    if ids.isEmpty, !Disk.exists(folder.ledger) {
      reportIfEmptied()
      return Ledger()
    }

    guard let found = try keys.load() else { throw StoreProblem.keyMissing }
    let key = StoreKey(found)
    var ledger: Ledger
    do {
      ledger = try readLedger(key)
    } catch Unreadable.disk(let code) {
      throw StoreProblem.diskFailed(code)
    } catch Unreadable.newerVersion {
      throw StoreProblem.madeByNewerVersion
    } catch let error as Unreadable {
      return try makeAgain(ids, key, because: error.reason ?? .damaged)
    }
    loaded = Loaded(key: key, list: ledger)
    let before = ledger
    // Nothing from here on stops the store from opening. In a folder that can't be written to, or on a
    // full disk, the same is found again the next time.
    try? finishRemoving(Set(ledger.entries.filter { $0.value.state == .forgotten }.map(\.key)), &ledger)
    let there = headers(ids.filter { Disk.exists(folder.record($0)) }, key)
    if isOlder(ledger, than: there) { return try makeAgain(Array(there.keys), key, because: .older) }
    tidy(&ledger, there, key)
    if ledger != before { _ = try? save(&ledger) }
    return ledger
  }

  /// Something deleted every record and the list. That isn't the same as a store that was never used.
  private func reportIfEmptied() {
    let isKeyLeft = { [keys] in keys.isOnlyMadeByAStore && (try? keys.load()) != nil }
    guard wasUsed || !wasFolderComplete && isKeyLeft() else { return }
    tell(Report(what: .everything, why: .missing, isSetAside: false), about: "everything")
    markAsUsed(false)
  }

  /// What another process is still using is locked and stays.
  private func removeLeftovers(in folder: String) {
    for name in (try? Disk.names(in: folder)) ?? [] {
      let path = "\(folder)/\(name)"
      if Disk.isFile(path) { (try? FileLock(path))??.removeFile() } else { try? Disk.remove(path) }
    }
  }

  /// The headers of the records, or nil for one that can't be read.
  private func headers(_ ids: [UUID], _ key: StoreKey) -> [UUID: Header?] {
    Dictionary(
      uniqueKeysWithValues: Set(ids).map { id in
        let header = (try? RecordFile(folder.record(id), key: key, format: options.format))?.header
        return (id, header?.id == id ? header : nil)
      })
  }

  /// A crash leaves at most the one version that was being saved ahead of the list, and the list knows
  /// its ticket. Anything else that is ahead means that an older list was put back.
  private func isOlder(_ ledger: Ledger, than headers: [UUID: Header?]) -> Bool {
    headers.contains { id, header in
      guard let header, header.store == ledger.mark else { return false }
      let isExpected = ledger.entries[id]?.fit(header) == .next
      return header.revision > (isExpected ? ledger.counter &+ 1 : ledger.counter)
    }
  }

  /// Makes the list again from the records, which each say what they are. What it can't know is
  /// whether one of them is an older version or had been forgotten, so the loss is always reported.
  private func makeAgain(_ ids: [UUID], _ key: StoreKey, because why: Report.Why) throws -> Ledger {
    epoch += 1
    var entries: [UUID: Ledger.Entry] = [:]
    var failures: [(UUID, Unreadable)] = []
    var newest: Header?
    for id in ids {
      do {
        let record = try RecordFile(folder.record(id), key: key, format: options.format)
        guard record.header.id == id else { throw Unreadable.damaged }
        entries[id] = try newEntry(record)
        if record.header.revision >= newest?.revision ?? 0 { newest = record.header }
      } catch Unreadable.newerVersion {
        throw StoreProblem.madeByNewerVersion
      } catch Unreadable.disk {
        // There may be nothing wrong with it, so it stays and is looked at again the next time.
        entries[id] = Ledger.Entry(kind: Ledger.Entry.unread, next: nil)
        tell(Report(what: .document, why: .unreachable, isSetAside: false), about: id.uuidString)
      } catch {
        failures.append((id, error as? Unreadable ?? .damaged))
      }
    }
    // Nothing fits this key, so the key is what is wrong and not the records.
    let isOtherKey = why == .anotherKey || failures.contains { $0.1 == .anotherKey }
    if newest == nil, isOtherKey { throw StoreProblem.keyDoesNotFit }

    let old = loaded?.list
    var ledger = Ledger(again: old?.mark ?? newest?.store, after: max(old?.counter ?? 0, newest?.revision ?? 0))
    ledger.entries = entries
    for (id, error) in failures {
      let kind = Header.claimedKind(folder.record(id)) ?? .document
      setAside(id.uuidString, at: folder.record(id), kind.reported, error.reason ?? .damaged)
      ledger.entries[id] = Ledger.Entry(kind: kind.rawValue, state: .gone)
    }
    // Files whose document is gone stay listed under it, so they can still be deleted with it.
    for owner in Set(ledger.entries.values.compactMap(\.owner)) where ledger.entries[owner] == nil {
      ledger.entries[owner] = Ledger.Entry(kind: Kind.document.rawValue, state: .gone)
    }
    setAside("index", at: folder.ledger, .index, why)
    loaded = Loaded(key: key, list: ledger, isOnDisk: false)
    // Once there is a list again, losing that one is news.
    if (try? save(&ledger)) != nil { told.remove("index \(why)") }
    return ledger
  }

  /// Finishes what a process that ended half way had started, and compares the list with the folder.
  private func tidy(_ ledger: inout Ledger, _ headers: [UUID: Header?], _ key: StoreKey) {
    for (id, entry) in ledger.entries where entry.state == .present {
      if let header = headers[id] {
        // Otherwise the version before it could be put back unnoticed, until it is saved again.
        if let header, entry.fit(header) == .next,
          let record = try? RecordFile(folder.record(id), key: key, format: options.format)
        {
          try? adopt(record, entry, &ledger)
        }
        continue
      }
      let kind = Kind(rawValue: entry.kind) ?? .document
      if entry.revision > 0 {
        tell(Report(what: kind.reported, why: .missing, isSetAside: false), about: id.uuidString)
        ledger.entries[id]?.state = .gone
      } else if let claim = try? claim(entry.owner ?? id) {
        // It was going to be saved for the first time and never was, so nothing refers to it.
        claim.removeFile()
        try? finishRemoving(Set(kind == .document ? ledger.ids(of: id) : [id]), &ledger)
      }
    }

    for id in headers.keys where ledger.entries[id] == nil || ledger.entries[id]?.state == .gone {
      guard Disk.exists(folder.record(id)) else { continue }
      let kind = Header.claimedKind(folder.record(id)) ?? .document
      setAside(id.uuidString, at: folder.record(id), kind.reported, .unexpected)
    }
  }
}

/// Where everything is. None of these names say anything about a document or a person.
private struct Folder: Sendable {
  let root: String
  let records: String
  let aside: String
  let incoming: String
  let claims: String
  let ledger: String
  let lock: String
  /// There while everything is being forgotten.
  let forgetting: String

  init(_ path: String) {
    root = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    records = "\(root)/records"
    aside = "\(root)/aside"
    incoming = "\(root)/incoming"
    claims = "\(root)/claims"
    ledger = "\(root)/index"
    lock = "\(root)/lock"
    forgetting = "\(root)/forgetting"
  }

  func record(_ id: UUID) -> String { "\(records)/\(id.uuidString)" }

  /// Returns false if any of the folders wasn't there.
  func make() throws(DiskError) -> Bool {
    try Disk.makeParents(of: root)
    var wasComplete = try Disk.makePrivateFolder(root)
    // A store that can't be written to at all is left as it is. If only one of its folders can't, then
    // a save would stop half way, or a second window wouldn't be noticed.
    let canWrite = access(root, W_OK) == 0
    for path in [records, aside, incoming, claims] {
      if try !Disk.makePrivateFolder(path) { wasComplete = false }
      if canWrite, access(path, R_OK | W_OK | X_OK) != 0 { chmod(path, 0o700) }
    }
    return wasComplete
  }
}
