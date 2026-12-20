import SwiftUI

/// Sizes in points, from the design.
public enum Measure {
  public static let smallestWindow = CGSize(width: 900, height: 600)
  public static let openingWindow = CGSize(width: 1440, height: 900)
  /// From here on there is room for larger previews, a wider margin and larger signs.
  public static func isLarge(_ window: CGSize) -> Bool { window.width >= 1750 && window.height >= 980 }
  public static let bar: CGFloat = 52
  /// Where the name starts, past the window's own three buttons.
  public static let barLeading: CGFloat = 94

  public static let strip: CGFloat = 132
  public static let thumb: CGFloat = 78
  public static let thumbSpacing: CGFloat = 18
  /// From the top of the strip to the first page.
  public static let stripTop: CGFloat = 12

  /// The margin in a usual window. How wide it is in this one says `DeskLayout`, and the views are told.
  public static let margin: CGFloat = 296
  public static func margin(in window: CGSize) -> CGFloat { isLarge(window) ? 400 : margin }
  /// From the foot of the margin to that of the window.
  public static let marginFoot: CGFloat = 24
  /// The small arrows cross the edge of the paper by this much. `MarginColumn` is this much wider than the margin.
  public static let arrowReach: CGFloat = 16
  public static let noteLeading: CGFloat = 30
  public static let noteTrailing: CGFloat = 18
  /// The same for a note that can be waved away. It is as much as before a note, and the cross stands in it, so that it
  /// never lies on words.
  static let noteCrossRoom: CGFloat = 30
  /// From the edge of the margin to the middle of every cross in it, and of the sign in its head.
  static let noteCross: CGFloat = 16
  public static let noteSpacing: CGFloat = 8

  public static let tray: CGFloat = 50
  public static let trayBottom: CGFloat = 22
  public static let trayStripSpacing: CGFloat = 8
  /// Between what can be pressed and the edge of what it lies on.
  static let trayPadding: CGFloat = 5
  static let cardPadding: CGFloat = 8
  static let panelPadding: CGFloat = 9

  /// The smallest a thing to press may be, and the space that answers to it.
  public static let press: CGFloat = 28
  public static let hit: CGFloat = 32

  public static let focusWidth: CGFloat = 2
  public static let focusDistance: CGFloat = 3
}

/// What lies around something else bends around it: its corner is the one inside and the distance between them.
public enum Corner {
  public static let small: CGFloat = 6
  public static let large: CGFloat = 8
  public static let tool: CGFloat = 10
  public static let tray = tool + Measure.trayPadding
  /// The options over the tray.
  static let strip = large + Measure.trayPadding
  /// What hangs from the bar.
  static let card = large + Measure.cardPadding
  /// What takes the place of the tray for a while.
  static let panel = large + Measure.panelPadding
  public static let sheet: CGFloat = 18
  public static let margin: CGFloat = 16
}

extension Shape where Self == RoundedRectangle {
  /// The only way a corner is drawn here. It bends continuously, and what follows it has to bend the same way.
  public static func rounded(_ corner: CGFloat) -> RoundedRectangle {
    RoundedRectangle(cornerRadius: corner, style: .continuous)
  }
}

extension Shape where Self == UnevenRoundedRectangle {
  /// The same for a sheet that lies against something at its left.
  static func roundedAtRight(_ corner: CGFloat) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(bottomTrailingRadius: corner, topTrailingRadius: corner, style: .continuous)
  }
}
