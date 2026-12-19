import CoreGraphics

/// Where things lie in the empty window, at any size. It is the drawing, made smaller or larger as a whole.
public struct EmptyLayout: Equatable, Sendable {
  public let scale: CGFloat
  /// The top left of the headline.
  public let headline: CGPoint
  /// The papers, in the order the documents were last open. The first is the largest and lies in the middle.
  public let papers: [CGRect]
  /// The room for words under the headline.
  public let textWidth: CGFloat

  /// The drawing without its title bar.
  private static let drawn = CGSize(width: 1440, height: 848)
  /// Left edge and width in the drawing, in the same order as `papers`.
  private static let places: [(x: CGFloat, width: CGFloat)] = [(886, 300), (636, 224), (1212, 188)]
  private static let foot: CGFloat = 604
  private static let pageShape: CGFloat = 792 / 612

  /// - Parameters:
  ///   - aspects: Height divided by width of each document's first page. At most three are used.
  public init(size: CGSize, aspects: [CGFloat]) {
    let scale = min(max(min(size.width / Self.drawn.width, size.height / Self.drawn.height), 0.6), 1.25)
    self.scale = scale
    // What the scale leaves over goes round the whole, more below than above, as in the drawing.
    let x = max(0, (size.width - Self.drawn.width * scale) / 2)
    let y = max(0, (size.height - Self.drawn.height * scale) * 0.45)
    headline = CGPoint(x: (x + 96 * scale).rounded(), y: (y + 216 * scale).rounded())
    let first = Self.places[1].x * scale + x
    textWidth = min(310, first - headline.x - 28)
    papers = zip(aspects, Self.places).map { aspect, place in
      let width = (place.width * scale).rounded()
      // Wide pages stay wide, and long ones end where the headline has room above.
      let height = min((width * aspect).rounded(), (width * Self.pageShape * 1.12).rounded())
      return CGRect(
        x: (x + place.x * scale).rounded(), y: (y + Self.foot * scale).rounded() - height, width: width,
        height: height)
    }
  }
}
