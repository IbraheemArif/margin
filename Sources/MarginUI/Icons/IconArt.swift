import CoreGraphics

/// The pictures on the controls, drawn on a 24 by 24 square.
public enum IconArt: String, CaseIterable, Sendable {
  case draw, text, fill, sign, blackOut
  case find, magnifier, previous, next, close, plus, minus, done
  case pen, highlighter, arrow, box, circle
  case down, up, intoPage
  case pages, glance, turn, crop, delete, holdBack, putBack
  case line, star, hexagon, bubble, more

  /// One line of an icon, and how it is drawn.
  struct Line: Sendable {
    var data: [String] = []
    var ellipse: CGRect?
    var rect: CGRect?
    var width: CGFloat = IconArt.lineWidth
    var isCutSquare = false
    var opacity = 1.0
    /// Drawn in pencil red when the tool is chosen.
    var isMark = false
  }

  static let side: CGFloat = 24
  static let lineWidth: CGFloat = 1.8

  var lines: [Line] {
    switch self {
    case .draw:
      [
        Line(
          data: ["m21.4 20.6-6.6-5M14.6 19l.2-3.4 3.4.2"], ellipse: CGRect(x: 2.6, y: 3.9, width: 14, height: 13.4),
          isMark: true)
      ]
    case .text: [Line(data: ["M5 7.2V4.8h14v2.4M12 4.8v14.4M9.2 19.2h5.6"])]
    case .fill: [Line(data: ["M3.5 18.6h17M3.5 5.4h6M6 10.4h1.6M12.4 14.6l7-9.2 1.8 1.4-7 9.2-2.4 1z"])]
    case .sign:
      [
        Line(data: [
          "M3.4 14.6C6.6 13 10.4 6.6 9 5 7.4 3.4 5.6 9.4 7 13.4c1 2.8 3 .6 4.2-1.8.4 2.2 1.2 2.8 2.6.8.6 1.8 1.6 2 "
            + "2.8.4 1 1 2.2 1 3.8.2",
          "M3 19.6h18",
        ])
      ]
    case .blackOut:
      [
        Line(data: ["M3.5 5.2h17M3.5 18.8h10"]),
        Line(data: ["M3.5 12h17"], width: 5.4, isCutSquare: true),
      ]
    case .line: [Line(data: ["M4.5 19 19.5 5"])]
    case .star:
      [Line(data: ["m12 3.8 2.5 5.4 5.9.7-4.4 4 1.2 5.8L12 16.8l-5.2 2.9L8 13.9l-4.4-4 5.9-.7z"])]
    case .hexagon: [Line(data: ["M8 5h8l4.4 7L16 19H8l-4.4-7z"])]
    case .bubble:
      [Line(data: ["M5.4 5h13.2c1.2 0 2 .8 2 2v7c0 1.2-.8 2-2 2h-8L6 20v-4h-.6c-1.2 0-2-.8-2-2V7c0-1.2.8-2 2-2z"])]
    case .more: [Line(data: ["M6 12h.01M12 12h.01M18 12h.01"], width: 2.6)]
    case .pages:
      [Line(rect: CGRect(x: 3.6, y: 5, width: 7, height: 14)), Line(rect: CGRect(x: 13.4, y: 5, width: 7, height: 14))]
    case .glance:
      [4, 13.5].flatMap { y in [4, 13.5].map { Line(rect: CGRect(x: $0, y: y, width: 6.5, height: 6.5)) } }
    case .turn:
      [
        Line(data: [
          "M19 8C17 4.8 13 3.4 9.4 4.7 5.8 6.1 3.7 9.8 4.3 13.5 4.9 17.3 8.1 20.1 12 20.2 15.8 20.3 19.2 17.7 20 14",
          "M20 4v4.5h-4.5",
        ])
      ]
    case .crop: [Line(data: ["M7 3v14h14M3 7h14v14"])]
    case .delete: [Line(data: ["M5 7h14M9.5 7V4.5h5V7M7 7l1 12.5h8L17 7"])]
    case .holdBack: [Line(data: ["M4 13v6h16v-6M12 4v10M8 10.5l4 4 4-4"])]
    case .putBack: [Line(data: ["M10 5 3.5 11.5 10 18M4 11.5h16"])]
    case .find: [Line(data: ["m15 15 5 5"], ellipse: CGRect(x: 4.5, y: 4.5, width: 12, height: 12))]
    // The same glass as Find, with a plus in the middle of it.
    case .magnifier:
      [
        Line(data: ["m15 15 5 5"], ellipse: CGRect(x: 4.5, y: 4.5, width: 12, height: 12)),
        // A hair lighter, or it would fill the glass.
        Line(data: ["M7.8 10.5h5.4M10.5 7.8v5.4"], width: 1.5),
      ]
    case .previous: [Line(data: ["m6 14.6 6-6 6 6"])]
    case .next: [Line(data: ["m6 9.4 6 6 6-6"])]
    case .close: [Line(data: ["m6.6 6.6 10.8 10.8M17.4 6.6 6.6 17.4"])]
    case .plus: [Line(data: ["M5.4 12h13.2M12 5.4v13.2"])]
    case .minus: [Line(data: ["M5.4 12h13.2"])]
    case .done: [Line(data: ["m4.6 12.8 4.8 5 10-11.4"])]
    case .pen: [Line(data: ["M4 20c3-8 5-12 7-11s-3 7 0 7 4-8 9-11"])]
    case .highlighter: [Line(data: ["M4 12h16"], width: 7, isCutSquare: true, opacity: 0.55)]
    case .arrow: [Line(data: ["M4 19 20 6M11 5.4 20 6l-1.6 8.6"])]
    case .box: [Line(rect: CGRect(x: 4, y: 6, width: 16, height: 12))]
    case .circle: [Line(ellipse: CGRect(x: 3.4, y: 5.6, width: 17.2, height: 12.8))]
    case .down: [Line(data: ["M12 5v13.6M6.4 13.2 12 18.8l5.6-5.6"])]
    case .up: [Line(data: ["M12 19V5.4M6.4 10.8 12 5.2l5.6 5.6"])]
    case .intoPage: [Line(data: ["M28 9.4 3 6.2M3 6.2l6.4-4M3 6.2l5.4 5.6"])]
    }
  }

  /// The square, or for the note's arrow the box, that the lines are drawn in.
  var canvas: CGSize {
    self == .intoPage ? CGSize(width: 30, height: 14) : CGSize(width: Self.side, height: Self.side)
  }
}
