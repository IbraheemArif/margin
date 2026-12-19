import SwiftUI

/// An icon at any size, with its straight lines on whole pixels. It is decoration: the control around it has the name.
public struct Icon: View {
  private let art: IconArt
  private let size: CGFloat
  private let weight: CGFloat
  private let mark: Color?

  @Environment(\.displayScale) private var displayScale

  /// - Parameters:
  ///   - size: The side of the square, in points.
  ///   - weight: How thick the lines are beside the drawing's.
  ///   - mark: The colour for the part that stands for a person's mark. Nil draws it like the rest.
  public init(_ art: IconArt, size: CGFloat = 20, weight: CGFloat = 1, mark: Color? = nil) {
    self.art = art
    self.size = size
    self.weight = weight
    self.mark = mark
  }

  public var body: some View {
    ZStack {
      ForEach(Array(art.lines.enumerated()), id: \.offset) { _, line in
        IconLine(line: line, canvas: art.canvas, weight: weight, displayScale: displayScale)
          .fill(style(line))
          .opacity(line.opacity)
      }
    }
    .frame(width: size, height: size * art.canvas.height / art.canvas.width)
    .accessibilityHidden(true)
  }

  private func style(_ line: IconArt.Line) -> AnyShapeStyle {
    if line.isMark, let mark { return AnyShapeStyle(mark) }
    return AnyShapeStyle(.foreground)
  }
}

/// One line of an icon as a filled outline, so it can be drawn at any size.
struct IconLine: Shape {
  let line: IconArt.Line
  let canvas: CGSize
  var weight: CGFloat = 1
  let displayScale: CGFloat

  func path(in rect: CGRect) -> Path {
    let scale = rect.width / canvas.width
    let width = PixelFit.width(line.width * weight * scale, scale: displayScale)
    let source = CGMutablePath()
    for data in line.data {
      if let path = PathData.path(data) { source.addPath(path) }
    }
    if let rect = line.rect { source.addRect(rect) }

    var transform = CGAffineTransform(scaleX: scale, y: scale)
    guard let scaled = source.copy(using: &transform) else { return Path() }
    let path = CGMutablePath()
    path.addPath(PixelFit.fit(scaled, width: width, scale: displayScale, isCutSquare: line.isCutSquare))
    if let ellipse = line.ellipse { path.addEllipse(in: ellipse.applying(transform)) }

    // One outline for the whole line, so places where it crosses itself are not drawn twice.
    let outline = path.copy(
      strokingWithWidth: width, lineCap: line.isCutSquare ? .butt : .round, lineJoin: .round, miterLimit: 10)
    return Path(outline.normalized(using: .winding)).offsetBy(dx: rect.minX, dy: rect.minY)
  }
}
