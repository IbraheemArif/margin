import Foundation

/// A folder that the person chose, found again after the app has quit, also if it was renamed or moved.
///
/// It only says where the folder is, and holds no permission by itself: that is there for as long as `use` runs.
public struct KeptFolder: Codable, Equatable, Sendable {
  /// It was deleted, is in the Trash, or lies on a disk that isn't there.
  public struct Gone: Error {}

  private let place: Place

  /// What it was called when it was last seen.
  public var name: String { place.name }
  /// Where it was then.
  package var lastPlace: URL { URL(filePath: place.path) }
  /// The folder it was in then.
  public var parent: String { URL(filePath: place.path).deletingLastPathComponent().lastPathComponent }

  /// Nil if macOS gives no permission that lasts. Without one the app couldn't write into it any more after it has quit.
  ///
  /// - Parameter needsPermission: Only an app in a sandbox does. Tools and tests have none, and macOS gives them none.
  public init?(_ folder: URL, needsPermission: Bool = Self.isInSandbox) {
    place = Place(folder)
    guard place.isBookmarkScoped || place.bookmark != nil && !needsPermission else { return nil }
  }

  /// macOS sets this for every app that has one.
  public static let isInSandbox = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil

  /// Does something in the folder, wherever it is now. Afterwards the app has no access to it any more.
  ///
  /// It may wait for a disk, so it doesn't belong on the main thread.
  ///
  /// - Returns: With the answer, the folder as it is called now.
  public func use<Answer>(_ work: (URL) throws -> Answer) throws -> (answer: Answer, folder: KeptFolder) {
    guard let folder = place.locate() else { throw Gone() }
    let isOpen = folder.startAccessingSecurityScopedResource()
    defer { if isOpen { folder.stopAccessingSecurityScopedResource() } }
    guard !Place.isInTrash(folder.path(percentEncoded: false)), Self.mayBeThere(folder) else { throw Gone() }
    let answer = try work(folder)
    let now = Place(folder)
    // A bookmark that is out of date still works once, and its successor has to be made while there is access.
    guard now.path != place.path, let new = KeptFolder(folder) else { return (answer, self) }
    return (answer, new)
  }

  /// False only if it is known: where nobody may look, writing into it says why.
  private static func mayBeThere(_ folder: URL) -> Bool {
    var facts = stat()
    guard stat(folder.path(percentEncoded: false), &facts) == 0 else { return errno != ENOENT && errno != ENOTDIR }
    return facts.st_mode & S_IFMT == S_IFDIR
  }
}
