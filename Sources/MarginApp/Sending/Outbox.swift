import Foundation
import MarginCore

/// The files that are handed to Mail, Messages or AirDrop.
///
/// Other apps can only take a file, so for a moment the copy has to be one. It lies in the sandbox,
/// in a folder nobody else on this Mac can open, and is deleted when it isn't needed any more.
@MainActor
public final class Outbox {
  private let root: URL
  /// Those that nobody has taken.
  private var folders: [URL] = []
  /// Those that somebody has, and may still be reading.
  private var taken: [URL] = []

  /// Every window has its own.
  public init(in root: URL = Outbox.root) { self.root = root }

  public nonisolated static var root: URL {
    URL.temporaryDirectory.appending(path: "Copies", directoryHint: .isDirectory)
  }

  /// Whether a file is a copy of ours, which is gone when the app quits. Nobody else has files there.
  nonisolated static func holds(_ file: URL) -> Bool {
    let (root, place) = (root.resolvingSymlinksInPath().path, file.resolvingSymlinksInPath().path)
    return place.hasPrefix(root + "/")
  }

  /// Writes a copy under a name that whoever receives it can make sense of.
  public func file(for copy: CheckedCopy, named name: CopyName) throws -> URL {
    try Self.write(copy, named: name, in: newFolder())
  }

  private func newFolder() throws -> URL {
    let folder = try Self.newFolder(in: root)
    folders.append(folder)
    return folder
  }

  /// One that nobody else can look into. What is left in it is deleted the next time the app starts.
  nonisolated static func newFolder(in root: URL = Outbox.root) throws -> URL {
    let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return folder
  }

  nonisolated static func write(_ copy: CheckedCopy, named name: CopyName, in folder: URL) throws
    -> URL
  {
    let file = folder.appending(path: fileName(for: name.text))
    try write(copy, to: file)
    return file
  }

  nonisolated static func write(_ copy: CheckedCopy, to file: URL) throws {
    // Made closed from the start. Setting the rights afterwards would leave a moment in between.
    guard
      FileManager.default.createFile(
        atPath: file.path, contents: copy.data, attributes: [.posixPermissions: 0o600])
    else { throw CocoaError(.fileWriteUnknown) }
  }

  /// A name as a file can have it, and not one that hides it or leads elsewhere.
  ///
  /// - Parameter ending: What tells it from others, such as a number. However long the name is, this is never cut off.
  public nonisolated static func fileName(for name: String, ending: String = "") -> String {
    let allowed = name.map { "/:\\\0".contains($0) || $0.isNewline ? " " : $0 }
    let plain = String(allowed).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".")))
    var name = String(plain.prefix(max(120 - ending.count, 0)))
    // The Mac counts no letters but their parts, and an emoji can have a dozen of them.
    while name.utf16.count + ending.utf16.count > 240 { name.removeLast() }
    name = name.trimmingCharacters(in: .whitespaces)
    return (name.isEmpty ? "Copy" : name) + ending + ".pdf"
  }

  /// Whether anything is there that is going to be deleted.
  public var hasFiles: Bool { !folders.isEmpty || !taken.isEmpty }

  /// How long whoever takes a file has for reading it.
  static let patience = Duration.seconds(120)

  /// Deletes what nobody has taken yet. With a delay it counts as taken, and whoever took it has that long to read it.
  public func empty(after delay: Duration = .zero) { delete(folders, after: delay) }

  /// The same for one file. Others may still be on their way.
  func delete(_ file: URL, after delay: Duration) {
    let folder = file.deletingLastPathComponent().standardizedFileURL
    delete(folders.filter { $0.standardizedFileURL == folder }, after: delay)
  }

  /// Deletes everything at once, also what somebody is still reading. Only for when the document is forgotten.
  func deleteAll() {
    Self.delete(folders + taken)
    (folders, taken) = ([], [])
  }

  private func delete(_ gone: [URL], after delay: Duration) {
    folders.removeAll(where: gone.contains)
    guard delay > .zero else { return Self.delete(gone) }
    taken += gone
    Task {
      try? await Task.sleep(for: delay)
      Self.delete(gone)
      taken.removeAll(where: gone.contains)
    }
  }

  private nonisolated static func delete(_ folders: [URL]) {
    for folder in folders { try? FileManager.default.removeItem(at: folder) }
  }

  /// Deletes what an earlier run of the app left behind, if it was stopped in the middle.
  public nonisolated static func clear(_ root: URL = Outbox.root) {
    try? FileManager.default.removeItem(at: root)
  }
}
