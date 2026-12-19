import CryptoKit
import Foundation
import Testing

@testable import PrivateStore

struct SealingTests {
  let folder: TemporaryFolder
  let key = StoreKey(SymmetricKey(size: .bits256))
  let format = Format.released

  init() throws { folder = try TemporaryFolder() }

  @discardableResult
  private func seal(
    _ body: Data, front: Data = Data("front".utf8), id: UUID = UUID(), revision: UInt64 = 1, kind: Kind = .attachment,
    format: UInt16 = 1, key: StoreKey? = nil, as name: String = "record"
  ) throws -> URL {
    let header = Header(
      format: format, kind: kind, id: id, revision: revision, frontCount: front.count, bodyCount: body.count)
    let incoming = try Incoming(in: folder.url.path())
    try incoming.write(header, front: front, body: body, key: key ?? self.key) { _ in }
    let destination = folder.url.appending(path: name)
    try incoming.finish(as: destination.path(), in: folder.url.path(), sync: .ordered) { _ in }
    return destination
  }

  private func open(_ url: URL, key: StoreKey? = nil) throws -> (front: Data, body: Data) {
    let record = try RecordFile(url.path(), key: key ?? self.key, format: format)
    return (try record.front(), try record.body())
  }

  @Test(arguments: [0, 1, 1000, 1 << 20 - 1, 1 << 20, 1 << 20 + 1, 3 << 20 + 17])
  func givesBackWhatWasSealed(_ count: Int) throws {
    var random = SystemRandomNumberGenerator()
    let body = Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &random) })
    let file = try seal(body)
    let (front, opened) = try open(file)
    #expect(front == Data("front".utf8))
    #expect(opened == body)
  }

  /// Every single byte of a record matters, including the ones that aren't encrypted.
  @Test func noticesAChangeToAnyByte() throws {
    let file = try seal(Data("the body of it".utf8))
    let whole = try Data(contentsOf: file)
    for position in whole.indices {
      for flip: UInt8 in [0x01, 0x80] {
        var damaged = whole
        damaged[position] ^= flip
        try damaged.write(to: file)
        #expect(throws: Unreadable.self, "byte \(position)") { try open(file) }
      }
    }
  }

  @Test func noticesEveryLengthItIsCutTo() throws {
    let file = try seal(Data("the body of it".utf8))
    let whole = try Data(contentsOf: file)
    for count in whole.indices {
      try whole.prefix(count).write(to: file)
      #expect(throws: Unreadable.damaged, "\(count) bytes") { try open(file) }
    }
    try (whole + [0]).write(to: file)
    #expect(throws: Unreadable.damaged) { try open(file) }
  }

  /// A large record is sealed in pieces, and each has to stay in its own place.
  @Test func noticesPiecesThatChangedPlaces() throws {
    let piece = 1 << 20
    let file = try seal(Data(repeating: 1, count: piece) + Data(repeating: 1, count: piece))
    try file.change { data in
      let start = Header.byteCount + 5 + Sealed.overhead
      let size = piece + Sealed.overhead
      let first = data[start..<start + size]
      let second = data[start + size..<start + 2 * size]
      data.replaceSubrange(start..<start + 2 * size, with: second + first)
    }
    #expect(throws: Unreadable.damaged) { try open(file) }
  }

  /// The same record with the same number, written twice, as after going back to a backup.
  @Test func noticesPiecesOfAnotherVersion() throws {
    let id = UUID()
    let piece = 1 << 20
    let first = try seal(Data(repeating: 1, count: 2 * piece), id: id, revision: 7, as: "first")
    let second = try seal(Data(repeating: 2, count: 2 * piece), id: id, revision: 7, as: "second")
    let other = try Data(contentsOf: second)
    try first.change { $0.replaceSubrange(($0.count - 1000)..., with: other.suffix(1000)) }
    #expect(throws: Unreadable.damaged) { try open(first) }
    try second.change { data in
      let start = Header.byteCount + 5 + Sealed.overhead
      let size = piece + Sealed.overhead
      if let whole = try? Data(contentsOf: first) {
        data.replaceSubrange(start..<start + size, with: whole[start..<start + size])
      }
    }
    #expect(throws: Unreadable.damaged) { try open(second) }
  }

  @Test func tellsAnotherKeyFromDamage() throws {
    let file = try seal(Data("body".utf8), key: StoreKey(SymmetricKey(size: .bits256)))
    #expect(throws: Unreadable.anotherKey) { try open(file) }
  }

  /// A newer version has to be told apart from damage, and a damaged version number isn't a newer one.
  @Test func tellsANewerVersionFromDamage() throws {
    let file = try seal(Data("body".utf8), format: 2)
    #expect(throws: Unreadable.newerVersion) { try open(file) }
    let current = try seal(Data("body".utf8), as: "current")
    try current.change { $0[8] = 1 }
    #expect(throws: Unreadable.damaged) { try open(current) }
  }

  @Test func neverSealsTheSameWayTwice() throws {
    let id = UUID()
    let first = try Data(contentsOf: seal(Data("body".utf8), id: id, as: "first"))
    let second = try Data(contentsOf: seal(Data("body".utf8), id: id, as: "second"))
    #expect(first.count == second.count)
    #expect(first[48..<64] != second[48..<64])
    #expect(first[Header.byteCount...] != second[Header.byteCount...])
  }

  @Test func opensRubbishWithoutCrashing() throws {
    let file = folder.url.appending(path: "rubbish")
    var random = SystemRandomNumberGenerator()
    let real = try Data(contentsOf: seal(Data("body".utf8), as: "real"))
    for round in 0..<3000 {
      let count = Int.random(in: 0...300, using: &random)
      var rubbish = Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &random) })
      // Half of them get far enough to look like a record.
      if round.isMultiple(of: 2) { rubbish = real.prefix(Int.random(in: 8...96, using: &random)) + rubbish }
      try rubbish.write(to: file)
      #expect(throws: Unreadable.self) { try open(file) }
    }
  }

  @Test func isNotStoppedByWhatIsNotAFile() throws {
    let path = folder.url.appending(path: "odd").path()
    #expect(throws: Unreadable.absent) { try RecordFile(path, key: key, format: format) }
    #expect(mkfifo(path, 0o600) == 0)
    #expect(throws: Unreadable.damaged) { try RecordFile(path, key: key, format: format) }
    unlink(path)
    #expect(mkdir(path, 0o700) == 0)
    #expect(throws: Unreadable.damaged) { try RecordFile(path, key: key, format: format) }
    rmdir(path)
    let real = try seal(Data())
    #expect(symlink(real.path(), path) == 0)
    #expect(throws: Unreadable.damaged) { try RecordFile(path, key: key, format: format) }
  }

  @Test func claimsNothingThatIsTooLarge() throws {
    for (front, body) in [(StoreLimits.frontBytes + 1, 0), (0, Kind.attachment.bodyLimit + 1), (0, Int.max)] {
      let header = Header(format: 1, kind: .attachment, id: UUID(), revision: 1, frontCount: front, bodyCount: body)
      #expect(throws: Unreadable.damaged) { try Header(header.encoded(with: key), key: key, newest: 1) }
    }
  }
}
