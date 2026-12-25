import Foundation
import MarginCore
import PrivateStore

extension OpenedDocument {
  /// Reads a PDF or a photo, and the work that was done on it before. Everything slow happens away
  /// from the main thread, and nothing else waits for the disk that the file is on.
  ///
  /// Throws `Problem.locked` if it needs a password, and `WorkIsOpen` if another window may have it.
  public static func open(
    _ url: URL, password: String? = nil, engines: Engines
  ) async throws -> OpenedDocument {
    try await open(url, password: password, wanted: nil, engines: engines)
  }

  /// - Parameters:
  ///   - wanted: The work someone chose from the list of recent documents.
  ///   - asks: Whether somebody is asked before work on this very file is shown. What there is stands in `found.offer`
  ///     then, and there is nothing to show yet.
  static func open(
    _ url: URL, password: String? = nil, wanted: WantedWork?, asks: Bool = false, engines: Engines
  ) async throws -> OpenedDocument {
    let file = try await DiskThreads.read { try ReadFile(url, password: password) }
    await engines.keeper.isReady()
    return try await open(file, wanted: wanted, asks: asks, engines: engines)
  }

  /// The same for a file that was read already.
  static func open(
    _ file: ReadFile, wanted: WantedWork?, asks: Bool = false, engines: Engines
  ) async throws -> OpenedDocument {
    do {
      let found = try await engines.keeper.look(for: file, wanted: wanted, asks: asks)
      guard let restored = found.work else { return OpenedDocument(file: file, found: found, asks: asks) }
      return OpenedDocument(
        file: file, found: found, heldNames: await engines.names(in: restored.packet), asks: asks)
    } catch is CancellationError {
      throw CancellationError()
    } catch let open as WorkIsOpen {
      throw open
    } catch {
      // The document itself is fine, so it opens, and says what happened to the work.
      return OpenedDocument(file: file, found: FoundWork(), problem: error, asks: asks)
    }
  }
}

extension Engines {
  /// What the words under all black areas are. A document can have thousands of those, and the
  /// window shouldn't wait for them.
  func names(in packet: Packet) async -> [String: String] {
    let pages = pages
    return await Task.detached(priority: .userInitiated) {
      var names: [String: String] = [:]
      for page in packet.pages {
        for text in page.coveredWords where names[text] == nil {
          names[text] = pages.name(for: text)
        }
      }
      return names
    }.value
  }
}

/// Another window, or another copy of the app, has this work open.
struct WorkIsOpen: Error {
  let document: DocumentID
  let file: ReadFile
}

extension Keeper {
  func look(for file: ReadFile, wanted: WantedWork? = nil, asks: Bool = false) async throws -> FoundWork {
    // A window that was just closed may still be saving it, and what is offered should be all of it.
    if asks { await finished(within: .seconds(2)) { await self.everyWindowHasClosed() } }
    do { return try await work.look(for: file, wanted: wanted, asks: asks) } catch is WorkIsOpen {
      await everyWindowHasClosed()
      return try await work.look(for: file, wanted: wanted, asks: asks)
    } catch StoreProblem.storeReplaced {
      // Said once. From now on it is about the store that is there now.
      return try await work.look(for: file, wanted: wanted, asks: asks)
    }
  }

  /// The document itself, if it was dropped without a file and is kept with its work. It is written where it was
  /// before, in a folder that is emptied when the app quits.
  func file(of document: Document) async -> URL? {
    let work = work
    guard let id = try? await work.glance(at: document.id).file,
      let contents = try? await work.attachment(id, of: document.id)
    else { return nil }
    return try? await aside {
      let file = try DroppedFiles.newFolder().appending(path: document.name)
      guard
        FileManager.default.createFile(
          atPath: file.path, contents: contents, attributes: [.posixPermissions: 0o600])
      else { throw CocoaError(.fileWriteUnknown) }
      return file
    }
  }
}
