import CoreGraphics
import Foundation
import MarginUI

// The app's signs as SVG, from the same lines that the app draws them with.

extension IconArt {
  /// *findPrivate* is *find-private* in the name of a file.
  var fileName: String {
    rawValue.reduce(into: "") { $0 += $1.isUppercase ? "-" + $1.lowercased() : String($1) }
  }

  /// As short as it can be written.
  static func number(_ value: CGFloat) -> String {
    String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value).replacing(/\.?0+$/, with: "")
  }

  var svg: String {
    func number(_ value: CGFloat) -> String { Self.number(value) }
    let shapes = lines.map { line in
      var parts = line.data.map { "<path d=\"\($0)\"/>" }
      if let rect = line.rect {
        parts.append(
          "<rect x=\"\(number(rect.minX))\" y=\"\(number(rect.minY))\" width=\"\(number(rect.width))\" "
            + "height=\"\(number(rect.height))\"/>")
      }
      if let ellipse = line.ellipse {
        parts.append(
          "<ellipse cx=\"\(number(ellipse.midX))\" cy=\"\(number(ellipse.midY))\" rx=\"\(number(ellipse.width / 2))\" "
            + "ry=\"\(number(ellipse.height / 2))\"/>")
      }
      let end = line.isCutSquare ? "butt" : "round"
      let opacity = line.opacity < 1 ? " opacity=\"\(number(line.opacity))\"" : ""
      return "<g stroke-width=\"\(number(line.width))\" stroke-linecap=\"\(end)\"\(opacity)>\(parts.joined())</g>"
    }
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(number(canvas.width)) \(number(canvas.height))\" "
      + "fill=\"none\" stroke=\"currentColor\" stroke-linejoin=\"round\">\(shapes.joined())</svg>\n"
  }
}
