import SwiftUI
import os

/// Strokes as a shape, as large as fits.
public struct SignatureShape: Shape {
  private let strokes: [InkStroke]
  private let isLeading: Bool

  /// - Parameter isLeading: It begins at the left, and isn't in the middle.
  public init(strokes: [InkStroke], isLeading: Bool = false) {
    self.strokes = strokes
    self.isLeading = isLeading
  }

  public func path(in rect: CGRect) -> Path {
    let outline = Outlines.outline(of: strokes)
    let bounds = outline.boundingBoxOfPath
    guard !outline.isEmpty, bounds.width > 0, bounds.height > 0 else { return Path() }
    let scale = min(rect.width / bounds.width, rect.height / bounds.height)
    let middle = isLeading ? rect.minX + bounds.width * scale / 2 : rect.midX
    let fit = CGAffineTransform(translationX: middle, y: rect.midY)
      .scaledBy(x: scale, y: scale)
      .translatedBy(x: -bounds.midX, y: -bounds.midY)
    return Path(outline).applying(fit)
  }
}

/// The outlines worked out lately. A shape is asked for its path whenever the view round it changes.
private enum Outlines {
  private struct Entry: @unchecked Sendable {
    let strokes: [InkStroke]
    /// Nothing changes a path after it is made, so it can be shared.
    let path: CGPath
  }

  private static let limit = 24
  private static let entries = OSAllocatedUnfairLock(initialState: [Entry]())

  static func outline(of strokes: [InkStroke]) -> CGPath {
    if let known = entries.withLock({ $0.first { $0.strokes == strokes } }) { return known.path }
    let entry = Entry(strokes: strokes, path: Ink.outline(strokes))
    entries.withLock { $0 = [entry] + $0.prefix(limit - 1) }
    return entry.path
  }
}
