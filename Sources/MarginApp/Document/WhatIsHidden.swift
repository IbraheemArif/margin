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
  ///   - told: Places that somebody was told about before.
  ///   - progress: Called after each page that leaves, with the part of them that was looked through.
  @MainActor
  func hidden(
    in packet: Packet, leaving pages: [Page], told: [MarginCore.LastLook.Place],
    progress: @Sendable (Double) -> Void = { _ in }
  ) async throws -> Hidden {
    // The dictionary belongs to the main thread, which is busy in a long document as soon as the last look opens. So what is
    // known by now is sorted before that, unless it is a lot.
    let texts = Hidden.texts(in: packet)
    let sorted = texts.count > 300 ? [:] : Telling.wordsNow(in: texts)
    return try await hidden(in: packet, leaving: pages, told: told, sorted: sorted, progress: progress)
  }

  private func hidden(
    in packet: Packet, leaving pages: [Page], told: [MarginCore.LastLook.Place], sorted: [Hidden.Text: [Hidden.Word]],
    progress: @Sendable (Double) -> Void
  ) async throws -> Hidden {
    var hidden = Hidden(in: packet)
    // A page that couldn't be read is nil here, which is something else than one without words.
    let black = hidden.pagesToRead
    try await eachPage(of: black) { _, words in
      words?.printed
    } take: {
      hidden.learn($1, on: black[$0].id)
    }
    let rest = hidden.texts.filter { sorted[$0] == nil }
    hidden.sort(rest.isEmpty ? sorted : sorted.merging(await Telling.words(in: rest)) { first, _ in first })
    guard hidden.isLookedFor else { return hidden }
    hidden.add(told)
    try await eachPage(of: pages) { [hidden] page, words in
      hidden.look(at: page, printed: words?.printed)
    } take: { index, look in
      hidden.take(look)
      progress(Double(index + 1) / Double(pages.count))
    }
    return hidden
  }
}

extension [PageWord] {
  fileprivate var printed: [FoundWord] { map { FoundWord($0.text, in: $0.area) } }
}

extension DocumentModel {
  /// That nobody could look on some pages, with the numbers that are written under them. One that was left out has none.
  func notRead(_ pages: [Page.ID]) -> String {
    let isTogether = picking != nil
    return Words.current.look.notRead(
      isTogether ? numbers(of: pages).sorted() : numbered(pages),
      !isTogether && pages.contains { packet.index(of: $0) == nil })
  }

  /// Pages by the numbers that are written under them, or none for those that were left out.
  func numbered(_ pages: [Page.ID]) -> [Int] { pages.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted() }
}
