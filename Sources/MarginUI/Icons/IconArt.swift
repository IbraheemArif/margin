import CoreGraphics

/// The pictures on the controls, drawn on a 24 by 24 square.
public enum IconArt: String, CaseIterable, Sendable {
  case select, fill, text, sign, date, yours, note, shapes, stamp, editText, whiteOut, blackOut, findPrivate
  case pickPages, numbers, watermark, further
  case undo, redo, print, pagesSide, marginSide
  case find, magnifier, previous, next, close, plus, minus, done
  case pen, highlighter, arrow, box, circle
  case down, up, intoPage
  case pages, glance, turn, crop, delete, leaveOut, putBack
  case line, star, hexagon, bubble, more

  /// One line of an icon, and how it is drawn.
  package struct Line: Sendable {
    package var data: [String] = []
    package var ellipse: CGRect?
    package var rect: CGRect?
    package var width: CGFloat = IconArt.lineWidth
    package var isCutSquare = false
    package var opacity = 1.0
  }

  static let side: CGFloat = 24
  static let lineWidth: CGFloat = 1.8

  package var lines: [Line] {
    switch self {
    case .select: [Line(data: ["m6 3.5 12.5 8.7-5.7 1.1 3.2 6-2.3 1.2-3.2-6.1-4.1 4z"])]
    case .date:
      [
        Line(data: ["M4 10h16M8.5 3v4.5M15.5 3v4.5"], rect: CGRect(x: 4, y: 5.5, width: 16, height: 15)),
        Line(data: ["M8 14.6h.01M12 14.6h.01M16 14.6h.01"]),
      ]
    // A card with somebody on it, and a few lines about them.
    case .yours:
      [
        Line(
          data: ["M5.9 15.8c.3-1.7 1.4-2.6 2.9-2.6s2.6.9 2.9 2.6M14.6 10h3.4M14.6 14h3.4"],
          rect: CGRect(x: 3, y: 5, width: 18, height: 14)),
        Line(ellipse: CGRect(x: 7, y: 7.6, width: 3.6, height: 3.6)),
      ]
    case .note: [Line(data: ["M5 4.5h14v11l-4 4H5zM15 19.5v-4h4M8.5 9h7M8.5 12.5h4"])]
    case .shapes:
      [
        Line(
          ellipse: CGRect(x: 10.5, y: 3.5, width: 10, height: 10), rect: CGRect(x: 3.5, y: 9.5, width: 11, height: 10.5)
        )
      ]
    case .stamp:
      [
        Line(data: [
          "M9.5 13c.6-2.6-1.5-4-1.5-6.2C8 4.6 9.8 2.8 12 2.8s4 1.8 4 4C16 9 13.9 10.4 14.5 13M5 13h14v4H5zM5.5 20.5h13"
        ])
      ]
    case .editText:
      [Line(data: ["M4 6.5V4.5h11v2M9.5 4.5v11M7.5 15.5h4M13.5 19.5l.8-3 5.2-5.2 2.2 2.2-5.2 5.2z"])]
    case .whiteOut: [Line(data: ["m8.5 19.5-5-5L14 4l6 6-9.5 9.5zM9 9l6 6M8.5 19.5h11"])]
    case .findPrivate:
      [
        Line(
          data: ["M4 8V4h4M16 4h4v4M20 16v4h-4M8 20H4v-4M8 16.5c.7-2 2.2-3 4-3s3.3 1 4 3"],
          ellipse: CGRect(x: 9.7, y: 8.2, width: 4.6, height: 4.6))
      ]
    // A page with a tick at its corner.
    case .pickPages:
      [
        Line(
          data: ["M17 8.6V3.5H4.5v16h4.6", "m13.4 16.2 1.9 1.9 3.3-3.8"],
          ellipse: CGRect(x: 10.4, y: 10.4, width: 11.2, height: 11.2))
      ]
    case .numbers:
      [Line(data: ["M10.4 10.2 12.2 9v6.4M10.2 15.4h3.8"], rect: CGRect(x: 5.5, y: 3.5, width: 13, height: 17))]
    case .watermark:
      [
        Line(
          data: ["M12 7.8c1.9 2.2 2.9 3.7 2.9 5.2 0 1.7-1.3 2.9-2.9 2.9S9.1 14.7 9.1 13c0-1.5 1-3 2.9-5.2z"],
          rect: CGRect(x: 5.5, y: 3.5, width: 13, height: 17))
      ]
    case .further: [Line(data: ["m6 6.5 5.5 5.5L6 17.5M12.5 6.5 18 12l-5.5 5.5"])]
    case .undo: [Line(data: ["M8 5 3.5 9.5 8 14M4 9.5h10c3 0 5.5 2.5 5.5 5.5s-2.5 5.5-5.5 5.5h-3"])]
    case .redo: [Line(data: ["m16 5 4.5 4.5L16 14M20 9.5H10C7 9.5 4.5 12 4.5 15S7 20.5 10 20.5h3"])]
    case .print: [Line(data: ["M7 8.5V4h10v4.5M7 16.5H4v-8h16v8h-3M7 13.5h10V20H7z"])]
    case .pagesSide:
      [Line(data: ["M9.5 5v14M5.9 8.5h1.4M5.9 11.5h1.4"], rect: CGRect(x: 3.5, y: 5, width: 17, height: 14))]
    case .marginSide:
      [Line(data: ["M13.5 5v14M16 9h2M16 12h2"], rect: CGRect(x: 3.5, y: 5, width: 17, height: 14))]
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
    // A page with a line through its corner.
    case .leaveOut: [Line(data: ["M8.5 22.5 22 9"], rect: CGRect(x: 4.5, y: 3.5, width: 13, height: 17))]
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
    case .highlighter: [Line(data: ["m13.5 4.5 6 6-8 8H7l-2-2V14zM10 8l6 6M4 21h7"])]
    case .arrow: [Line(data: ["M4 19 20 6M11 5.4 20 6l-1.6 8.6"])]
    case .box: [Line(rect: CGRect(x: 4, y: 6, width: 16, height: 12))]
    case .circle: [Line(ellipse: CGRect(x: 3.4, y: 5.6, width: 17.2, height: 12.8))]
    case .down: [Line(data: ["M12 5v13.6M6.4 13.2 12 18.8l5.6-5.6"])]
    case .up: [Line(data: ["M12 19V5.4M6.4 10.8 12 5.2l5.6 5.6"])]
    case .intoPage: [Line(data: ["M28 9.4 3 6.2M3 6.2l6.4-4M3 6.2l5.4 5.6"])]
    }
  }

  /// The square, or for the note's arrow the box, that the lines are drawn in.
  package var canvas: CGSize {
    self == .intoPage ? CGSize(width: 30, height: 14) : CGSize(width: Self.side, height: Self.side)
  }
}
