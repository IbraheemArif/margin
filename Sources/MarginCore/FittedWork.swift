import CoreGraphics
import Foundation

/// Work that was taken to another version of its document, and what the person has to be told about it.
public struct FittedWork: Sendable {
  public let work: SavedWork
  /// How many pages and marks had no place in it any more.
  public let left: Int
  /// Pages that are held back and may not be the ones that were meant. They are numbers in the new version, from 0.
  public let doubtfulHeld: [Int]
  /// The same for pages with something blacked out.
  public let doubtfulBlack: [Page.ID]
  /// Pages that were held back, or had something blacked out, and have no place in the new version. What was on them
  /// may be on another page now, where nothing hides it.
  public let lostHeld: Int
  public let lostBlack: Int
}

extension SavedWork {
  /// The same work on another version of its document.
  ///
  /// Each page goes where the same page is now, as far as it is known again, and otherwise where it would be if none
  /// was exchanged. Marks stay where they were on their pages, and nobody can know whether that is still the right
  /// place: a black area can end up beside the words it was meant for. So the person has to be told to look.
  ///
  /// - Parameters:
  ///   - document: The new version, as it was opened. Pages it has more than the old one are put after the ones
  ///     that come before them in it.
  ///   - old: What the pages of the old version came from: the digest of the file, or of its picture for a photo.
  ///   - known: The likeness of each page of the old version and of the new one, as far as anyone knows them.
  public func fitted(
    to document: Packet, insteadOf old: ContentDigest,
    known: (old: [PageLikeness?], new: [PageLikeness?]) = ([], [])
  ) throws -> FittedWork {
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

    func filled(_ likenesses: [PageLikeness?], to count: Int) -> [PageLikeness?] {
      likenesses.prefix(count) + Array(repeating: nil, count: max(count - likenesses.count, 0))
    }
    let numbers = pages.flatMap { [$0.sheet, $0.original] }.compactMap { $0.flatMap(number) }
    guard numbers.allSatisfy((0..<Limits.pages).contains) else { throw Problem.savedWorkDamaged }
    let count = max((numbers.max() ?? 0) + 1, min(known.old.count, Limits.pages))
    let pairs = PagePairs(filled(known.old, to: count), filled(known.new, to: fresh.pages.count))

    func moved(_ sheet: SavedSheet) -> SavedSheet? {
      if let number = number(of: sheet) {
        return pairs.places[number].map { fresh.pages[$0].sheet.turned(sheet.turn) }
      }
      guard case .page(let page, let file, let turn) = sheet else { return sheet }
      guard self.sources.indices.contains(file) else { return nil }
      let digest = self.sources[file].digest
      return sources.firstIndex { $0.digest == digest }.map { .page(page, file: $0, turn: turn) }
    }

    var left = 0
    var (lostHeld, lostBlack) = (0, 0)
    var (held, black): ([Int], [Page.ID]) = ([], [])
    var all: [SavedPage] = []
    /// Where the pages of the document are in `all`, by their new numbers.
    var places: [Int: Int] = [:]
    for page in pages {
      guard let every = page.everyMark else { throw Problem.savedWorkDamaged }
      guard let sheet = moved(page.sheet) else {
        left += 1
        if page.isHeld { lostHeld += 1 } else if every.contains(where: \.isBlackout) { lostBlack += 1 }
        continue
      }
      let shown = number(of: page.sheet).flatMap { pairs.places[$0] }
      let whole = shown.map { document.pages[$0].size }
      // A page that is smaller now may not have the part that was kept, and then all of it is shown.
      var trim = page.trim
      if let whole, let kept = trim?.sheet,
        !CGRect(origin: .zero, size: whole).insetBy(dx: -0.5, dy: -0.5).contains(kept)
      {
        trim?.sheet = nil
      }
      // Where the part that was kept lies on all of the page. Marks beside it have to be on the page as well.
      let corner =
        whole.flatMap { whole in
          page.trim?.sheet.map { sheet.turn.corner(of: $0, on: whole) }
        } ?? .zero
      let isWhole = trim?.sheet == nil && page.trim?.sheet != nil
      var cutOff = Set((page.cutOff ?? []).map(\.mark.id))
      let marks = every.compactMap { mark -> Mark? in
        guard let whole else { return mark }
        let there = mark.moved(by: corner.x, corner.y)
        guard there.isUsable(on: sheet.turn.size(whole)) else { return nil }
        // Something else may be printed there now.
        return (isWhole ? there : mark).elsewhere
      }
      if isWhole { cutOff = [] }
      left += every.count - marks.count
      // A straightened page shows a picture, and is still that page.
      var isGone = page.isGone
      if let number = number(of: page.sheet) ?? page.original.flatMap(number), let place = pairs.places[number] {
        places[place] = all.count
        if !pairs.known.contains(number) {
          if page.isHeld {
            held.append(place)
            // It may not be the one that was deleted, so it is in the margin, where someone sees it.
            isGone = nil
          } else if marks.contains(where: { $0.cover != nil && (shown != nil || cutOff.contains($0.id)) }) {
            black.append(page.id)
          }
        }
      }
      all.append(
        SavedPage(
          id: page.id, sheet: sheet, original: page.original.flatMap(moved), isHeld: page.isHeld,
          isGone: isGone, trim: trim, all: marks, cutOff: cutOff))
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
    return FittedWork(
      work: SavedWork(sources: sources, pages: all, labels: labels, reader: reader), left: left,
      doubtfulHeld: held.sorted(), doubtfulBlack: black,
      lostHeld: lostHeld, lostBlack: lostBlack)
  }

  /// The same work without the pages of files that are lost, and how many those were. Nothing of them can be sent, so
  /// nothing goes out that was held back or blacked out on them.
  public func without(_ lost: Set<ContentDigest>) throws -> (work: SavedWork, left: Int) {
    let kept = sources.filter { !lost.contains($0.digest) }
    func found(_ sheet: SavedSheet) throws -> SavedSheet? {
      switch sheet {
      case .picture(let digest, _, _): return lost.contains(digest) ? nil : sheet
      case .page(let page, let file, let turn):
        guard sources.indices.contains(file) else { throw Problem.savedWorkDamaged }
        return kept.firstIndex { $0.digest == sources[file].digest }.map { .page(page, file: $0, turn: turn) }
      }
    }
    let left = try pages.compactMap { page in
      try found(page.sheet).map { sheet in
        SavedPage(
          id: page.id, sheet: sheet, original: try page.original.flatMap(found), isHeld: page.isHeld,
          isGone: page.isGone, trim: page.trim, marks: page.marks, cutOff: page.cutOff)
      }
    }
    guard left.contains(where: { !$0.isHeld }) else { throw Problem.workDoesNotFit }
    let work = SavedWork(sources: kept, pages: left, labels: labels, reader: reader)
    return (work, pages.count - left.count)
  }
}

extension QuarterTurn {
  /// How far the lower left corner of a part of a page lies from that of all of it, once the page is turned.
  fileprivate func corner(of part: CGRect, on whole: CGSize) -> CGPoint {
    CGPoint.zero.applying(transform(on: part.size).inverted())
      .applying(CGAffineTransform(translationX: part.minX, y: part.minY)).applying(transform(on: whole))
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
