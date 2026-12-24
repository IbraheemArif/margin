import AppKit
import MarginCore
import MarginUI
import UniformTypeIdentifiers

/// A page on its way to Finder or another app: a promise to make a clean PDF of it there.
///
/// The PDF is made the same way as every other copy and passes the same last look. Nobody can be asked in the middle of a
/// drag. So if the page says something that is blacked out anywhere in the document, no file is made, and whoever dragged
/// it hears that and can look.
final class PagePromise: NSObject, NSFilePromiseProviderDelegate {
  /// What became of it.
  enum Outcome {
    case written
    /// The file is there. Something is blacked out, and nobody could look on these pages whether it stands there.
    case unread([Page.ID])
    /// It still says something that is blacked out in the document.
    case stillSays
    case failed(any Error)
  }

  /// All that has to be known to make it.
  struct Order: Sendable {
    let page: Page
    /// What is written under the page in the window.
    let number: Int
    /// The document that it is a page of, as it was when it was taken.
    let packet: Packet
    /// Places that somebody was told about before.
    let told: [MarginCore.LastLook.Place]
    let name: CopyName
    let reader: any PageReading
  }

  struct StillSays: Error {}

  private let order: Order
  private let onOutcome: @MainActor @Sendable (Outcome) -> Void
  private let queue = OperationQueue()

  private init(_ order: Order, _ onOutcome: @escaping @MainActor @Sendable (Outcome) -> Void) {
    self.order = order
    self.onOutcome = onOutcome
    queue.qualityOfService = .userInitiated
  }

  @MainActor
  static func provider(
    for order: Order, onOutcome: @escaping @MainActor @Sendable (Outcome) -> Void
  ) -> NSFilePromiseProvider {
    let promise = PagePromise(order, onOutcome)
    let provider = NSFilePromiseProvider(fileType: UTType.pdf.identifier, delegate: promise)
    // The provider doesn't hold its delegate.
    provider.userInfo = promise
    return provider
  }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String)
    -> String
  { Outbox.fileName(for: order.name.text) }

  func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { queue }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL) async throws {
    let outcome = await Self.write(order, to: url)
    await onOutcome(outcome)
    // The Mac takes the file for missing then, and says nothing more.
    switch outcome {
    case .written, .unread: break
    case .stillSays: throw StillSays()
    case .failed(let error): throw error
    }
  }

  static func write(_ order: Order, to url: URL) async -> Outcome {
    do {
      let hidden = try await order.reader.hidden(in: order.packet, leaving: [order.page], told: order.told)
      let copy = try await Task.detached(priority: .userInitiated) {
        try CheckedCopy.make(of: [order.page], numbered: [order.number], hidden: hidden)
      }.value
      guard copy.stillSays.isEmpty else { return .stillSays }
      // Not over anything: Finder has already found a name that is free.
      try copy.data.write(to: url, options: .withoutOverwriting)
      let unread = hidden.unread(in: [order.page])
      return unread.isEmpty ? .written : .unread(unread)
    } catch { return .failed(error) }
  }
}

extension DocumentModel {
  /// One of the pages, for dragging it out of the window.
  func order(for page: Page) -> PagePromise.Order {
    let number = (packet.index(of: page.id) ?? 0) + 1
    return PagePromise.Order(
      page: page, number: number, packet: packetAsAdded, told: toldPlaces(on: [page]),
      name: cleaned(Words.current.look.part(name, [number])), reader: engines.pages)
  }

  /// A page that was dragged out has no last look to say it on.
  func say(_ outcome: PagePromise.Outcome, of page: Page.ID) {
    let words = Words.current.look
    switch outcome {
    case .written: break
    case .unread(let pages):
      // The page has gone, and it is only said that nobody could look.
      say(notRead(pages), id: Self.noCopy)
    case .stillSays:
      // Several may have been dragged at once, and one message speaks for all of them.
      let before = isSaid(Self.noCopy) ? staying : []
      staying = before + (before.contains(page) ? [] : [page])
      let pages = staying
      say(
        words.staysHere(numbered(pages)), kind: .problem, id: Self.noCopy, button: words.lookAtIt, isDanger: true
      ) { [weak self] in self?.send(aim: .save, only: pages) }
    case .failed(let error):
      guard !(error is CancellationError) else { return }
      say(words.failedTitle, error.localizedDescription, kind: .problem, id: Self.noCopy, isDanger: true)
    }
  }
}
