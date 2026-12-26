import AppKit
import SwiftUI

/// How large everything in the toolbar is in a window. Whoever lays out the window asks the same as the toolbar itself, so
/// that the paper begins right under it. It depends on the window and the size of text alone, and never on the tool in
/// hand, or the paper would jump.
@MainActor
public struct ToolbarMeasure: Equatable {
  /// Whether the options have a row of their own under the tools, because both don't fit beside each other.
  public let hasOwnRow: Bool
  public let height: CGFloat
  /// Those that are in sight, group by group. If there isn't room for all, the last one of them opens the list.
  let groups: [[ToolbarPlace]]
  /// Those in the list.
  let further: [ToolbarPlace]

  /// Names stay whole in every window. If room is short they give up the space beside them first. Then the ones at the end
  /// go into the list, one by one, and only if not even that is enough are all of them written smaller.
  let textScale: CGFloat
  let optionScale: CGFloat
  let fontSize: CGFloat
  let icon: CGFloat
  let tileHeight: CGFloat
  /// On both sides of a name, and of the thin line between two groups.
  let padding: CGFloat
  let leastTile: CGFloat
  /// The one that opens the list is as wide as the longest name that it can have, so that nothing moves when it has it.
  let furtherTile: CGFloat
  let groupSpace: CGFloat
  let side: CGFloat
  let optionHeight: CGFloat

  static let top: CGFloat = 2
  private static let foot: CGFloat = 8
  private static let footOverOptions: CGFloat = 6
  static let dividerSpace: CGFloat = 16

  public init(window: CGSize, textScale wanted: CGFloat = 1) {
    let isLarge = Measure.isLarge(window)
    let size: CGFloat = isLarge ? 12.5 : 11.5
    side = window.width < 1100 ? 10 : 14
    let room = window.width - 2 * side

    // From the comfortable sizes to the smallest, the first that fits.
    var (scale, tightness, inSight) = (wanted, CGFloat(0), ToolbarPlace.lastGroup.count)
    func tile(_ tightness: CGFloat) -> (least: CGFloat, padding: CGFloat, group: CGFloat) {
      ((isLarge ? 76 : 56) - 18 * tightness, 7 - 5 * tightness, 9 - 5 * tightness)
    }
    func last(_ scale: CGFloat, _ tightness: CGFloat) -> CGFloat {
      let names = [Words.current.tools.more] + ToolbarPlace.lastGroup.dropFirst(inSight).map(\.name)
      return (names.map { Self.width(of: $0, size: size * scale) }.max() ?? 0) + 2 * tile(tightness).padding
    }
    func width(_ scale: CGFloat, _ tightness: CGFloat) -> CGFloat {
      let (least, padding, group) = tile(tightness)
      let groups = Self.groups(inSight)
      let tiles = groups.joined().map { place in
        place == .further
          ? last(scale, tightness) : max(Self.width(of: place.name, size: size * scale) + 2 * padding, least)
      }
      return tiles.reduce(0, +) + CGFloat(tiles.count - groups.count) + CGFloat(groups.count - 1) * (2 * group + 1)
    }
    while width(scale, tightness) > room, tightness < 1 || inSight > 0 || scale > 0.7 {
      if tightness < 1 {
        tightness = min(tightness + 0.1, 1)
      } else if inSight > 0 {
        (inSight, tightness) = (inSight - 1, 0)
      } else {
        scale -= 0.02
      }
    }
    groups = Self.groups(inSight)
    further = Array(ToolbarPlace.lastGroup.dropFirst(inSight))
    (leastTile, padding, groupSpace) = tile(tightness)
    furtherTile = last(scale, tightness)
    textScale = scale
    fontSize = size * scale
    let theme = Theme(textScale: scale)
    let sign: CGFloat = isLarge ? 24 : 21
    icon = theme.icon(sign)
    tileHeight = ((isLarge ? 66 : 54) + icon - sign + 14 * (scale - 1)).rounded()

    let beside = room - width(scale, tightness) - 2 * Self.dividerSpace - 1
    hasOwnRow = ToolOptionsRow.widest(scale: wanted) > beside
    // In a row of their own they get smaller before anything would be cut off.
    var options = wanted
    while hasOwnRow, ToolOptionsRow.widest(scale: options) > room, options > 0.7 { options -= 0.05 }
    optionScale = options
    optionHeight = hasOwnRow ? (40 + 14 * (options - 1)).rounded() : 0
    height = Self.top + tileHeight + (hasOwnRow ? Self.footOverOptions + optionHeight : Self.foot)
  }

  /// - Parameter inSight: How many of the last group there is room for.
  private static func groups(_ inSight: Int) -> [[ToolbarPlace]] {
    let all = ToolbarPlace.groups
    guard inSight < ToolbarPlace.lastGroup.count else { return all }
    return all.dropLast() + [ToolbarPlace.lastGroup.prefix(inSight) + [.further]]
  }

  /// Of the row with the tools.
  var toolRow: CGFloat { height - optionHeight }

  private static var widths: [String: CGFloat] = [:]

  /// As wide as it is when the tool is chosen, so that nothing moves then.
  private static func width(of name: String, size: CGFloat) -> CGFloat {
    let key = "\(size) \(name)"
    if let known = widths[key] { return known }
    let font = SystemFont.nsFont(size: size, weight: 600)
    let width = ceil((name as NSString).size(withAttributes: [.font: font]).width)
    widths[key] = width
    return width
  }
}
