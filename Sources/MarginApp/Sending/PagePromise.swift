import AppKit
import MarginCore
import UniformTypeIdentifiers

/// A page on its way to Finder or another app: a promise to make a clean PDF of it there.
///
/// The PDF is made the same way as every other copy and passes the same last look. If it doesn't,
/// no file is made.
final class PagePromise: NSObject, NSFilePromiseProviderDelegate {
  private let page: Page
  private let name: String
  private let onProblem: @MainActor @Sendable (any Error) -> Void
  private let queue = OperationQueue()

  private init(
    _ page: Page, _ name: String, _ onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) {
    self.page = page
    self.name = name
    self.onProblem = onProblem
    queue.qualityOfService = .userInitiated
  }

  @MainActor
  static func provider(
    for page: Page, named name: String,
    onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) -> NSFilePromiseProvider {
    let promise = PagePromise(page, name, onProblem)
    let provider = NSFilePromiseProvider(fileType: UTType.pdf.identifier, delegate: promise)
    // The provider doesn't hold its delegate.
    provider.userInfo = promise
    return provider
  }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String)
    -> String
  { Outbox.fileName(for: name) }

  func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL) async throws
  {
    try await Self.write(page, to: url, onProblem)
  }

  static func write(
    _ page: Page, to url: URL, _ onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) async throws {
    do {
      let copy = try await Task.detached(priority: .userInitiated) {
        try CheckedCopy.make(of: [page])
      }.value
      // Not over anything: Finder has already found a name that is free.
      try copy.data.write(to: url, options: .withoutOverwriting)
    } catch {
      await onProblem(error)
      throw error
    }
  }
}
