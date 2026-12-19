import CoreGraphics
import Testing

@testable import MarginUI

@Suite("Icons")
struct IconTests {
  @Test("Every line of every icon can be read", arguments: IconArt.allCases)
  func readable(art: IconArt) {
    #expect(!art.lines.isEmpty)
    for line in art.lines {
      #expect(!line.data.isEmpty || line.ellipse != nil || line.rect != nil)
      for data in line.data { #expect(PathData.path(data) != nil, "\(art): \(data)") }
    }
  }

  @Test("Every icon stays inside its square", arguments: IconArt.allCases, [1.0, 2.0])
  func inside(art: IconArt, scale: Double) {
    let size = CGSize(width: 20, height: 20 * art.canvas.height / art.canvas.width)
    for line in art.lines {
      let path = IconLine(line: line, canvas: art.canvas, displayScale: scale).path(
        in: CGRect(origin: .zero, size: size))
      #expect(!path.isEmpty)
      #expect(CGRect(origin: .zero, size: size).insetBy(dx: -0.6, dy: -0.6).contains(path.boundingRect))
    }
  }

  @Test("Path commands do what they do in the drawing")
  func commands() throws {
    let path = try #require(PathData.path("M1 2h3v4l-1-1H0V0z"))
    var points: [CGPoint] = []
    path.applyWithBlock { element in
      if element.pointee.type == .moveToPoint || element.pointee.type == .addLineToPoint {
        points.append(element.pointee.points[0])
      }
    }
    #expect(
      Array(points.prefix(6)) == [(1, 2), (4, 2), (4, 6), (3, 5), (0, 5), (0, 0)].map { CGPoint(x: $0.0, y: $0.1) })
    // Numbers that touch, and a pair that repeats the command.
    let end = try #require(PathData.path("m1.5.5-6.6-5 2 2")).currentPoint
    #expect(abs(end.x + 3.1) < 0.001 && abs(end.y + 2.5) < 0.001)
    // A smooth curve carries on in the direction of the one before it.
    let smooth = try #require(PathData.path("M0 0C0 1 1 2 2 2S4 3 4 4"))
    let plain = try #require(PathData.path("M0 0C0 1 1 2 2 2C3 2 4 3 4 4"))
    #expect(smooth == plain)
  }

  @Test("What isn't a path is refused", arguments: ["", "L1 1", "M1", "M1 1C1 1", "M1 1X4", "hello", "M1 1Z4"])
  func refused(text: String) {
    #expect(PathData.path(text) == nil)
  }

  @Test("Level and upright lines fill whole pixels", arguments: [1.0, 2.0, 3.0])
  func wholePixels(scale: Double) throws {
    for size in [18.0, 19, 20] {
      for art in [IconArt.text, .blackOut, .box, .plus] {
        for line in art.lines {
          let path = IconLine(line: line, canvas: art.canvas, displayScale: scale)
            .path(in: CGRect(x: 0, y: 0, width: size, height: size))
          let bounds = path.boundingRect
          #expect(isWhole(bounds.minY * scale) && isWhole(bounds.maxY * scale), "\(art) at \(size), \(scale)x")
        }
      }
    }
  }

  @Test("A line never disappears and never turns thicker than a pixel too much")
  func widths() {
    #expect(PixelFit.width(1.5, scale: 1) == 1)
    #expect(PixelFit.width(1.5, scale: 2) == 1.5)
    #expect(PixelFit.width(0.1, scale: 1) == 1)
    #expect(PixelFit.centre(4.1, width: 1, scale: 1) == 4.5)
    #expect(PixelFit.centre(4.1, width: 2, scale: 1) == 4)
  }

  private func isWhole(_ value: Double) -> Bool { abs(value - value.rounded()) < 0.01 }
}
