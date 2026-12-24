import CoreGraphics
import MarginApp

/// The same made-up name, written quickly by somebody who signs often: leaning, joined up and never quite even.
///
/// For pictures that people look at closely. The tests write `Writing.name`, whose places they know.
extension Writing {
  /// Upright on a line at 0, with small letters about 30 high. They lean when they are written.
  private static let quickTurns: [[(Double, Double)]] = [
    // N, in one go and out over the next letter.
    [
      (-6, 8), (-3, 1), (5, 10), (11, 40), (15, 74), (19, 80), (23, 62), (31, 24), (38, 1), (42, 6), (46, 40), (53, 80),
      (63, 97), (76, 99),
    ],
    [
      (74, 28), (64, 27), (57, 14), (61, 2), (71, 2), (78, 14), (75, 27), (81, 24), (91, 25), (96, 33), (100, 27),
      (109, 26), (108, 12), (112, 1), (121, 6), (131, 23), (145, 28), (137, 29), (127, 18), (128, 4), (137, 3),
      (146, 16), (150, 29), (148, 12), (153, 1), (163, 4), (176, 13),
    ],
    // The family name, with a line after it.
    [
      (236, 70), (227, 84), (211, 85), (203, 69), (210, 53), (224, 48), (208, 47), (190, 31), (187, 11), (201, -2),
      (221, 5), (241, 36), (251, 76), (247, 92), (239, 80), (235, 42), (239, 6), (248, 1), (263, 30), (272, 66),
      (269, 80), (261, 69), (257, 36), (261, 5), (269, 1), (279, 14), (285, 27), (283, 11), (288, 1), (296, 9),
      (306, 30), (308, 18), (312, 6), (303, -3), (297, 2), (310, 1), (334, 7), (366, 5), (392, 11),
    ],
    [(291, 43), (293, 44)],
  ]

  public static var quickSignature: StoredSignature {
    let strokes = quickTurns.map { turn in
      paced(turn.map { x, y in CGPoint(x: 30 + (x + y * 0.27) * 1.1, y: 40 + (100 - y - x * 0.022) * 1.1) })
    }
    return kept(strokes)
  }

  /// Places a pen would report along a smooth line: far apart where the hand is quick, close together where it turns.
  private static func paced(_ places: [CGPoint]) -> [CGPoint] {
    guard places.count > 2 else { return places }
    let line = curve(places, step: 0.25)
    // How far to look back and ahead for a turn.
    let reach = 14
    var points = [line[0]]
    var index = 0
    while index < line.count - 1 {
      let (before, here, after) = (line[max(index - reach, 0)], line[index], line[min(index + reach, line.count - 1)])
      let (into, out) = (
        CGPoint(x: here.x - before.x, y: here.y - before.y), CGPoint(x: after.x - here.x, y: after.y - here.y)
      )
      let length = hypot(into.x, into.y) + hypot(out.x, out.y)
      let turn = abs(atan2(into.x * out.y - into.y * out.x, into.x * out.x + into.y * out.y)) / max(length, 0.001)
      let step = max(1, 3.4 / (1 + turn * 20))
      var gone = 0.0
      repeat {
        gone += hypot(line[index + 1].x - line[index].x, line[index + 1].y - line[index].y)
        index += 1
      } while gone < step && index < line.count - 1
      points.append(line[index])
    }
    return points
  }
}
