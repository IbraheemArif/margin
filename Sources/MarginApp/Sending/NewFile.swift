import Foundation
import MarginCore

/// A finished file that comes into a folder of the person's, under a name that nothing in there has.
///
/// It is written under a hidden name first and gets its own only once it is whole. Nobody looks beforehand whether a name
/// is free, because another program could take it a moment later: the Mac is asked to give the name only if it is.
enum NewFile {
  /// Gives a file another name if nothing has that yet. Returns what stopped it, or 0.
  typealias Naming = @Sendable (_ from: String, _ to: String) -> Int32

  /// - Parameter name: What the document is called. If that is taken, a number follows it.
  /// - Returns: Where it is now.
  static func write(
    _ data: Data, named name: CopyName, in folder: URL, naming: Naming = { exclusively($0, $1) }
  ) throws -> URL {
    clearLeftovers(in: folder)
    let hidden = folder.appending(path: prefix + UUID().uuidString)
    let wanted = folder.appending(path: Outbox.fileName(for: name.text))
    do {
      try data.write(to: hidden, options: .withoutOverwriting)
      return try give(hidden, name.text, in: folder, naming)
    } catch {
      unlink(hidden.path)
      // It is said with the name that the person knows, and not with ours.
      let code = (error as? CocoaError)?.code ?? code(for: (error as? POSIXError)?.code.rawValue ?? 0)
      throw CocoaError(code, userInfo: [NSFilePathErrorKey: wanted.path, NSUnderlyingErrorKey: error])
    }
  }

  private static func give(_ hidden: URL, _ name: String, in folder: URL, _ naming: Naming) throws -> URL {
    var name = name
    var number = 1
    while number < 10_000 {
      let place = folder.appending(path: Outbox.fileName(for: name, ending: number == 1 ? "" : " \(number)"))
      switch naming(hidden.path, place.path) {
      case 0: return place
      case EEXIST, ENOTEMPTY, EISDIR: number += 1
      // It holds a letter that this disk doesn't know.
      case EILSEQ where name != fallback, EINVAL where name != fallback: (name, number) = (fallback, 1)
      case let problem: throw POSIXError(.init(rawValue: problem) ?? .EIO)
      }
    }
    throw CocoaError(.fileWriteFileExists)
  }

  private static let fallback = "Copy"
  private static let prefix = ".margin-"

  static func exclusively(_ from: String, _ to: String) -> Int32 {
    guard renamex_np(from, to, UInt32(RENAME_EXCL)) != 0 else { return 0 }
    return errno == ENOTSUP ? byClaiming(from, to) : errno
  }

  /// Some disks can't do both in one step. There the name is taken with an empty file, which only works if nothing has it,
  /// and that one of ours is what the finished file then replaces.
  static func byClaiming(_ from: String, _ to: String) -> Int32 {
    let claim = open(to, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard claim >= 0 else { return errno }
    close(claim)
    guard rename(from, to) != 0 else { return 0 }
    let problem = errno
    unlink(to)
    return problem
  }

  private static func code(for problem: Int32) -> CocoaError.Code {
    switch problem {
    case EACCES, EPERM: .fileWriteNoPermission
    case EROFS: .fileWriteVolumeReadOnly
    case ENOSPC, EDQUOT: .fileWriteOutOfSpace
    case ENAMETOOLONG, EILSEQ, EINVAL: .fileWriteInvalidFileName
    default: .fileWriteUnknown
    }
  }

  /// If the app was stopped in the middle, part of a file is left under its hidden name. Another window may be writing one
  /// just now, so only what is old goes, and only what has exactly such a name.
  private static func clearLeftovers(in folder: URL) {
    let files = FileManager.default
    for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
    where name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil {
      let path = folder.appending(path: name).path
      var facts = stat()
      guard lstat(path, &facts) == 0, facts.st_mode & S_IFMT == S_IFREG,
        Date().timeIntervalSince1970 - Double(facts.st_mtimespec.tv_sec) > 3600
      else { continue }
      unlink(path)
    }
  }
}
