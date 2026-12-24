import CoreGraphics
import MarginApp
import MarginUI

/// A made-up name, the way a hand writes it. Places are on the signature pad, from its top left.
public enum Writing {
  private static let turns: [[(Double, Double)]] = [
    [(6, 52), (12, 30), (32, 22), (38, 40), (28, 80), (14, 122)],
    [(35, 28), (54, 70), (76, 118), (92, 62), (114, 4)],
    [
      (130, 84), (116, 88), (108, 104), (118, 118), (134, 112), (138, 94), (128, 84), (142, 92),
      (156, 88), (162, 96), (156, 118),
    ],
    [(158, 98), (170, 85), (184, 88), (196, 92)],
    [
      (212, 88), (196, 84), (184, 100), (190, 118), (204, 112), (213, 88), (211, 108), (220, 119),
      (236, 108),
    ],
    [
      (318, 30), (296, 12), (272, 26), (277, 52), (300, 58), (272, 67), (256, 96), (272, 121),
      (304, 114), (324, 94), (350, 48), (358, 14), (347, 18), (337, 70), (339, 110), (352, 118),
      (366, 98), (390, 48), (398, 14), (387, 18), (377, 70), (379, 110), (392, 118), (406, 97),
      (414, 84), (410, 110), (420, 119), (432, 102), (444, 82), (448, 97), (455, 111), (443, 121),
      (431, 114),
    ],
    [(416, 60), (417, 61)],
  ]

  /// What a pointer would report, about ninety times a second.
  public static func name(scale: CGFloat = 0.92, at corner: CGPoint = CGPoint(x: 100, y: 74))
    -> [[CGPoint]]
  {
    turns.map { turn in
      let places = turn.map { CGPoint(x: $0.0, y: $0.1) }
      return curve(places).map {
        CGPoint(x: corner.x + $0.x * scale, y: corner.y + $0.y * scale)
      }
    }
  }

  /// The same name as the pad would have kept it.
  public static var signature: StoredSignature { kept(name()) }

  /// The strokes as the pad keeps them, thinner where the hand was quick.
  static func kept(_ strokes: [[CGPoint]]) -> StoredSignature {
    StoredSignature(
      strokes: strokes.map { points in
        var pen = InkPen()
        for (index, point) in points.enumerated() { pen.add(point, time: Double(index) / 90) }
        return pen.finish()
      })
  }

  /// Points along a smooth line through all of them.
  static func curve(_ places: [CGPoint], step: CGFloat = 7) -> [CGPoint] {
    guard places.count > 2 else { return places }
    var points: [CGPoint] = [places[0]]
    for index in places.indices.dropLast() {
      let (b, c) = (places[index], places[index + 1])
      let a = index > 0 ? places[index - 1] : b
      let d = index + 2 < places.count ? places[index + 2] : c
      let count = max(Int(hypot(c.x - b.x, c.y - b.y) / step), 2)
      for part in 1...count {
        let t = CGFloat(part) / CGFloat(count)
        func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
          0.5
            * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t
              + (3 * b - a - 3 * c + d) * t * t * t)
        }
        points.append(CGPoint(x: mix(a.x, b.x, c.x, d.x), y: mix(a.y, b.y, c.y, d.y)))
      }
    }
    return points
  }

  /// A circle drawn in a hurry: not quite round, and a little past where it began.
  public static func roughCircle(in area: CGRect) -> [CGPoint] {
    (0...46).map { step in
      let angle = -2.2 + Double(step) / 46 * 2 * .pi * 1.04
      let wobble = 1 + 0.03 * sin(angle * 3)
      return CGPoint(
        x: area.midX + area.width / 2 * wobble * cos(angle),
        y: area.midY + area.height / 2 * wobble * sin(angle))
    }
  }

  /// An arrow drawn in one go: to the tip, and back along each side.
  public static func roughArrow(from tail: CGPoint, to tip: CGPoint, side: CGFloat = 13)
    -> [CGPoint]
  {
    let angle = atan2(tip.y - tail.y, tip.x - tail.x)
    func barb(_ turn: CGFloat) -> CGPoint {
      CGPoint(x: tip.x - side * cos(angle + turn), y: tip.y - side * sin(angle + turn))
    }
    let corners = [tail, tip, barb(0.6), tip, barb(-0.6)]
    return zip(corners, corners.dropFirst()).flatMap { a, b in
      (0..<14).map { step in
        let t = CGFloat(step) / 14
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
      }
    } + [barb(-0.6)]
  }
}
