import CryptoKit
import Foundation

/// What the Keychain key is turned into. The key itself never seals anything, so each job has its own.
struct StoreKey: Sendable {
  static let byteCount = 32

  let sealing: SymmetricKey
  let header: SymmetricKey
  /// Says which key a record belongs to without saying anything about the key.
  let id: Data
  /// Only for putting it back if something deletes it from the Keychain while the app is running.
  let original: SymmetricKey

  init(_ key: SymmetricKey) {
    original = key
    func derive(_ purpose: String, _ count: Int) -> SymmetricKey {
      HKDF<SHA256>.deriveKey(inputKeyMaterial: key, info: Data(purpose.utf8), outputByteCount: count)
    }
    sealing = derive("private store sealing", Self.byteCount)
    header = derive("private store header", Self.byteCount)
    id = derive("private store key id", 16).withUnsafeBytes { Data($0) }
  }
}

package enum Kind: UInt8, Sendable, CaseIterable {
  case ledger = 1
  case details
  case signatures
  case document
  case attachment
  /// The note that everything is to be forgotten. It is sealed like a record, so that only someone with
  /// the key can write one.
  case forgetting

  var bodyLimit: Int {
    switch self {
    case .ledger: StoreLimits.ledgerBytes
    case .details, .signatures: StoreLimits.personBytes
    case .document: StoreLimits.stateBytes
    case .attachment: StoreLimits.attachmentBytes
    case .forgetting: 0
    }
  }

  var reported: Report.What {
    switch self {
    case .ledger: .index
    case .details: .details
    case .signatures: .signatures
    case .document: .document
    case .attachment: .attachment
    case .forgetting: .request
    }
  }
}

/// Why a record couldn't be read.
enum Unreadable: Error, Equatable {
  case absent
  case damaged
  case anotherKey
  case newerVersion
  /// Real and whole, but a version before the one in the list.
  case older
  /// Real and whole, but nothing says it should be there.
  case unexpected
  /// The disk failed, which says nothing about the record.
  case disk(Int32)

  /// Nil where the record itself may be fine, so it must be left where it is.
  var reason: Report.Why? {
    switch self {
    case .absent: .missing
    case .damaged: .damaged
    case .anotherKey: .anotherKey
    case .older: .older
    case .unexpected: .unexpected
    case .newerVersion, .disk: nil
    }
  }
}

/// How payloads are written now, and how older ones are brought up to date when they are read.
package struct Format: Sendable {
  /// Changes a payload from one version to the next.
  package struct Upgrade: Sendable {
    let front: @Sendable (Kind, Data) throws -> Data
    let body: @Sendable (Kind, Data) throws -> Data

    package init(
      front: @escaping @Sendable (Kind, Data) throws -> Data, body: @escaping @Sendable (Kind, Data) throws -> Data
    ) {
      self.front = front
      self.body = body
    }
  }

  let current: UInt16
  let upgrades: [UInt16: Upgrade]

  package init(current: UInt16, upgrades: [UInt16: Upgrade]) {
    self.current = current
    self.upgrades = upgrades
  }

  package static let released = Format(current: 1, upgrades: [:])

  fileprivate func upgrade(
    _ data: Data, from version: UInt16, _ step: (Upgrade) -> (Data) throws -> Data
  ) throws -> Data {
    var data = data
    for version in version..<current {
      guard let upgrade = upgrades[version] else { throw Unreadable.damaged }
      data = try step(upgrade)(data)
    }
    return data
  }
}

/// The first bytes of every record. They are readable without the key, so they hold nothing about a
/// document or a person, and they are authenticated together with every sealed part that follows.
///
/// The layout of these bytes can never change. A version that doesn't know a newer record has to be
/// able to tell that it is newer and not damaged.
struct Header: Equatable, Sendable {
  static let magic = Data("PRIVSTOR".utf8)
  static let tagCount = 16
  static let byteCount = 80 + tagCount

  var format: UInt16
  var kind: Kind
  var id: UUID
  var revision: UInt64
  var frontCount: Int
  var bodyCount: Int
  /// The store it belongs to, because the key can outlive a store and then seals another one.
  var store: UInt32
  /// Drawn when the version before this one was saved, and kept in the list since. A real record from
  /// another time has another one, whatever its revision says.
  var ticket: UInt64
  /// New every time. Without it, parts of two attempts at the same save could be mixed.
  var attempt = UInt32.random(in: .min ... .max)

  func encoded(with key: StoreKey) -> Data {
    var data = Self.magic
    data.append(integer: format)
    data.append(kind.rawValue)
    data.append(0)
    data.append(integer: UInt32(clamping: frontCount))
    data.append(uuid: id)
    data.append(integer: revision)
    data.append(integer: UInt64(clamping: bodyCount))
    data.append(integer: store)
    data.append(integer: ticket)
    data.append(integer: attempt)
    data.append(key.id)
    data.append(contentsOf: HMAC<SHA256>.authenticationCode(for: data, using: key.header).prefix(Self.tagCount))
    return data
  }

  init(
    format: UInt16, kind: Kind, id: UUID, revision: UInt64, frontCount: Int, bodyCount: Int, store: UInt32 = 0,
    ticket: UInt64 = .random(in: .min ... .max)
  ) {
    self.format = format
    self.kind = kind
    self.id = id
    self.revision = revision
    self.frontCount = frontCount
    self.bodyCount = bodyCount
    self.store = store
    self.ticket = ticket
  }

  init(_ data: Data, key: StoreKey, newest: UInt16) throws(Unreadable) {
    guard data.count == Self.byteCount, data.starts(with: Self.magic) else { throw .damaged }
    var reader = ByteReader(data.dropFirst(Self.magic.count))
    let format: UInt16 = reader.integer()
    let kind: UInt8 = reader.integer()
    let zero: UInt8 = reader.integer()
    let frontCount: UInt32 = reader.integer()
    let id = reader.uuid()
    let revision: UInt64 = reader.integer()
    let bodyCount: UInt64 = reader.integer()
    let store: UInt32 = reader.integer()
    let ticket: UInt64 = reader.integer()
    let attempt: UInt32 = reader.integer()
    guard Data(reader.bytes(key.id.count)) == key.id else { throw .anotherKey }

    let code = HMAC<SHA256>.authenticationCode(for: data.dropLast(Self.tagCount), using: key.header)
    // Not a secret comparison: whoever could time it already has the file and can't ask twice.
    guard data.suffix(Self.tagCount) == Data(code.prefix(Self.tagCount)) else { throw .damaged }
    guard format <= newest else { throw .newerVersion }
    guard let kind = Kind(rawValue: kind), zero == 0, format > 0, frontCount <= StoreLimits.frontBytes,
      bodyCount <= UInt64(kind.bodyLimit)
    else { throw .damaged }

    self.init(
      format: format, kind: kind, id: id, revision: revision, frontCount: Int(frontCount), bodyCount: Int(bodyCount),
      store: store, ticket: ticket)
    self.attempt = attempt
  }
}

extension Header {
  /// What a record that can't be opened says it is. Good enough for a message and for nothing else.
  static func claimedKind(_ path: String) -> Kind? {
    guard let file = try? Descriptor(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK), (try? file.regularFileSize()) != nil,
      let start = try? file.read(magic.count + 3, at: 0), start.starts(with: magic)
    else { return nil }
    return start.last.flatMap(Kind.init)
  }

  /// The number of the key that a record says it was sealed with. Nothing proves it without that key.
  static func claimedKey(_ path: String) -> Data? {
    guard claimedKind(path) != nil, let file = try? Descriptor(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK),
      let bytes = try? file.read(byteCount, at: 0)
    else { return nil }
    return bytes.dropLast(tagCount).suffix(16)
  }

  /// The same for a note that everything is to be forgotten, if the file is at least as long as one.
  static func claimedKey(ofNote path: String) -> Data? {
    guard claimedKind(path) == .forgetting, Disk.size(path) == byteCount + Sealed.overhead else { return nil }
    return claimedKey(path)
  }
}

/// A record is its header, then a small sealed part (the front) that can be read alone, then the body
/// in sealed pieces, so that a large file never has to be in memory twice and can be given up half way.
enum Sealed {
  static let pieceCount = 1 << 20
  /// A 12-byte nonce before and a 16-byte tag after each part.
  static let overhead = 28

  static func fileSize(_ header: Header) -> Int {
    let pieces = (header.bodyCount + pieceCount - 1) / pieceCount
    return Header.byteCount + header.frontCount + overhead + header.bodyCount + pieces * overhead
  }

  static func seal(_ part: Data, number: UInt64, header: Data, key: StoreKey) throws -> Data {
    let box = try AES.GCM.seal(part, using: key.sealing, authenticating: context(header, number))
    guard let combined = box.combined else { throw StoreProblem.cannotBeEncoded }
    return combined
  }

  static func open(_ part: Data, number: UInt64, header: Data, key: StoreKey) throws(Unreadable) -> Data {
    do {
      return try AES.GCM.open(
        AES.GCM.SealedBox(combined: part), using: key.sealing, authenticating: context(header, number))
    } catch {
      throw .damaged
    }
  }

  /// Ties each part to its record, its version and its place, so none can be moved or left out.
  private static func context(_ header: Data, _ number: UInt64) -> Data {
    var context = header
    context.append(integer: number)
    return context
  }
}

/// A record on disk, opened for reading. It keeps showing what was there when it was opened, also if
/// it is replaced meanwhile.
struct RecordFile: Sendable {
  let header: Header
  private let headerBytes: Data
  private let file: Descriptor
  private let key: StoreKey
  private let format: Format

  init(_ path: String, key: StoreKey, format: Format) throws(Unreadable) {
    do {
      // Without O_NONBLOCK, a named pipe put here would stop the app for good.
      file = try Descriptor(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
      guard let size = try file.regularFileSize(), size >= Header.byteCount else { throw Unreadable.damaged }
      headerBytes = try file.read(Header.byteCount, at: 0)
      header = try Header(headerBytes, key: key, newest: format.current)
      guard size == Sealed.fileSize(header) else { throw Unreadable.damaged }
    } catch let error as DiskError {
      throw error.code == ENOENT ? .absent : error.code == ELOOP ? .damaged : .disk(error.code)
    } catch let error as Unreadable {
      throw error
    } catch {
      throw .damaged
    }
    self.key = key
    self.format = format
  }

  func front() throws -> Data {
    let data = try part(number: 0, at: Header.byteCount, count: header.frontCount)
    return try format.upgrade(data, from: header.format) { upgrade in { try upgrade.front(header.kind, $0) } }
  }

  func body() throws -> Data {
    var body = Data(capacity: header.bodyCount)
    var offset = Header.byteCount + header.frontCount + Sealed.overhead
    var number: UInt64 = 1
    while body.count < header.bodyCount {
      if header.kind == .attachment { try Task.checkCancellation() }
      let count = min(Sealed.pieceCount, header.bodyCount - body.count)
      body.append(try part(number: number, at: offset, count: count))
      offset += count + Sealed.overhead
      number += 1
    }
    return try format.upgrade(body, from: header.format) { upgrade in { try upgrade.body(header.kind, $0) } }
  }

  private func part(number: UInt64, at offset: Int, count: Int) throws -> Data {
    let sealed: Data
    do {
      sealed = try file.read(count + Sealed.overhead, at: offset)
    } catch let error as DiskError {
      throw Unreadable.disk(error.code)
    }
    return try Sealed.open(sealed, number: number, header: headerBytes, key: key)
  }
}

// MARK: Bytes

extension Data {
  fileprivate mutating func append(integer: some FixedWidthInteger) {
    Swift.withUnsafeBytes(of: integer.bigEndian) { append(contentsOf: $0) }
  }

  fileprivate mutating func append(uuid: UUID) {
    Swift.withUnsafeBytes(of: uuid.uuid) { append(contentsOf: $0) }
  }
}

/// Reads past the end as zeros, so it can't crash. The header checks its length first.
private struct ByteReader {
  private var rest: ArraySlice<UInt8>

  init(_ data: Data) { rest = ArraySlice(data) }

  mutating func bytes(_ count: Int) -> ArraySlice<UInt8> {
    defer { rest = rest.dropFirst(count) }
    return rest.prefix(count)
  }

  mutating func integer<Number: FixedWidthInteger>() -> Number {
    bytes(Number.bitWidth / 8).reduce(0) { $0 << 8 | Number($1) }
  }

  mutating func uuid() -> UUID {
    var value = UUID_NULL
    withUnsafeMutableBytes(of: &value) { $0.copyBytes(from: bytes(16)) }
    return UUID(uuid: value)
  }
}
