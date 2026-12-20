import SwiftUI

/// What a control looks like while something happens to it.
package struct ControlPose: OptionSet, Sendable {
  package let rawValue: Int
  package init(rawValue: Int) { self.rawValue = rawValue }

  package static let hovered = ControlPose(rawValue: 1)
  package static let pressed = ControlPose(rawValue: 2)
  package static let focused = ControlPose(rawValue: 4)
}

private struct ControlPoseKey: EnvironmentKey {
  static let defaultValue = ControlPose()
}

extension EnvironmentValues {
  /// Holds a control in a state, so the gallery can show it.
  package var controlPose: ControlPose {
    get { self[ControlPoseKey.self] }
    set { self[ControlPoseKey.self] = newValue }
  }
}

/// Where a control stands, which decides the colour of its focus ring.
public enum Ground: Sendable {
  case green, paper
  /// The margin.
  case warm

  /// Sage can't be seen on paper or on the margin, so there the ring takes the green of the line under a blank.
  var focus: Tint { self == .green ? Palette.sage : Palette.find }
}

/// Two points wide and three away, as on every control.
struct FocusRing<Outline: InsettableShape>: ViewModifier {
  let isShown: Bool
  let outline: Outline
  let ground: Ground
  @Themed private var theme

  func body(content: Content) -> some View {
    content.overlay {
      outline
        .inset(by: -(Measure.focusDistance + Measure.focusWidth))
        .strokeBorder(ground.focus.color, lineWidth: Measure.focusWidth)
        .opacity(isShown ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}

extension View {
  func focusRing(_ isShown: Bool, corner: CGFloat, on ground: Ground) -> some View {
    // The ring's corner runs parallel to the corner inside it.
    focusRing(isShown, round: ParallelRectangle(corner: corner), on: ground)
  }

  /// For what isn't a rounded rectangle. Round things have a round ring.
  func focusRing(_ isShown: Bool, round outline: some InsettableShape, on ground: Ground) -> some View {
    modifier(FocusRing(isShown: isShown, outline: outline, ground: ground))
  }

  /// Gives a small control at least 32 points that answer to a click.
  func hitArea(_ size: CGSize) -> some View {
    contentShape(
      Rectangle().inset(by: min(0, (min(size.width, size.height) - Measure.hit) / 2)))
  }
}

/// A rounded rectangle whose corners grow with its distance from the one it follows.
struct ParallelRectangle: InsettableShape {
  var corner: CGFloat
  var insetAmount: CGFloat = 0

  func path(in rect: CGRect) -> Path {
    RoundedRectangle.rounded(max(0, corner - insetAmount))
      .path(in: rect.insetBy(dx: insetAmount, dy: insetAmount))
  }

  func inset(by amount: CGFloat) -> ParallelRectangle {
    ParallelRectangle(corner: corner, insetAmount: insetAmount + amount)
  }
}
