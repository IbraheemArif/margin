import Foundation
import MarginCore
import PrivateStore

/// A PDF or photo that was read, with nothing done to it yet.
public struct ReadFile: Sendable {
  public let url: URL
  /// For recognising it later.
  let opened: OpenedFile
  let packet: Packet
  /// What its pages come from: its digest, or for a photo that of the picture made from it.
  let digest: ContentDigest
  /// It needed a password, so nobody should see anything of it without one.
  let isLocked: Bool
  /// Which version of the file was read. Another app may put a new one in its place meanwhile.
  let version: FileVersion?
  /// Everything in it, if it has no file of its own on this Mac: it was dropped without one, and what was read is only a
  /// copy that is deleted when the app quits.
  let contents: (digest: ContentDigest, data: Data)?
  private let file: SourceFile?
  var isPhoto: Bool { file == nil }

  /// Reads every byte, so it belongs on `DiskThreads`.
  ///
  /// Throws `Problem.locked` if it needs a password.
  init(_ url: URL, password: String? = nil) throws {
    self.url = url
    isLocked = password != nil
    SilentDisk.isAsked(url)
    let isOpen = url.startAccessingSecurityScopedResource()
    defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
    // Asked first. If it changes while it is read, it is another one.
    version = FileVersion(url)
    if try url.isPDF {
      let file = try SourceFile(opening: url, password: password)
      try Stopping.check()
      (self.file, digest, packet) = (file, file.digest, Packet(file))
      opened = try OpenedFile(url: url, contents: file.contents)
      contents = Outbox.holds(url) ? (file.digest, file.contents) : nil
      return
    }
    let data = try Data(readingLimited: url)
    let picture = try PagePicture(readingPhoto: data)
    var packet = try Packet([picture])
    packet.protect(Original(url, holding: data, shownAs: picture))
    (file, digest, self.packet) = (nil, picture.digest, packet)
    opened = try OpenedFile(url: url, contents: data)
    contents = Outbox.holds(url) ? (ContentDigest(of: data), data) : nil
  }

  /// Puts work back on its pages, and may ask the disks of `originals` for it. `added` has the files and photos that were
  /// put among them, and `originals` says which files those came from.
  func packet(
    with work: SavedWork, added: [(name: String, contents: Data)], originals: [Original]
  ) throws -> Packet {
    try packets(with: work, beginning: nil, added: added, originals: originals).packet
  }

  /// The same, with what the document was right after it was joined from several files. That one is nil if it can't be
  /// brought back, and the document goes back to its own file then.
  func packets(
    with work: SavedWork, beginning: SavedWork?, added: [(name: String, contents: Data)], originals: [Original]
  ) throws -> (packet: Packet, beginning: Packet?) {
    var files = [file].compactMap { $0 }
    var pictures = Dictionary(
      packet.pictures.map { ($0.digest, $0.data) }, uniquingKeysWith: { first, _ in first })
    for item in added {
      try Stopping.check()
      let digest = ContentDigest(of: item.contents)
      if work.pictures.contains(digest) || beginning?.pictures.contains(digest) == true {
        pictures[digest] = item.contents
      } else {
        // It has no place on disk of its own any more. The name is only for messages.
        let name = URL(filePath: item.name).lastPathComponent
        files.append(
          try SourceFile(contents: item.contents, from: URL(filePath: "/added/\(name)")))
      }
    }
    var packet = try Packet(restoring: work, files: files, pictures: pictures)
    packet.protect(originals + (isPhoto ? self.packet.originals : []))
    return (packet, beginning.flatMap { try? Packet(restoring: $0, files: files, pictures: pictures) })
  }

  /// What each of its pages says, for knowing them again in another version.
  func likenesses() throws -> [PageLikeness?] {
    try packet.pages.map { page in
      try Task.checkCancellation()
      return PageLikeness(page)
    }
  }

  /// Whether any of its pages is one of these. The first one mostly is.
  func hasPage(in known: Set<PageLikeness>) throws -> Bool {
    try packet.pages.contains { page in
      try Task.checkCancellation()
      return PageLikeness(page).map(known.contains) ?? false
    }
  }
}

/// Which file it is, and whether something else was written to it since.
struct FileVersion: Equatable, Sendable {
  private let device: dev_t
  private let number: ino_t
  private let size: off_t
  private let seconds: Int
  private let fraction: Int

  /// Nil if there is none, or if nobody may look at it. It waits for the disk, so it doesn't belong on the main thread.
  init?(_ url: URL) {
    SilentDisk.isAsked(url)
    var facts = stat()
    guard stat(url.resolvingSymlinksInPath().path, &facts) == 0 else { return nil }
    (device, number, size) = (facts.st_dev, facts.st_ino, facts.st_size)
    (seconds, fraction) = (facts.st_mtimespec.tv_sec, facts.st_mtimespec.tv_nsec)
  }

  /// What the disk says now. Nobody else waits for it. One that was opened from the list of recent documents can only be
  /// looked at while there is access to it.
  static func now(of file: URL) async -> FileVersion? {
    let version = try? await DiskThreads.run {
      let isOpen = file.startAccessingSecurityScopedResource()
      defer { if isOpen { file.stopAccessingSecurityScopedResource() } }
      return FileVersion(file)
    }
    return version ?? nil
  }

  /// Whether it is the same file, whatever is in it by now.
  func isSameFile(as other: FileVersion) -> Bool { device == other.device && number == other.number }
}
