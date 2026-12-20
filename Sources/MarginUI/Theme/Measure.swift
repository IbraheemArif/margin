import SwiftUI

/// Sizes in points, from the design.
public enum Measure {
  public static let smallestWindow = CGSize(width: 900, height: 600)
  public static let openingWindow = CGSize(width: 1440, height: 900)
  public static let bar: CGFloat = 52
  /// Where the name starts, past the window's own three buttons.
  public static let barLeading: CGFloat = 94

  public static let strip: CGFloat = 132
  public static let thumb: CGFloat = 78
  public static let thumbSpacing: CGFloat = 18
  /// From the top of the strip to the first page.
  public static let stripTop: CGFloat = 12

  public static let margin: CGFloat = 296
  /// The small arrows cross the edge of the paper by this much. `MarginColumn` is this much wider than the margin.
  public static let arrowReach: CGFloat = 16
  public static let noteLeading: CGFloat = 30
  public static let noteTrailing: CGFloat = 18
  public static let noteSpacing: CGFloat = 8

  public static let tray: CGFloat = 50
  public static let trayBottom: CGFloat = 22
  public static let trayStripSpacing: CGFloat = 8

  /// The smallest a thing to press may be, and the space that answers to it.
  public static let press: CGFloat = 28
  public static let hit: CGFloat = 32

  public static let focusWidth: CGFloat = 2
  public static let focusDistance: CGFloat = 3
}

public enum Corner {
  public static let small: CGFloat = 6
  public static let large: CGFloat = 8
  public static let tool: CGFloat = 10
  public static let tray: CGFloat = 14
  public static let sheet: CGFloat = 14
}

extension Shape where Self == RoundedRectangle {
  /// The only way a corner is drawn here. It bends continuously, and what follows it has to bend the same way.
  public static func rounded(_ corner: CGFloat) -> RoundedRectangle {
    RoundedRectangle(cornerRadius: corner, style: .continuous)
  }
}
