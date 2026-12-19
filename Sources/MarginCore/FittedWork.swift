import CoreGraphics
import Foundation

extension SavedWork {
  /// The same work on another version of its document.
  ///
  /// Marks stay where they were on their pages, and nobody can know whether that is still the right place: a black
  /// area can end up beside the words it was meant for. So the person has to be told to look.
  ///
  /// - Parameters:
  ///   - document: The new version, as it was opened. Pages it has more than the old one are put after the ones
  ///     that come before them in it.
  ///   - old: What the pages of the old version came from: the digest of the file, or of its picture for a photo.
  /// - Returns: The work, and how many pages and marks had no place in it any more.
  public func fitted(to document: Packet, insteadOf old: ContentDigest) throws -> (
    work: SavedWork, left: Int
  ) {
    let fresh = document.savedWork
    let sources =
      fresh.sources
      + sources.filter { source in
        source.digest != old && !fresh.sources.contains { $0.digest == source.digest }
      }

    /// Which page of the document a sheet shows, if it isn't one that was added.
    func number(of sheet: SavedSheet) -> Int? {
      switch sheet {
      case .page(let page, let file, _):
        self.sources.indices.contains(file) && self.sources[file].digest == old ? page : nil
      case .picture(let digest, _, _): digest == old ? 0 : nil
      }
    }

    func moved(_ sheet: SavedSheet) -> SavedSheet? {
      if let number = number(of: sheet) {
        guard fresh.pages.indices.contains(number) else { return nil }
        return fresh.pages[number].sheet.turned(sheet.turn)
      }
      guard case .page(let page, let file, let turn) = sheet else { return sheet }
      guard self.sources.indices.contains(file) else { return nil }
      let digest = self.sources[file].digest
      return sources.firstIndex { $0.digest == digest }.map { .page(page, file: $0, turn: turn) }
    }

    var left = 0
    var all: [SavedPage] = []
    /// Where the pages of the document are in `all`, by their numbers.
    var places: [Int: Int] = [:]
    for page in pages {
      guard let sheet = moved(page.sheet) else {
        left += 1
        continue
      }
      let shown = number(of: page.sheet)
      let size = shown.map { sheet.turn.size(document.pages[$0].size) }
      let marks = page.marks.filter { mark in size.map { mark.isUsable(on: $0) } ?? true }
      left += page.marks.count - marks.count
      // A straightened page shows a picture, and is still that page.
      if let number = shown ?? page.original.flatMap(number) { places[number] = all.count }
      all.append(
        SavedPage(
          id: page.id, sheet: sheet, original: page.original.flatMap(moved), isHeld: page.isHeld,
          marks: marks))
    }
    // What the person never saw can't have been held back, and a page that is missing from a copy without a word
    // would be worse than one too many.
    for (number, page) in fresh.pages.enumerated() where places[number] == nil {
      let place = (0..<number).reversed().lazy.compactMap { places[$0] }.first.map { $0 + 1 } ?? 0
      all.insert(page, at: place)
      for (other, index) in places where index >= place { places[other] = index + 1 }
      places[number] = place
    }
    guard all.count <= Limits.pages else { throw Problem.tooManyPages }
    guard all.contains(where: { !$0.isHeld }) else { throw Problem.workDoesNotFit }
    return (SavedWork(sources: sources, pages: all), left)
  }
}

extension SavedWork.SavedSheet {
  fileprivate var turn: QuarterTurn {
    switch self {
    case .page(_, _, let turn), .picture(_, _, let turn): turn
    }
  }

  fileprivate func turned(_ turn: QuarterTurn) -> Self {
    switch self {
    case .page(let page, let file, _): .page(page, file: file, turn: turn)
    case .picture(let digest, let size, _): .picture(digest, size: size, turn: turn)
    }
  }
}
