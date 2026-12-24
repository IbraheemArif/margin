import Foundation
import UniformTypeIdentifiers

/// Files that were dropped on the window.
enum DroppedFiles {
  static let kinds: [UTType] = [.fileURL, .pdf, .image]

  /// Returns false if there is none among them. `use` gets none if they can't be had after all.
  @MainActor
  static func read(_ providers: [NSItemProvider], then use: @escaping @MainActor ([URL]) -> Void)
    -> Bool
  {
    let files = providers.filter { provider in
      kinds.contains { provider.hasItemConformingToTypeIdentifier($0.identifier) }
    }
    guard !files.isEmpty else { return false }
    Task {
      var urls: [URL] = []
      for file in files {
        if let url = await original(file) {
          urls.append(url)
        } else if let url = await copy(file) {
          urls.append(url)
        }
      }
      use(urls)
    }
    return true
  }

  /// The file itself, so that the app knows what it must never write to.
  @MainActor
  private static func original(_ provider: NSItemProvider) async -> URL? {
    guard provider.canLoadObject(ofClass: URL.self) else { return nil }
    return await withCheckedContinuation { done in
      _ = provider.loadObject(ofClass: URL.self) { url, _ in
        done.resume(returning: url?.isFileURL == true ? url : nil)
      }
    }
  }

  /// Some apps hand over only what is in a file, such as a picture from a web page.
  @MainActor
  private static func copy(_ provider: NSItemProvider) async -> URL? {
    guard
      let kind = [UTType.pdf, .image].first(where: {
        provider.hasItemConformingToTypeIdentifier($0.identifier)
      })
    else { return nil }
    return await withCheckedContinuation { done in
      _ = provider.loadFileRepresentation(for: kind) { url, _, _ in
        // It is gone when this returns.
        guard let url, let folder = try? newFolder() else { return done.resume(returning: nil) }
        let copy = folder.appending(path: url.lastPathComponent)
        let isCopied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
        done.resume(returning: isCopied ? copy : nil)
      }
    }
  }
}
