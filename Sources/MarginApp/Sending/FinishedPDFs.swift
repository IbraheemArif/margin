import Foundation
import MarginUI
import Observation
import PrivateStore

/// Where finished PDFs go: into one folder, or wherever the person says each time. All windows and the settings share it.
@MainActor
@Observable
package final class FinishedPDFs {
  package enum Place: Codable, Equatable, Sendable {
    /// It is asked the next time somebody saves a copy.
    case notAsked
    case eachTime
    case folder(KeptFolder)
    /// It is asked each time, and the folder that was used before is kept for whoever wants it again.
    case eachTimeBeside(KeptFolder)
  }

  /// macOS gives no permission for the folder that lasts.
  struct NoLastingPermission: LocalizedError {
    var errorDescription: String? { Words.current.finished.noPermission }
  }

  /// Tests put a Mac here that gives no permission.
  @ObservationIgnored var keep: (URL) -> KeptFolder? = { KeptFolder($0) }
  private static let key = "FinishedPDFs"
  /// It is read from where it is kept each time, and this only tells those who show it.
  private var changes = 0

  package var place: Place {
    get {
      _ = changes
      let kept = Settled.store.data(forKey: Self.key)
      return kept.flatMap { try? JSONDecoder().decode(Place.self, from: $0) } ?? .notAsked
    }
    set {
      Settled.store.set(newValue == .notAsked ? nil : try? JSONEncoder().encode(newValue), forKey: Self.key)
      changes += 1
    }
  }

  /// The folder that copies go into at once. Nil if the person is asked where each one goes.
  var folder: KeptFolder? { if case .folder(let folder) = place { folder } else { nil } }

  /// The folder that was chosen, also while it isn't used.
  var known: KeptFolder? {
    switch place {
    case .folder(let folder), .eachTimeBeside(let folder): folder
    case .notAsked, .eachTime: nil
    }
  }

  /// Whether the person chose to say where each copy goes.
  var asksEachTime: Bool {
    switch place {
    case .eachTime, .eachTimeBeside: true
    case .notAsked, .folder: false
    }
  }

  /// From now on the person chooses where each copy goes. The folder stays known, and nothing in it changes.
  func chooseEachTime() { place = known.map(Place.eachTimeBeside) ?? .eachTime }

  /// Copies go into the folder that was chosen before. Returns false if there is none.
  @discardableResult
  func useKnown() -> Bool {
    guard let known else { return false }
    place = .folder(known)
    return true
  }

  /// The person's own Documents. What a sandboxed app is told that Documents are lies in its sandbox. Tests put a folder of
  /// theirs in its place.
  package static var documents: URL = {
    let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { String(cString: $0) }
    return URL(filePath: home ?? NSHomeDirectory()).appending(path: "Documents", directoryHint: .isDirectory)
  }()

  /// What the folder is called unless somebody chooses another name.
  static var suggestion: URL {
    documents.appending(path: Words.current.finished.folder, directoryHint: .isDirectory)
  }

  /// Uses a folder from now on that the person has just shown to the Mac, which is what gives the app permission for it.
  /// It is made if it isn't there, and nothing in it is touched.
  ///
  /// - Parameter isUsed: False if the person goes on choosing where each copy goes, and the folder is only kept.
  func use(_ folder: URL, isUsed: Bool = true) throws {
    var isFolder: ObjCBool = false
    let files = FileManager.default
    let isNew = !files.fileExists(atPath: folder.path, isDirectory: &isFolder)
    if isNew {
      try files.createDirectory(at: folder, withIntermediateDirectories: false)
    } else if !isFolder.boolValue {
      throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: folder.path])
    }
    guard let kept = keep(folder) else {
      // It goes only if nothing is in it.
      if isNew { rmdir(folder.path) }
      throw NoLastingPermission()
    }
    place = isUsed ? .folder(kept) : .eachTimeBeside(kept)
  }

  /// Takes over what the folder is called now. Nothing happens if another was chosen meanwhile.
  func wasSeen(_ folder: KeptFolder, as now: KeptFolder) {
    guard folder != now else { return }
    if place == .folder(folder) { place = .folder(now) }
    if place == .eachTimeBeside(folder) { place = .eachTimeBeside(now) }
  }

  /// Looks whether the folder that was chosen is still there, and what it is called now. Returns nil if it is gone, or if
  /// there is none.
  @discardableResult
  func look() async -> URL? {
    guard let folder = known else { return nil }
    let found = await Task.detached(priority: .userInitiated) { try? folder.use { $0 } }.value
    guard let found else { return nil }
    wasSeen(folder, as: found.folder)
    return found.answer
  }
}
