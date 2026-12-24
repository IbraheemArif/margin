import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// The one value that every way out needs: what is hidden in the whole document, where else it is written, and where nobody
// could look. See `MarginCore.Hidden`.

extension PageReading {
  /// Works out what is hidden in a document, and looks for it on the pages that are about to leave.
  ///
  /// It reads the pages that leave, and besides them only those with black on them that nobody has read yet. So it costs
  /// nothing where nothing is blacked out, and in a long document as much as the pages of the copy.
  ///
  /// - Parameters:
  ///   - pages: Those of the copy. None if only the words are of interest, such as for a name.
  ///   - marks: Only what lies under these, for the offer to cover the same elsewhere. A copy needs all of it.
  ///   - progress: Called after each page that leaves, with the part of them that was looked through.
  @MainActor
  func hidden(
    in packet: Packet, leaving pages: [Page], under marks: Set<Mark.ID>? = nil,
    progress: @Sendable (Double) -> Void = { _ in }
  ) async throws -> Hidden {
    // The dictionary belongs to the main thread, which is busy in a long document as soon as the last look opens. So
    // what is known by now is sorted before that, unless it is a lot.
    let texts = Hidden.texts(in: packet, under: marks)
    let sorted = texts.count > 300 ? [:] : Telling.wordsNow(in: texts)
    return try await hidden(in: packet, leaving: pages, under: marks, sorted: sorted, progress: progress)
  }

  private func hidden(
    in packet: Packet, leaving pages: [Page], under marks: Set<Mark.ID>?, sorted: [Hidden.Text: [Hidden.Word]],
    progress: @Sendable (Double) -> Void
  ) async throws -> Hidden {
    var hidden = Hidden(in: packet, under: marks)
    let black = hidden.pagesToRead
    try await eachPage(of: black) { _, words in
      words?.map { FoundWord($0.text, in: $0.area) }
    } take: {
      hidden.learn($1, on: black[$0].id)
    }
    let rest = hidden.texts.filter { sorted[$0] == nil }
    hidden.sort(rest.isEmpty ? sorted : sorted.merging(await Telling.words(in: rest)) { first, _ in first })
    guard hidden.isLookedFor else { return hidden }
    let wanted = hidden
    // Nobody waits for the offer, so it leaves the Mac to whoever draws and scrolls meanwhile.
    try await InTurn.each(of: pages.count, atOnce: marks == nil ? SeveralPages.threads : 2) { index in
      try await orNothing { try await places(of: wanted, on: pages[index]) }
    } take: { index, places in
      hidden.look(at: pages[index], printed: places)
      progress(Double(index + 1) / Double(pages.count))
    }
    return hidden
  }

  /// Nil if a page couldn't be read, which is something else than a page without words.
  private func orNothing<T>(_ read: () async throws -> T) async throws -> T? {
    do { return try await read() } catch {
      try Task.checkCancellation()
      return nil
    }
  }
}

extension DocumentModel {
  /// That nobody could look on some pages, with the numbers that are written under them. One that was left out has none.
  func notRead(_ pages: [Page.ID]) -> String {
    let isTogether = picking != nil
    return Words.current.look.notRead(
      isTogether ? numbers(of: pages).sorted() : numbered(pages),
      !isTogether && pages.contains { packet.index(of: $0) == nil })
  }

  /// The same after a file has gone without a last look. It is a problem and no notice: it waits until whatever else is
  /// open was closed, and stays until somebody has read it. One message speaks for all pages.
  ///
  /// - Parameter detail: What became of the files, if nothing else says it.
  func sayNotRead(_ pages: [Page.ID], _ detail: String? = nil) {
    guard !pages.isEmpty else { return }
    let before = isSaid(Self.notRead) ? unlooked : []
    unlooked = before + pages.filter { !before.contains($0) }
    say(notRead(unlooked), detail, kind: .problem, id: Self.notRead, isDanger: true)
  }

  static let notRead = "notRead"

  /// Pages by the numbers that are written under them, or none for those that were left out.
  func numbered(_ pages: [Page.ID]) -> [Int] { pages.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted() }
}
