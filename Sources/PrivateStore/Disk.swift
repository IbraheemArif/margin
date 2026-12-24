import Darwin
import Foundation

struct DiskError: Error, Equatable {
  let code: Int32
}

extension StoreProblem {
  init(_ error: DiskError) {
    switch error.code {
    case EROFS, EACCES, EPERM: self = .readOnly
    case ENOSPC, EDQUOT: self = .diskFull
    default: self = .diskFailed(error.code)
    }
  }
}

/// The moments during a write at which the tests stop the process.
package enum WriteStep: String, CaseIterable, Sendable {
  case created, halfWritten, written, synced, renamed
}

/// Calls a system function again if a signal interrupted it.
@discardableResult
private func check(_ call: () -> Int32) throws(DiskError) -> Int32 {
  while true {
    let result = call()
    if result >= 0 { return result }
    if errno != EINTR { throw DiskError(code: errno) }
  }
}

/// An open file that closes itself.
final class Descriptor: Sendable {
  let number: Int32

  init(_ path: String, _ flags: Int32) throws(DiskError) {
    number = try check { open(path, flags | O_CLOEXEC, 0o600) }
  }

  deinit { close(number) }

  func facts() throws(DiskError) -> stat {
    var facts = stat()
    try check { fstat(number, &facts) }
    return facts
  }

  /// Nil for a folder, a pipe or anything else that isn't a file.
  func regularFileSize() throws(DiskError) -> Int? {
    let facts = try facts()
    return facts.st_mode & S_IFMT == S_IFREG ? Int(facts.st_size) : nil
  }

  /// Throws if there are fewer bytes than that.
  func read(_ count: Int, at offset: Int) throws -> Data {
    var data = Data(count: count)
    let got = try data.withUnsafeMutableBytes { buffer in
      var done = 0
      while done < count {
        let result = pread(number, buffer.baseAddress?.advanced(by: done), count - done, off_t(offset + done))
        if result < 0 && errno == EINTR { continue }
        if result < 0 { throw DiskError(code: errno) }
        if result == 0 { break }
        done += result
      }
      return done
    }
    guard got == count else { throw Unreadable.damaged }
    return data
  }

  func write(_ data: Data) throws(DiskError) {
    var failure: Int32 = 0
    data.withUnsafeBytes { buffer in
      var done = 0
      while done < buffer.count {
        let result = Darwin.write(number, buffer.baseAddress?.advanced(by: done), buffer.count - done)
        if result < 0 && errno == EINTR { continue }
        if result < 0 {
          failure = errno
          return
        }
        done += result
      }
    }
    if failure != 0 { throw DiskError(code: failure) }
  }

  /// `fsync` alone lets the drive keep data in its own memory and write it in another order.
  func sync(_ how: Sync) throws(DiskError) {
    let request = how == .ordered ? F_BARRIERFSYNC : F_FULLFSYNC
    if fcntl(number, request) == 0 { return }
    // Some file systems, such as network ones, offer nothing stronger.
    try check { fsync(number) }
  }

  enum Sync {
    /// Reaches the disk before anything written later does.
    case ordered
    /// Has reached the disk, with everything written before it.
    case complete
  }
}

/// A lock that macOS lets go of by itself when the process ends, however it ends.
final class FileLock: Sendable {
  private let file: Descriptor
  private let path: String

  /// Returns nil if another process, or another part of this one, has it.
  init?(_ path: String) throws(DiskError) {
    while true {
      let file: Descriptor
      do throws(DiskError) {
        file = try Descriptor(path, O_RDONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK)
      } catch  where error.code == EROFS || error.code == EACCES {
        // In a folder that can't be written to, a lock that is there already still works.
        file = try Descriptor(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
      }
      if flock(file.number, LOCK_EX | LOCK_NB) != 0 {
        if errno == EWOULDBLOCK { return nil }
        if errno == EINTR { continue }
        throw DiskError(code: errno)
      }
      // The file may have been removed between opening and locking it. A lock on a removed file keeps
      // nobody out.
      if try file.facts().st_ino == Disk.inode(path) {
        self.file = file
        self.path = path
        return
      }
    }
  }

  /// Closing the file isn't always enough: a process that is being started at this moment has a copy of
  /// every open file for an instant, and would keep the lock that long.
  deinit { flock(file.number, LOCK_UN) }

  /// False if the file was deleted or replaced by something else. The lock then keeps nobody out.
  var isStillThere: Bool { (try? file.facts().st_ino) == Disk.inode(path) }

  /// Only the holder may remove the file, which is why this is not a separate function.
  func removeFile() { if isStillThere { unlink(path) } }
}

enum Disk {
  static func inode(_ path: String) -> ino_t? {
    var facts = stat()
    return lstat(path, &facts) == 0 ? facts.st_ino : nil
  }

  static func exists(_ path: String) -> Bool { inode(path) != nil }

  /// 0 if there is no such file.
  static func size(_ path: String) -> Int {
    var facts = stat()
    return lstat(path, &facts) == 0 ? Int(facts.st_size) : 0
  }

  static func isFile(_ path: String) -> Bool {
    var facts = stat()
    return lstat(path, &facts) == 0 && facts.st_mode & S_IFMT == S_IFREG
  }

  /// Makes the folder if needed, for this user only, also if it was there with wider permissions.
  /// Returns false if it wasn't there.
  static func makePrivateFolder(_ path: String) throws(DiskError) -> Bool {
    let wasThere = exists(path)
    if !wasThere, mkdir(path, 0o700) != 0, errno != EEXIST { throw DiskError(code: errno) }
    var facts = stat()
    try check { lstat(path, &facts) }
    guard facts.st_mode & S_IFMT == S_IFDIR else { throw DiskError(code: ENOTDIR) }
    // On a disk that can only be read it stays as it is, and what is there can still be read.
    if facts.st_mode & 0o077 != 0, chmod(path, 0o700) != 0, errno != EROFS { throw DiskError(code: errno) }
    return wasThere
  }

  /// Makes what is missing above a folder, and leaves what is there as it is.
  static func makeParents(of path: String) throws(DiskError) {
    let parent = (path as NSString).deletingLastPathComponent
    if parent.isEmpty || parent == path || exists(parent) { return }
    try makeParents(of: parent)
    if mkdir(parent, 0o700) != 0 && errno != EEXIST { throw DiskError(code: errno) }
  }

  static func names(in folder: String, withHidden: Bool = false) throws(DiskError) -> [String] {
    guard let directory = opendir(folder) else { throw DiskError(code: errno) }
    defer { closedir(directory) }
    var names: [String] = []
    while let entry = readdir(directory) {
      let name = withUnsafeBytes(of: &entry.pointee.d_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
      if name.hasPrefix(".") && (!withHidden || name == "." || name == "..") { continue }
      names.append(name)
    }
    return names
  }

  /// Removes whatever is there, also a folder with everything in it. One thing in the wrong place must
  /// not be able to stop someone from forgetting the rest.
  static func remove(_ path: String) throws(DiskError) {
    if unlink(path) == 0 || errno == ENOENT { return }
    let problem = DiskError(code: errno)
    var facts = stat()
    guard lstat(path, &facts) == 0 else { throw problem }
    // "Locked" in the Finder.
    if facts.st_flags & UInt32(UF_IMMUTABLE) != 0 {
      lchflags(path, facts.st_flags & ~UInt32(UF_IMMUTABLE))
      if unlink(path) == 0 { return }
    }
    var around = stat()
    // Another disk can be mounted in a folder, and nothing on that one belongs to the store.
    guard facts.st_mode & S_IFMT == S_IFDIR, lstat((path as NSString).deletingLastPathComponent, &around) == 0,
      facts.st_dev == around.st_dev
    else { throw problem }
    chmod(path, 0o700)
    for name in try names(in: path, withHidden: true) { try remove("\(path)/\(name)") }
    if rmdir(path) != 0 && errno != ENOENT { throw DiskError(code: errno) }
  }

  static func move(_ path: String, to destination: String, replacing: Bool) throws(DiskError) {
    try check { renamex_np(path, destination, replacing ? 0 : UInt32(RENAME_EXCL)) }
  }

  /// Makes a new name in a folder last as long as the file itself.
  static func syncFolder(_ path: String) throws(DiskError) {
    let folder = try Descriptor(path, O_RDONLY)
    try check { fsync(folder.number) }
  }
}

/// A record being written next to the others. It takes the place of the old one only when it is whole.
struct Incoming: Sendable {
  let path: String
  private let file: Descriptor

  init(in folder: String) throws(DiskError) {
    path = "\(folder)/\(UUID().uuidString)"
    // The lock tells other processes that this one is still being written and isn't a leftover.
    file = try Descriptor(path, O_WRONLY | O_CREAT | O_EXCL | O_EXLOCK | O_NOFOLLOW)
  }

  func write(_ header: Header, front: Data, body: Data, key: StoreKey, step: (WriteStep) throws -> Void) throws {
    let headerBytes = header.encoded(with: key)
    try step(.created)
    try file.write(headerBytes)
    try file.write(Sealed.seal(front, number: 0, header: headerBytes, key: key))
    try step(.halfWritten)
    var number: UInt64 = 1
    var rest = body
    while !rest.isEmpty {
      // Everything else is small, and stopping half way would leave a change that nobody asked for.
      if header.kind == .attachment { try Task.checkCancellation() }
      try file.write(Sealed.seal(rest.prefix(Sealed.pieceCount), number: number, header: headerBytes, key: key))
      rest = rest.dropFirst(Sealed.pieceCount)
      number += 1
    }
    try step(.written)
  }

  /// - Parameter isWanted: Throws if nobody wants it any more. It is asked last, right before the record takes its place:
  ///   until then nothing has changed, and after that it is saved.
  func finish(
    as destination: String, in folder: String, sync: Descriptor.Sync, step: (WriteStep) throws -> Void,
    isWanted: () throws -> Void = {}
  ) throws {
    try file.sync(sync)
    try step(.synced)
    try isWanted()
    try Disk.move(path, to: destination, replacing: true)
    try step(.renamed)
    try Disk.syncFolder(folder)
  }

  func discard() { unlink(path) }
}
