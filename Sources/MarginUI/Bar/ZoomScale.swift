import Foundation

/// How zoom behaves, apart from how it looks.
public enum ZoomScale {
  public static let range = 0.25...8.0
  /// The sizes in the menu, which the arrow keys also step through.
  public static let steps = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 2, 3, 4, 6, 8]

  public static func clamped(_ zoom: Double) -> Double {
    min(max(zoom, range.lowerBound), range.upperBound)
  }

  public static func stepped(_ zoom: Double, up: Bool) -> Double {
    // A hair either side, so a zoom of 99.99% doesn't step to 100%.
    up ? steps.first { $0 > zoom + 0.005 } ?? range.upperBound : steps.last { $0 < zoom - 0.005 } ?? range.lowerBound
  }

  /// Dragging doubles the size every 180 points, at any size, so it always feels equally quick.
  public static func dragged(from zoom: Double, by distance: Double) -> Double {
    clamped(zoom * pow(2, distance / 180))
  }

  /// Reads what a person types: `150`, `150%` or `1,5` for the decimal comma are numbers, and words are not.
  public static func typed(_ text: String) -> Double? {
    let plain = text.replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace && $0 != "%" }
    guard let percent = Double(plain), percent.isFinite, percent > 0 else { return nil }
    return clamped(percent / 100)
  }

  public static func percent(_ zoom: Double) -> String { "\(Int((zoom * 100).rounded()))%" }
}
