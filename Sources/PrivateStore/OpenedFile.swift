import CryptoKit
import Foundation

/// A PDF the person has opened, described well enough to recognise it later. It only reads the file.
///
/// Making one reads every byte, so do it away from the main thread. A cancelled task stops it.
public struct OpenedFile: Sendable {
  public let byteCount: Int
  let contents: Data
  var place: Place

  /// - Parameter contents: What was read from the file when it was opened, so that work can never be
  ///   tied to contents the person didn't see.
  public init(url: URL, contents: Data) throws {
    var hasher = SHA256()
    var rest = contents
    while !rest.isEmpty {
      try Task.checkCancellation()
      hasher.update(data: rest.prefix(Self.pieceCount))
      rest = rest.dropFirst(Self.pieceCount)
    }
    self.contents = Data(hasher.finalize())
    byteCount = contents.count
    place = Place(url)
  }

  private static let pieceCount = 8 << 20
}

/// Where a file is, and which file it is there.
struct Place: Codable, Equatable, Sendable {
  var name: String
  var path: String
  var volume: String?
  /// The number the file system gave the file. It stays the same when the file is renamed or moved on
  /// that volume, and a copy gets another one. Nil where a volume reuses them, as FAT and exFAT do.
  var file: UInt64?
  var bookmark: Data?
  var isBookmarkScoped = false

  func isSameFile(as other: Place) -> Bool {
    guard let file, let volume else { return false }
    return file == other.file && volume == other.volume
  }

  /// Good enough to ask about, and not to show anyone's work without asking: another file can have been
  /// put in the same place.
  func isSamePath(as other: Place) -> Bool {
    // Two disks can have the same name, one after the other.
    if let volume, let theirs = other.volume, volume != theirs { return false }
    return path == other.path
  }

  /// Whether the file is there, but somewhere else. What is in the Trash counts as gone.
  var wasLeft: Bool {
    // What `locate` finds is whatever has the old name by now, if there is anything.
    guard let now = pathNow ?? locate()?.standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
    else { return false }
    return now != path && !Self.isInTrash(now)
  }

  static func isInTrash(_ path: String) -> Bool {
    path.split(separator: "/").contains { $0 == ".Trash" || $0 == ".Trashes" }
  }

  /// Where the file with this number is, whatever has its name by now. Nil if that can't be told, or if it is gone.
  /// It finds out only where the file is, and opens nothing.
  private var pathNow: String? {
    let folder = URL(filePath: path).deletingLastPathComponent()
    var disk = statfs()
    guard let file, let volume,
      volume == (try? folder.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString),
      statfs(folder.path(percentEncoded: false), &disk) == 0
    else { return nil }
    var found = [CChar](repeating: 0, count: Int(MAXPATHLEN) + 1)
    let length = fsgetpath(&found, Int(MAXPATHLEN), &disk.f_fsid, file)
    guard length > 0 else { return nil }
    let there = String(decoding: found.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    return URL(filePath: there).standardizedFileURL.resolvingSymlinksInPath().path(percentEncoded: false)
  }

  /// Finds the file now, also if it was moved. Never asks the person or connects to a server for it.
  func locate() -> URL? {
    guard let bookmark else { return nil }
    var options: URL.BookmarkResolutionOptions = [.withoutUI, .withoutMounting, .withoutImplicitStartAccessing]
    if isBookmarkScoped { options.insert(.withSecurityScope) }
    var isStale = false
    return try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &isStale)
  }
}

extension Place {
  init(_ url: URL) {
    let url = url.standardizedFileURL.resolvingSymlinksInPath()
    name = url.lastPathComponent
    path = url.path(percentEncoded: false)

    let facts = try? url.resourceValues(forKeys: [
      .volumeUUIDStringKey, .volumeSupportsPersistentIDsKey, .fileIdentifierKey,
    ])
    volume = facts?.volumeUUIDString
    if facts?.volumeSupportsPersistentIDs == true { file = facts?.fileIdentifier }
    // Only the first kind lets a sandboxed app open the file again after it has quit.
    if let scoped = try? url.bookmarkData(options: [.withSecurityScope]) {
      bookmark = scoped
      isBookmarkScoped = true
    } else {
      bookmark = try? url.bookmarkData()
    }
  }
}

extension OpenedFile: CustomStringConvertible, CustomReflectable {
  public var description: String { "OpenedFile" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}
