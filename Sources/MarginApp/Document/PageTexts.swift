import Foundation
import MarginCore

/// The words on the pages, read before they are needed and remembered while a page looks the same.
@MainActor
final class PageTexts {
  private struct Known {
    let look: Page.Look
    let words: [PageWord]
    let text: PrintedText
    /// False if the page couldn't be read. Then it has no words here, and nobody may take that for a page without any.
    let isRead: Bool
    var lastUse: Int
  }

  private let reader: any PageReading
  private var known: [Page.ID: Known] = [:]
  private var reading: [Page.ID: (look: Page.Look, task: Task<PrintedText, Never>)] = [:]
  private var uses = 0
  /// The words of one page take a hundred kilobytes, and a document can have hundreds of pages.
  private static let most = 40
  /// Called when the words of a page are there.
  var onRead: (Page.ID) -> Void = { _ in }

  init(_ reader: any PageReading) { self.reader = reader }

  private func use(_ page: Page) -> Known? {
    guard var found = known[page.id], found.look == page.look else { return nil }
    uses += 1
    found.lastUse = uses
    known[page.id] = found
    return found
  }

  /// Nothing while they are being read.
  func words(on page: Page) -> [PageWord] { use(page)?.words ?? [] }

  /// Nil while it is being read.
  func text(on page: Page) -> PrintedText? { use(page)?.text }

  /// Whether somebody tried to read the page, and couldn't.
  func isRead(_ page: Page) -> Bool { text(on: page) != nil && !couldNotRead(page) }
  func couldNotRead(_ page: Page) -> Bool { known[page.id].map { $0.look == page.look && !$0.isRead } ?? false }

  /// Lets a page that couldn't be read be read once more, for somebody who covers something on it now.
  func forgetFailure(on page: Page) { if couldNotRead(page) { known[page.id] = nil } }

  /// Reads a page, unless that was done or has begun.
  func read(_ page: Page) {
    guard known[page.id]?.look != page.look, reading[page.id]?.look != page.look else { return }
    begin(page)
  }

  /// The words of a page, as soon as they are read.
  func text(of page: Page) async -> PrintedText {
    if let found = text(on: page) { return found }
    if let begun = reading[page.id], begun.look == page.look { return await begun.task.value }
    return await begin(page).value
  }

  /// The document is closed, and nobody waits for its words.
  func stop() {
    for (_, task) in reading.values { task.cancel() }
  }

  @discardableResult
  private func begin(_ page: Page) -> Task<PrintedText, Never> {
    let task = Task { [reader, weak self] in
      let words = try? await reader.words(on: page)
      let text = await Self.text(of: words ?? [], on: page)
      self?.keep(words, text, of: page)
      return text
    }
    reading[page.id] = (page.look, task)
    return task
  }

  nonisolated static func text(of words: [PageWord], on page: Page) async -> PrintedText {
    let words = words.map {
      PrintedText.Word(
        $0.text, in: $0.area, line: $0.line, source: $0.source, font: $0.style?.font, size: $0.style?.size)
    }
    return PrintedText(words, on: page)
  }

  /// - Parameter words: Nil if the page couldn't be read.
  private func keep(_ words: [PageWord]?, _ text: PrintedText, of page: Page) {
    // Someone may have turned it meanwhile, and then it is read once more.
    guard reading[page.id]?.look == page.look else { return }
    reading[page.id] = nil
    uses += 1
    known[page.id] = Known(look: page.look, words: words ?? [], text: text, isRead: words != nil, lastUse: uses)
    if known.count > Self.most, let oldest = known.min(by: { $0.value.lastUse < $1.value.lastUse }) {
      known[oldest.key] = nil
    }
    onRead(page.id)
  }
}
