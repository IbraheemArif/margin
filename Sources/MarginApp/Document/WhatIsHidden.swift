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
  func hidden(
    in packet: Packet, leaving pages: [Page], told: [MarginCore.LastLook.Place]
  ) async throws -> Hidden {
    var hidden = Hidden(in: packet)
    for page in hidden.pagesToRead { hidden.learn(try await printed(on: page), on: page.id) }
    hidden.sort(await Telling.words(in: hidden.texts))
    guard hidden.isLookedFor else { return hidden }
    hidden.add(told)
    for page in pages { hidden.look(at: page, printed: try await printed(on: page)) }
    return hidden
  }

  /// Nil if it couldn't be read, which is something else than a page without words.
  private func printed(on page: Page) async throws -> [FoundWord]? {
    do { return try await words(on: page).map { FoundWord($0.text, in: $0.area) } } catch {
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

  /// Pages by the numbers that are written under them, or none for those that were left out.
  func numbered(_ pages: [Page.ID]) -> [Int] { pages.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted() }
}
