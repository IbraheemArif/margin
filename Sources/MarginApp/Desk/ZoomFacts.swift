import AppKit

// What the tools that measure zooming want to do and to know.

extension DeskController {
  /// How many pixels make a point, said by whoever measures a window for a screen that this Mac doesn't have.
  package static var saidPixels: CGFloat?

  /// The number in the bar, dragged to a size.
  package func dragNumber(to zoom: Double) { dragSize(to: zoom) }
  package func letGoOfNumber() { endSizeDrag() }

  /// Whether a hand leads the size of the pages, and the desk isn't laid out yet as it is seen.
  package var leads: Bool { leader != nil }

  /// Takes the shadows of the pages away, to see what they cost.
  package func hideShadows(_ isHidden: Bool) { view.shadows.isHidden = isHidden }
  /// How many pages have layers on the desk.
  package var pagesOnDesk: Int { pageLayers.count }
}
