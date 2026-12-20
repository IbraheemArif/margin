import CoreGraphics
import MarginUI

// What stands on both sides of the paper, and whether it is shown: the pages at the left and the margin at the right.

extension DocumentModel {
  /// Whether the margin stands beside the paper.
  public var marginIsOpen: Bool { marginChoice ?? true }

  func switchPages() { pagesAreOpen.toggle() }

  func switchMargin() { marginChoice = !marginIsOpen }
}
