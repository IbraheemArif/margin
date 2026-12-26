import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import PDFKit

/// What somebody else wrote about a place on a page, as the file has it. It can be read here and not changed.
struct PageComment: Equatable, Sendable {
  let area: CGRect
  /// Who wrote it, and when.
  let head: String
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
              area: note.bounds,
              head: Words.current.index.comment(String((note.userName ?? "").prefix(80)), note.modificationDate),
              text: String(text.prefix(2_000)))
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

  /// The pages beside which something else was written before.
  func pages(withOtherCommentsThan before: [ObjectIdentifier: [Int: [PageComment]]]) -> [Page.ID] {
    // Nearly always a file has none, and there can be hundreds of files.
    let files = Set(comments.keys).union(before.keys).filter { comments[$0] ?? [:] != before[$0] ?? [:] }
    guard !files.isEmpty else { return [] }
    return packet.pages.filter { page in
      guard let (file, index) = page.source, case let id = ObjectIdentifier(file), files.contains(id) else {
        return false
      }
      return comments[id]?[index] != before[id]?[index]
    }.map(\.id)
  }

  /// Those on a page, level with what they are about. What lies under black isn't told.
  func commentFacts(on page: Page) -> [NoteFact] {
    guard let (file, index) = page.source, let all = comments[ObjectIdentifier(file)]?[index] else { return [] }
    let black = page.blackAreas
    return all.enumerated().compactMap { number, comment in
      let area = comment.area.applying(page.fromFile)
      guard page.shows(area), !black.contains(where: { $0.intersects(area) }) else { return nil }
      return NoteFact(
        target: .comment(page.id, number, area), title: comment.head, beside: .area(area, page: page.id),
        isCounted: false, own: .comment(comment.text))
    }
  }
}
