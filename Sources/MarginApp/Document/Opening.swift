import Foundation
import MarginCore
import MarginUI

extension OpenedDocument {
  /// Reads a PDF or a photo, and the work that was done on it before. Everything slow happens away
  /// from the main thread.
  ///
  /// Throws `Problem.locked` if it needs a password.
  public static func open(_ url: URL, password: String? = nil, engines: Engines) async throws
    -> OpenedDocument
  {
    let read = try await Task.detached(priority: .userInitiated) { try Read(url, password) }.value
    var document = OpenedDocument(
      name: url.deletingPathExtension().lastPathComponent, url: url, digest: read.digest,
      packet: read.packet)
    do {
      guard let kept = try await engines.work.work(on: read.digest) else { return document }
      let restored = try await Task.detached(priority: .userInitiated) {
        try read.packet(with: kept)
      }.value
      document.packet = restored
      document.blanks = kept.blanks
      document.sentAt = kept.sentAt
    } catch {
      // The document itself is fine, so it opens, and says what happened to the work.
      document.note = MarginMessage(kind: .problem, title: error.localizedDescription)
    }
    return document
  }

  private struct Read: Sendable {
    let digest: ContentDigest
    let packet: Packet
    let file: SourceFile?

    init(_ url: URL, _ password: String?) throws {
      let isOpen = url.startAccessingSecurityScopedResource()
      defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
      if try url.isPDF {
        let file = try SourceFile(opening: url, password: password)
        (self.file, digest, packet) = (file, file.digest, Packet(file))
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
      (file, digest, self.packet) = (nil, ContentDigest(of: data), packet)
    }

    func packet(with kept: KeptWork) throws -> Packet {
      var files = [file].compactMap { $0 }
      var pictures: [ContentDigest: Data] = [:]
      for added in kept.added {
        if kept.work.pictures.contains(added.digest) {
          pictures[added.digest] = added.contents
        } else {
          // It has no place on disk of its own any more. The name is only for messages.
          files.append(
            try SourceFile(
              contents: added.contents, from: URL.temporaryDirectory.appending(path: added.name)))
        }
      }
      var packet = try Packet(restoring: kept.work, files: files, pictures: pictures)
      if file == nil { packet.protect(kept.url) }
      return packet
    }
  }
}
