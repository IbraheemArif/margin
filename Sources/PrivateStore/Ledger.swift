import Foundation

/// The list of what should be in the store, and at which revision.
///
/// Each record already proves what it is. Only a list kept outside it can show that a real but older
/// one was put in its place, that one is gone, or that one was brought back.
struct Ledger: Codable, Equatable, Sendable {
  struct Entry: Codable, Equatable, Sendable {
    enum State: UInt8, Codable, Sendable {
      case present
      /// Being forgotten. Its files are deleted before this line is.
      case forgotten
      /// It couldn't be read or wasn't there, and that has been reported.
      case gone
    }

    var kind: UInt8
    /// 0 means that it is about to be written for the first time, so it may not be there yet.
    var revision: UInt64 = 0
    var state = State.present
    /// The document an attachment belongs to.
    var owner: UUID?
    var attachment: UUID?
    /// What the record that is there says in its header. Nil until it is there, and in lists from before
    /// there were tickets.
    var ticket: UInt64?
    /// What the next version will say. It is known before that version is written, so that after a crash
    /// a version the list didn't get to hear of can be told from a real one of another time.
    var next: UInt64? = .random(in: .min ... .max)
    /// True if the list had to be made again, and nothing proves that this is the last version. It stays until
    /// somebody changes the record. Nil otherwise, and in lists from before that was noted.
    var mayBeOlder: Bool?

    /// The kind of a record that couldn't be read when the list was made again.
    static let unread: UInt8 = 0
  }

  /// New for every store, so one that was replaced while in use is noticed.
  var store = UUID()
  /// Goes up with every write in the whole store. It orders them without trusting the clock.
  var counter: UInt64 = 0
  var entries: [UUID: Entry] = [:]

  /// The part of the store's number that is in every record.
  var mark: UInt32 {
    let bytes = store.uuid
    return [bytes.0, bytes.1, bytes.2, bytes.3].reduce(0) { $0 << 8 | UInt32($1) }
  }

  init() {}

  /// A list that is made again, for a store that had one.
  ///
  /// - Parameter counter: The highest count anyone has seen. The new one starts far above it, because
  ///   the lost list may have counted further, and it must not look like an older one to a process that
  ///   read it.
  init(again mark: UInt32?, after counter: UInt64) {
    if let mark {
      var bytes = store.uuid
      (bytes.0, bytes.1, bytes.2, bytes.3) = (
        UInt8(truncatingIfNeeded: mark >> 24), UInt8(truncatingIfNeeded: mark >> 16),
        UInt8(truncatingIfNeeded: mark >> 8), UInt8(truncatingIfNeeded: mark)
      )
      store = UUID(uuid: bytes)
    }
    self.counter = (counter >> 32 &+ 1) << 32
  }

  /// What this list says about a record that is there, for when the one after it is lost. It may not be the last list,
  /// but whatever it had counted by then it knows.
  ///
  /// Returns whether it is the very version that this list names. Throws if it was replaced or deleted before this list
  /// was written. A later one may be from another copy of the app, and isn't held against it.
  func knows(_ header: Header) throws(Unreadable) -> Bool {
    guard let entry = entries[header.id], entry.state == .present else {
      if header.revision <= counter { throw .unexpected }
      return false
    }
    guard entry.kind != Entry.unread else { return false }
    switch entry.fit(header) {
    case .current: return true
    // Another copy of the app may have saved more than once since.
    case .next: return false
    case .older: throw .older
    case .stranger:
      if header.revision <= counter { throw .unexpected }
      return false
    }
  }

  /// How often it was made again.
  var timesMade: UInt64 { counter >> 32 }

  func ids(of document: UUID) -> [UUID] {
    entries.filter { $0.key == document || $0.value.owner == document }.map(\.key)
  }

  /// The ones that are completely there.
  func attachments(of document: UUID) -> [(id: UUID, attachment: UUID)] {
    entries.compactMap { id, entry in
      guard entry.owner == document, entry.state == .present, entry.revision > 0, let attachment = entry.attachment
      else { return nil }
      return (id, attachment)
    }
  }
}

extension Ledger.Entry {
  enum Fit {
    case current
    /// Saved, but the process ended before the list was.
    case next
    case older
    /// From another store, or from a time that a backup has undone.
    case stranger
  }

  func fit(_ header: Header) -> Fit {
    guard ticket != nil || next != nil else {
      return header.revision == revision ? .current : header.revision > revision ? .next : .older
    }
    if header.ticket == ticket { return .current }
    if header.ticket == next { return .next }
    return header.revision < revision ? .older : .stranger
  }

  /// The same entry once this version is there.
  func saved(_ header: Header) -> Ledger.Entry {
    var entry = self
    entry.kind = header.kind.rawValue
    entry.revision = header.revision
    entry.ticket = header.ticket
    entry.next = .random(in: .min ... .max)
    return entry
  }
}

/// A file that was set aside. Its name on disk says only what kind of record it was and what was
/// wrong, because the record itself can't be asked.
struct AsideName {
  let record: String
  let what: Report.What
  let why: Report.Why
  let text: String

  init(record: String, what: Report.What, why: Report.Why) {
    self.record = record
    self.what = what
    self.why = why
    // The last part keeps a second one from replacing the first.
    text = [record, what.rawValue, why.rawValue, UUID().uuidString].joined(separator: ".")
  }

  init?(_ text: String) {
    let parts = text.split(separator: ".").map(String.init)
    guard parts.count == 4, let what = Report.What(rawValue: parts[1]), let why = Report.Why(rawValue: parts[2])
    else { return nil }
    self.record = parts[0]
    self.what = what
    self.why = why
    self.text = text
  }

  var report: Report { Report(what: what, why: why, isSetAside: true) }
}
