import MarginUI
import SwiftUI

/// The pages of the drawing, put together from its pictures. In the app the canvas draws pages instead.
struct PaperPage: View {
  static let size = CGSize(width: 612, height: 792)

  enum Content {
    case picture(Image)
    case lease(Image, marks: CGPath, keys: CGPath)
    case signed(Image, name: CGPath)
    case form(Image)
  }

  let content: Content
  /// Points on screen for one point on the page.
  let zoom: CGFloat

  var body: some View {
    ZStack(alignment: .topLeading) {
      Palette.paper.color
      switch content {
      case .picture(let image): whole(image)
      case .lease(let image, let marks, let keys):
        whole(image)
        path(marks).stroke(
          Palette.pencil.color, style: StrokeStyle(lineWidth: 2.3 * zoom, lineCap: .round, lineJoin: .round))
        path(keys).fill(Palette.pencil.color)
        path(keys).stroke(Palette.pencil.color, lineWidth: 0.35 * zoom)
        Color.black
          .frame(width: 612 * 0.482 * zoom, height: 792 * 0.0341 * zoom)
          .offset(x: 612 * 0.1029 * zoom, y: 792 * 0.8333 * zoom)
      case .signed(let image, let name):
        whole(image)
        path(name).fill(Palette.pen.color)
      case .form(let image):
        image.resizable().interpolation(.high)
          .frame(width: 612 * zoom, height: 612 * 1617 / 2448 * zoom)
        fields
      }
    }
    .frame(width: 612 * zoom, height: 792 * zoom, alignment: .topLeading)
    .clipped()
  }

  private func whole(_ image: Image) -> some View {
    image.resizable().interpolation(.high)
  }

  private func path(_ path: CGPath) -> Path {
    Path(path).applying(CGAffineTransform(scaleX: zoom, y: zoom))
  }

  @ViewBuilder private var fields: some View {
    answer("Nora Ellis", x: 40, y: 104)
    answer("555-0104", x: 392, y: 104)
    answer("14 Alder Lane, Apartment 3", x: 40, y: 150)
    Palette.find.opacity(0.14).color
      .frame(width: 322 * zoom, height: 22 * zoom)
      .overlay(alignment: .bottom) { Palette.find.color.frame(height: 2.5).offset(y: 2.5) }
      .offset(x: 40 * zoom, y: 196 * zoom)
    answer("Port Ell", x: 40, y: 196, isTyping: true)
    ForEach(Array(blanks.enumerated()), id: \.offset) { _, blank in
      LinearGradient(
        colors: [Palette.find.opacity(0.07).color, Palette.find.opacity(0.17).color], startPoint: .top,
        endPoint: .bottom
      )
      .frame(width: blank.width * zoom, height: blank.height * zoom)
      .offset(x: blank.minX * zoom, y: blank.minY * zoom)
    }
  }

  private var blanks: [CGRect] {
    [
      CGRect(x: 392, y: 199, width: 102.75, height: 20), CGRect(x: 40, y: 254, width: 212, height: 22),
      CGRect(x: 292, y: 257, width: 136.75, height: 20), CGRect(x: 462, y: 261, width: 12, height: 12),
      CGRect(x: 512, y: 261, width: 12, height: 12),
    ]
  }

  private func answer(_ text: String, x: CGFloat, y: CGFloat, isTyping: Bool = false) -> some View {
    HStack(spacing: 1) {
      Text(text)
        .font(.system(size: 13 * zoom, weight: .medium))
        .foregroundStyle(Palette.pen.color)
      if isTyping {
        Palette.find.color.frame(width: 1.5, height: 14 * zoom)
      }
    }
    .fixedSize()
    .frame(height: 22 * zoom)
    .offset(x: (x + 2) * zoom, y: (y + 1.4) * zoom)
  }
}
