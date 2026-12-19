import Foundation
import MarginCore
import PrivateStore

/// What there is for a file that was opened.
enum FoundWork: Sendable {
  case none
  case work(RestoredWork)
  /// Only the person can say what it is.
  case question(WorkQuestion)
}

/// Asked before any earlier work is shown.
public enum WorkQuestion: Equatable, Sendable {
  /// PDFs that hold the same: this one, a copy, or the same blank form for someone else.
  case sameContents([Document])
  /// This very file was worked on more than once.
  case several([Document])
  case changed(Document)
}

/// Work that was kept, back on its pages.
struct RestoredWork: Sendable {
  let work: any OpenWork
  let packet: Packet
  let state: WorkState
  /// How much had no place in a PDF that has changed since.
  var left = 0
}

extension WorkKeeping {
  /// - Parameter wanted: The work the person asked for by name. It isn't asked about again unless
  ///   the PDF has changed.
  func look(for file: ReadFile, wanted: Document? = nil) async throws -> FoundWork {
    let match = try await find(file.opened)
    let alike: [Document] =
      switch match {
      case .same(let document): [document]
      case .several(let documents), .sameContents(let documents): documents
      case .none, .changed: []
      }
    if let wanted {
      if alike.contains(where: { $0.id == wanted.id }) {
        return .work(try await restore(wanted.id, on: file))
      }
      let isThere = try await documents().contains { $0.id == wanted.id }
      if isThere { return .question(.changed(wanted)) }
    }
    switch match {
    case .none: return .none
    case .same(let document): return .work(try await restore(document.id, on: file))
    case .several(let documents): return .question(.several(documents))
    case .sameContents(let documents): return .question(.sameContents(documents))
    case .changed(let document): return .question(.changed(document))
    }
  }

  /// Opens work that was kept, and puts it back or leaves it as it is.
  func restore(_ document: DocumentID, on file: ReadFile) async throws -> RestoredWork {
    let work: any OpenWork
    do { work = try await resume(document, in: file.opened) } catch StoreProblem.openElsewhere {
      throw WorkIsOpen(document: document, file: file)
    }
    do {
      guard var state = work.restored else { throw Problem.savedWorkDamaged }
      if state.document != file.digest, !file.isPhoto {
        // The app was stopped right after the work was copied for a PDF that had changed.
        _ = try state.fit(to: file, continuing: nil)
      }
      return try await Self.restored(state, from: work, on: file)
    } catch {
      // It was only opened. What was kept is as it was.
      try? await work.close()
      throw error
    }
  }

  /// Takes work over to a PDF that has changed since. The earlier work stays as it is.
  func bring(_ document: DocumentID, to file: ReadFile) async throws -> RestoredWork {
    let work = try await begin(file.opened, copying: document)
    do {
      guard var state = work.restored else { throw Problem.savedWorkDamaged }
      let left = try state.fit(to: file, continuing: document)
      var restored = try await Self.restored(state, from: work, on: file)
      restored.left = left
      return restored
    } catch {
      try? await forget(work.document)
      throw error
    }
  }

  private static func restored(
    _ state: WorkState, from work: any OpenWork, on file: ReadFile
  ) async throws -> RestoredWork {
    let needed = state.work.pictures.union(state.work.sources.map(\.digest))
    let added = state.added.filter { needed.contains($0.digest) }
    var files: [(name: String, contents: Data)] = []
    for item in added { files.append((item.name, try await work.attachment(item.id))) }
    let packet = try await aside { [files] in
      try file.packet(with: state.work, added: files, originals: state.originals)
    }
    // Nothing can be undone yet, so nothing can need the others any more.
    try? await work.keepOnly(Set(added.map(\.id)))
    var state = state
    state.added = added
    return RestoredWork(work: work, packet: packet, state: state)
  }
}

extension WorkState {
  /// Makes it the state of another version of the PDF, and returns how much had no place in that.
  fileprivate mutating func fit(to file: ReadFile, continuing older: DocumentID?) throws -> Int {
    let fitted = try work.fitted(to: file.packet, insteadOf: document)
    (document, work) = (file.digest, fitted.work)
    // Nobody has sent this one.
    glance.sentAt = nil
    glance.continues = fitted.left == 0 ? older : nil
    return fitted.left
  }
}

/// Does something slow away from the main thread, and stops when nobody waits for it any more.
func aside<Result: Sendable>(_ work: @escaping @Sendable () throws -> Result) async throws -> Result {
  let task = Task.detached(priority: .userInitiated, operation: work)
  return try await withTaskCancellationHandler {
    try await task.value
  } onCancel: {
    task.cancel()
  }
}
