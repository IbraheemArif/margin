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

  /// The margin in a usual window. How wide it is in this one says `DeskLayout`, and the views are told.
  public static let margin: CGFloat = 296
  public static func margin(in window: CGSize) -> CGFloat { margin(isLarge: isLarge(window)) }
  static func margin(isLarge: Bool) -> CGFloat { isLarge ? 400 : margin }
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

  /// The least height of a message.
  static let message: CGFloat = 50
  /// Between what can be pressed and the edge of what it lies on.
  static let messagePadding: CGFloat = 5
  static let cardPadding: CGFloat = 8
  static let signPadding: CGFloat = 2

  /// The smallest a thing to press may be, and the space that answers to it.
  public static let press: CGFloat = 28
  public static let hit: CGFloat = 32

  public static let focusWidth: CGFloat = 2
  public static let focusDistance: CGFloat = 3
}

/// How large the place of the pages is, and everything in it. What lays it out, draws it, makes the pictures and carries
/// pages has the sizes from here.
public struct PagesSize: Equatable, Sendable {
  public static let usual = PagesSize(
    strip: 132, thumb: 92, sign: 28, signIcon: 16, add: 36, words: 11.5, footIcon: 18, footButton: 48)
  public static let large = PagesSize(
    strip: 212, thumb: 150, sign: 34, signIcon: 19, add: 42, words: 12.5, footIcon: 21, footButton: 58)

  public static func fitting(_ window: CGSize) -> PagesSize { Measure.isLarge(window) ? large : usual }

  public let strip: CGFloat
  public let thumb: CGFloat
  /// The signs over the foot of a page.
  let sign: CGFloat
  let signIcon: CGFloat
  let add: CGFloat
  /// Of the names under the signs at the foot, and of what is said where pages lie that are left out.
  let words: CGFloat
  let footIcon: CGFloat
  let footButton: CGFloat

  public static let head: CGFloat = 44
  /// From there to the first page.
  static let top: CGFloat = 8
  static let spacing: CGFloat = 14
  /// Between a page and its number.
  static let overNumber: CGFloat = 7
}

/// What lies around something else bends around it: its corner is the one inside and the distance between them.
public enum Corner {
  public static let small: CGFloat = 6
  public static let large: CGFloat = 8
  public static let tool: CGFloat = 10
  static let message = tool + Measure.messagePadding
  /// What hangs from the bar.
  static let card = large + Measure.cardPadding
  /// The small plate of signs over a page.
  static let signs = small + Measure.signPadding
  /// Where the pages lie that are left out.
  static let staying: CGFloat = 12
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

  /// And for one with something at its right.
  static func roundedAtLeft(_ corner: CGFloat) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(topLeadingRadius: corner, bottomLeadingRadius: corner, style: .continuous)
  }
}
