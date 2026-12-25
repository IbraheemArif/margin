import CoreGraphics
import Foundation
import MarginCore

/// A blank that someone makes by clicking where none was found.
package enum OwnBlank {
  /// Nil if there is no room for a word.
  package static func at(_ point: CGPoint, on page: Page) async throws -> FormBlank? {
    // People click on the line or a little above it. Nothing is known about how long it is, but it
    // ends before the next word and before the edge of the paper.
    let line = CGRect(x: point.x, y: point.y - 4, width: page.size.width - edge - point.x, height: 20)
    let end = try await PDFKitReader().bareWords(on: page).map(\.area).filter {
      $0.minX > point.x && $0.midY > line.minY && $0.midY < line.maxY
    }.map { $0.minX - 4 }.min()
    let longest = min(line.maxX, end ?? line.maxX) - point.x
    guard longest > 20, point.y > 10, point.y < page.size.height - 18 else { return nil }
    return FormBlank(
      id: "added " + UUID().uuidString, kind: .line,
      area: CGRect(x: point.x, y: line.minY, width: min(longest, AnswerSetting.usualLength), height: line.height),
      name: "Added by you", isOptional: true, longest: longest)
  }

  private static let edge: CGFloat = 12
}
