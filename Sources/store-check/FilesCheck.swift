import AppKit
import PrivateStore

/// One step of Scripts/check-files.sh: an app without a window that is handed a file the way Finder does it, and is
/// asked for the same file again after it was quit.
@MainActor
final class FilesCheck: NSObject, NSApplicationDelegate {
  private let action: String
  /// Made up for one run of the script. The Keychain has a script of its own.
  private let keys: KeyInMemory
  private let folder = URL.applicationSupportDirectory.appending(path: "FilesCheck")

  static func run(_ action: String, key: KeyInMemory) {
    let check = FilesCheck(action, key)
    NSApplication.shared.setActivationPolicy(.prohibited)
    NSApplication.shared.delegate = check
    NSApplication.shared.run()
    withExtendedLifetime(check) {}
  }

  private init(_ action: String, _ keys: KeyInMemory) {
    (self.action, self.keys) = (action, keys)
    super.init()
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) { fail("No file was handed over") }
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    guard action == "keep", let url = urls.first else { return }
    answer {
      let file = try OpenedFile(url: url, contents: Data(contentsOf: url))
      // A run that was stopped may have left something.
      try? FileManager.default.removeItem(at: self.folder)
      let store = try await PrivateStore.open(at: self.folder, keys: self.keys)
      let work = try await store.begin(file, as: CheckState.self)
      work.update(CheckState(number: 7))
      try await work.close()
      let lasts = (try? url.bookmarkData(options: .withSecurityScope)) != nil
      return lasts ? "kept, with a bookmark that lasts" : "kept, with an ordinary bookmark"
    }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard action == "find" else { return }
    answer {
      // Without this the rest would prove nothing.
      if let path = CommandLine.arguments.last, (try? Data(contentsOf: URL(filePath: path))) != nil {
        return "it can be read without a bookmark"
      }
      let store = try await PrivateStore.open(at: self.folder, keys: self.keys)
      guard let document = try await store.documents().first else { return "nothing is kept" }
      guard let url = document.locate() else { return "it can’t be located" }
      let isAllowed = url.startAccessingSecurityScopedResource()
      defer { if isAllowed { url.stopAccessingSecurityScopedResource() } }
      guard let contents = try? Data(contentsOf: url) else { return "located, and it can’t be read" }
      let match = try await store.find(OpenedFile(url: url, contents: contents))
      guard case .same(let found) = match, found.id == document.id else { return "read, and not recognised" }
      try FileManager.default.removeItem(at: self.folder)
      return "found and read as \(url.lastPathComponent)"
    }
  }

  private func answer(_ work: @escaping @MainActor () async throws -> String) {
    Task {
      do { say(try await work()) } catch { say("\(error)") }
      exit(0)
    }
  }
}
