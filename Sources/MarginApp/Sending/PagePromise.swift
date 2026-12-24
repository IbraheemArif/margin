import AppKit
import MarginCore
import UniformTypeIdentifiers

/// A page on its way to Finder or another app: a promise to make a clean PDF of it there.
///
/// The PDF is made the same way as every other copy and passes the same last look. If it doesn't,
/// no file is made.
final class PagePromise: NSObject, NSFilePromiseProviderDelegate {
  private let page: Page
  private let number: Int
  private let name: String
  private let onProblem: @MainActor @Sendable (any Error) -> Void
  private let queue = OperationQueue()

  private init(
    _ page: Page, _ number: Int, _ name: String,
    _ onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) {
    self.page = page
    self.number = number
    self.name = name
    self.onProblem = onProblem
    queue.qualityOfService = .userInitiated
  }

  /// - Parameter number: What is written under the page in the window.
  @MainActor
  static func provider(
    for page: Page, number: Int, named name: String,
    onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) -> NSFilePromiseProvider {
    let promise = PagePromise(page, number, name, onProblem)
    let provider = NSFilePromiseProvider(fileType: UTType.pdf.identifier, delegate: promise)
    // The provider doesn't hold its delegate.
    provider.userInfo = promise
    return provider
  }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String)
    -> String
  { Outbox.fileName(for: name) }

  func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL) async throws {
    try await Self.write(page, number: number, to: url, onProblem)
  }

  static func write(
    _ page: Page, number: Int, to url: URL,
    _ onProblem: @escaping @MainActor @Sendable (any Error) -> Void
  ) async throws {
    do {
      let places = try await PDFKitReader().placesOfHeldWords(on: [page])
      let copy = try await Task.detached(priority: .userInitiated) {
        try CheckedCopy.make(of: [page], numbered: [number], places: places)
      }.value
      // There is nobody to ask whether something that is blacked out may stay where else it is written.
      if let mismatch = copy.report.mismatch { throw mismatch }
      // Not over anything: Finder has already found a name that is free.
      try copy.data.write(to: url, options: .withoutOverwriting)
    } catch {
      let error = (error as? PagesNotChecked)?.counted(as: [number]) ?? error
      await onProblem(error)
      throw error
    }
  }
}
