import SwiftUI

/// What a key means among small pages, in the strip and where all of them are seen at a glance.
public enum PageKey: Equatable, Sendable {
  /// Command-A.
  case all
  /// So many pages further, or back.
  case go(Int)
  /// The same, choosing them on the way.
  case extend(Int)
  /// The chosen pages go to another place.
  case move(Int)

  /// - Parameter columns: How many pages lie side by side. In the strip they only lie under each other, and the keys for
  ///   left and right aren't for it.
  public init?(_ press: KeyPress, count: Int, columns: Int? = nil) {
    if press.modifiers.contains(.command) {
      guard press.characters == "a" else { return nil }
      self = .all
      return
    }
    let step: Int
    switch press.key {
    case .upArrow: step = -(columns ?? 1)
    case .downArrow: step = columns ?? 1
    case .leftArrow where columns != nil: step = -1
    case .rightArrow where columns != nil: step = 1
    case .home: step = -count
    case .end: step = count
    default: return nil
    }
    self =
      press.modifiers.contains(.option) ? .move(step) : press.modifiers.contains(.shift) ? .extend(step) : .go(step)
  }
}

extension View {
  /// A page at a glance: chosen ones lie on a ground, as in the strip, and the one that the keys are at has the ring of
  /// everything that the keys can reach. The page in view has its own frame, round the paper.
  public func pageCell(isChosen: Bool, hasFocus: Bool) -> some View {
    modifier(PageCell(isChosen: isChosen, hasFocus: hasFocus))
  }
}

private struct PageCell: ViewModifier {
  let isChosen: Bool
  let hasFocus: Bool
  @Themed private var theme

  func body(content: Content) -> some View {
    content.background {
      RoundedRectangle(cornerRadius: Corner.large, style: .continuous)
        .fill(theme.wash(Palette.sage, 0.2, on: Palette.desk))
        .opacity(isChosen ? 1 : 0)
        .focusRing(hasFocus, corner: Corner.large, on: .green)
        .padding(-8)
        .animation(theme.animation(.hover), value: isChosen)
    }
  }
}
