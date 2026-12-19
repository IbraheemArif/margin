import SwiftUI

/// Where a view that lies over something else answers to the pointer, measured in the coordinate space `space`.
///
/// The tray, the margin and messages lie over the pages and cover only a part of the room they are given. An AppKit
/// window can't tell which part, so they say it.
public struct PressableAreas: PreferenceKey {
  /// Whoever lays the view over something gives this name to the space it is in.
  public static let space = "PressableAreas"
  public static let defaultValue: [CGRect] = []

  public static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
    value += nextValue()
  }
}

extension View {
  /// Says that clicks in this view's frame are for it, and not for what lies under it.
  package func answersToPointer(leading inset: CGFloat = 0) -> some View {
    background {
      GeometryReader { proxy in
        let frame = proxy.frame(in: .named(PressableAreas.space))
        Color.clear.preference(
          key: PressableAreas.self,
          value: [
            CGRect(x: frame.minX + inset, y: frame.minY, width: frame.width - inset, height: frame.height)
          ])
      }
    }
  }
}
