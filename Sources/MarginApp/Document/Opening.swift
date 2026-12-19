import Foundation
import MarginCore
import PrivateStore

extension OpenedDocument {
  /// Reads a PDF or a photo, and the work that was done on it before. Everything slow happens away
  /// from the main thread.
  ///
  /// Throws `Problem.locked` if it needs a password, and `WorkIsOpen` if another window may have it.
  /// - Parameter wanted: The work someone chose from the list of recent documents.
  public static func open(
    _ url: URL, password: String? = nil, wanted: Document? = nil, engines: Engines
  ) async throws -> OpenedDocument {
    let file = try await aside { try ReadFile(url, password: password) }
    await engines.keeper.isReady()
    do {
      let found = try await engines.keeper.look(for: file, wanted: wanted)
      guard case .work(let restored) = found else { return OpenedDocument(file: file, found: found) }
      return OpenedDocument(
        file: file, found: found, heldNames: await engines.names(in: restored.packet))
    } catch is CancellationError {
      throw CancellationError()
    } catch let open as WorkIsOpen {
      throw open
    } catch {
      // The document itself is fine, so it opens, and says what happened to the work.
      return OpenedDocument(file: file, found: .none, problem: error)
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
        for text in page.marks.compactMap({ $0.blackout?.text }) where names[text] == nil {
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
  func look(for file: ReadFile, wanted: Document? = nil) async throws -> FoundWork {
    do { return try await work.look(for: file, wanted: wanted) } catch is WorkIsOpen {
      // A window that was just closed may still be saving it.
      await everyWindowHasClosed()
      return try await work.look(for: file, wanted: wanted)
    } catch StoreProblem.storeReplaced {
      // Said once. From now on it is about the store that is there now.
      return try await work.look(for: file, wanted: wanted)
    }
  }
}
