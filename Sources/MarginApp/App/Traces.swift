import AppKit

/// What macOS keeps about the app outside of the store: where the last file was chosen, what its
/// windows were like, and files that were handed to other apps.
@MainActor
enum Traces {
  /// Deletes all of it. Anything the app needs of it is made again.
  static func remove() {
    // Tests and tools have none of their own, and what they would find belongs to others.
    guard let app = Bundle.main.bundleIdentifier, Bundle.main.bundleURL.pathExtension == "app" else {
      return
    }
    Outbox.clear()
    NSDocumentController.shared.clearRecentDocuments(nil)
    UserDefaults.standard.removePersistentDomain(forName: app)
    try? FileManager.default.removeItem(
      at: .libraryDirectory.appending(path: "Saved Application State/\(app).savedState"))
  }
}
