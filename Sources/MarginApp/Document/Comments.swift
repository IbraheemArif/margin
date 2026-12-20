import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import PDFKit

/// What somebody else wrote about a place on a page, as the file has it. It can be read here and not changed.
struct PageComment: Equatable, Sendable {
  let area: CGRect
  let author: String
  let text: String
}

extension SourceFile {
  /// More than anybody reads beside one page.
  private static let mostComments = 200

  /// By the number of the page, counted from 0.
  func comments() -> [Int: [PageComment]] {
    var all: [Int: [PageComment]] = [:]
    for index in 0..<pageCount {
      guard !Task.isCancelled else { return all }
      let found = withPage(index) { page -> [PageComment] in
        page.annotations.lazy.filter { Self.kinds.contains($0.type ?? "") }.prefix(Self.mostComments)
          .compactMap { note in
            let text = (note.contents ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, note.bounds.width.isFinite, note.bounds.height.isFinite else { return nil }
            return PageComment(
              area: note.bounds, author: String((note.userName ?? "").prefix(80)), text: String(text.prefix(2_000)))
          }
      }
      if let found, !found.isEmpty { all[index] = found }
    }
    return all
  }

  /// Remarks and marks that can carry one. Not links, fields, or the small window that belongs to a remark.
  private static let kinds: Set = [
    "Text", "FreeText", "Highlight", "Underline", "Squiggly", "StrikeOut", "Square", "Circle", "Line", "Ink", "Stamp",
    "Caret",
  ]
}

extension DocumentModel {
  func readComments() {
    for file in packet.sources where comments[ObjectIdentifier(file)] == nil {
      comments[ObjectIdentifier(file)] = [:]
      Task { [weak self] in
        guard let found = try? await aside(at: .utility, { file.comments() }), !found.isEmpty, let self else { return }
        comments[ObjectIdentifier(file)] = found
        desk?.handChanged()
      }
    }
  }

  /// Those on the pages that are here, level with what they are about. What lies under black isn't told.
  var commentFacts: [NoteFact] {
    guard comments.values.contains(where: { !$0.isEmpty }) else { return [] }
    return packet.pages.flatMap { page -> [NoteFact] in
      guard let (file, index) = page.source, let all = comments[ObjectIdentifier(file)]?[index] else { return [] }
      let black = page.blackAreas
      return all.enumerated().compactMap { number, comment in
        let area = comment.area.applying(page.fromFile)
        guard page.shows(area), !black.contains(where: { $0.intersects(area) }) else { return nil }
        return NoteFact(
          target: .comment(page.id, number, area), title: comment.author, beside: .area(area, page: page.id),
          isCounted: false, own: .comment(comment.text))
      }
    }
  }
}
