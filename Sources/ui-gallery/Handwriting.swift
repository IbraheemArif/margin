import CoreGraphics
import Foundation
import MarginUI
import SwiftUI

/// A finger writing a name that can't be read, with the tremble and the uneven speed of a real one.
enum Handwriting {
  /// The places a trackpad would report, ninety times a second.
  static func touches(tremble: Double) -> [[(location: CGPoint, time: Double)]] {
    var noise = SystemNoise(state: 7)
    var time = 0.0
    func line(_ seconds: Double, _ place: (Double) -> CGPoint) -> [(location: CGPoint, time: Double)] {
      let count = Int(seconds * 90)
      defer { time += 0.25 }
      return (0...count).map { step in
        let t = Double(step) / Double(count)
        // Starts and stops gently, as a hand does.
        let eased = t * t * (3 - 2 * t)
        let point = place(eased * 0.5 + t * 0.5)
        time += 1 / 90.0
        return (
          CGPoint(x: point.x + noise.next() * tremble, y: point.y + noise.next() * tremble), time
        )
      }
    }
    let capital = line(0.62) { t in
      let a = -0.5 * .pi + t * 2.5 * .pi
      return CGPoint(x: 150 - 46 * cos(a) + 40 * t - 22 * sin(a), y: 128 - 70 * sin(a) * (1 - 0.35 * t) - 20 + 46 * t)
    }
    let loops = line(1.7) { t in
      let a = t * 6.2 * 2 * .pi
      let height = 17 + 34 * pow(abs(sin(t * 2.9 * .pi)), 5)
      return CGPoint(x: 216 + 262 * t - 15 * sin(a) + 7 * cos(a), y: 158 + height * cos(a) * 0.62 - height * 0.4)
    }
    let flourish = line(0.34) { t in CGPoint(x: 466 - 300 * t, y: 206 - 22 * sin(t * .pi) + 4 * t) }
    let dot = line(0.04) { _ in CGPoint(x: 412, y: 92) }
    return [capital, loops, flourish, dot]
  }

  static func strokes(tremble: Double) -> [InkStroke] {
    touches(tremble: tremble).map { touches in
      var pen = InkPen()
      for touch in touches { pen.add(touch.location, time: touch.time) }
      return pen.finish()
    }
  }

  /// The same tremble every time, so the picture only changes when the pen does.
  private struct SystemNoise {
    var state: UInt64

    mutating func next() -> Double {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(state >> 33) / Double(1 << 30) - 1
    }
  }
}

/// What the trackpad reports, and the ink that comes of it.
struct InkStudy: View {
  var body: some View {
    let touches = Handwriting.touches(tremble: 1.1)
    Canvas { context, _ in
      for (index, tremble) in [1.1, 1.1].enumerated() {
        var layer = context
        layer.translateBy(x: -60, y: CGFloat(index) * 270 - 10)
        layer.scaleBy(x: 1.7, y: 1.25)
        if index == 0 {
          for line in touches {
            var path = Path()
            path.addLines(line.map(\.location))
            layer.stroke(path, with: .color(Palette.paperSoft.color), lineWidth: 0.5)
            for touch in line {
              let dot = CGRect(x: touch.location.x - 1, y: touch.location.y - 1, width: 2, height: 2)
              layer.fill(Path(ellipseIn: dot), with: .color(Palette.pencil.color))
            }
          }
        } else {
          let ink = Ink.outline(Handwriting.strokes(tremble: tremble))
          layer.fill(Path(ink), with: .color(Palette.pen.color))
        }
      }
    }
    .background(Palette.paper.color)
  }
}
