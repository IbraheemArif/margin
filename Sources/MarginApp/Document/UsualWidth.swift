import CoreGraphics
import MarginCore

extension DocumentModel {
  /// How wide most pages of this document are. What was added to it since doesn't count, as long as a page of its own is
  /// there.
  var usualWidth: CGFloat {
    if let keptWidth { return keptWidth }
    let width = countWidths()
    keptWidth = width
    return width
  }

  private func countWidths() -> CGFloat {
    let pages = packet.pages
    let own = pages.filter { $0.source?.file === packet.sources.first }
    var counts: [Int: (count: Int, width: CGFloat)] = [:]
    var best: (count: Int, width: CGFloat) = (0, 612)
    for page in own.isEmpty ? pages : own {
      let width = page.size.width
      let count = (counts[Int(width.rounded())]?.count ?? 0) + 1
      counts[Int(width.rounded())] = (count, width)
      // Of two that are as many, the one that came first.
      if count > best.count { best = (count, width) }
    }
    return best.width
  }
}
