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
  private let file: SourceFile?
  var isPhoto: Bool { file == nil }

  /// Reads every byte, so it doesn't belong on the main thread.
  ///
  /// Throws `Problem.locked` if it needs a password.
  init(_ url: URL, password: String? = nil) throws {
    self.url = url
    isLocked = password != nil
    let isOpen = url.startAccessingSecurityScopedResource()
    defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
    if try url.isPDF {
      let file = try SourceFile(opening: url, password: password)
      (self.file, digest, packet) = (file, file.digest, Packet(file))
      opened = try OpenedFile(url: url, contents: file.contents)
      return
    }
    let data = try Data(readingLimited: url)
    let picture: PagePicture
    // Whatever can't be read at all was most likely meant to be a PDF.
    do { picture = try PagePicture(reading: data) } catch Problem.unreadablePicture {
      throw Problem.unreadable
    }
    var packet = try Packet([picture])
    packet.protect(url)
    (file, digest, self.packet) = (nil, picture.digest, packet)
    opened = try OpenedFile(url: url, contents: data)
  }

  /// Puts work back on its pages. `added` has the files and photos that were put among them.
  func packet(with work: SavedWork, added: [(name: String, contents: Data)]) throws -> Packet {
    var files = [file].compactMap { $0 }
    var pictures = Dictionary(
      packet.pictures.map { ($0.digest, $0.data) }, uniquingKeysWith: { first, _ in first })
    for item in added {
      try Task.checkCancellation()
      let digest = ContentDigest(of: item.contents)
      if work.pictures.contains(digest) {
        pictures[digest] = item.contents
      } else {
        // It has no place on disk of its own any more. The name is only for messages.
        let name = URL(filePath: item.name).lastPathComponent
        files.append(
          try SourceFile(contents: item.contents, from: URL(filePath: "/added/\(name)")))
      }
    }
    var packet = try Packet(restoring: work, files: files, pictures: pictures)
    if file == nil { packet.protect(url) }
    return packet
  }
}
