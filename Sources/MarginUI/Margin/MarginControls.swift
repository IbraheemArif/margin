import SwiftUI

// What can be pressed on the margin and has no frame of its own.

/// A word that does something.
struct MarginLinkStyle: ButtonStyle {
  /// Under the pointer it gets a ground to lie on, and so it needs some room round itself.
  var padding: CGFloat = 0
  /// How many it may take.
  var lines = 1
  var reach = Reach()

  /// How far beside and under the word a press still means it, where nothing else can be meant.
  struct Reach {
    var trailing: CGFloat = 0
    /// Up to the end of its row.
    var isRest = false
    var below: CGFloat = 0
  }

  func makeBody(configuration: Configuration) -> some View {
    MarginLinkFace(
      label: configuration.label, isPressed: configuration.isPressed, padding: padding, lines: lines, reach: reach)
  }
}

private struct MarginLinkFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let padding: CGFloat
  let lines: Int
  let reach: MarginLinkStyle.Reach
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @State private var isHovered = false

  var body: some View {
    label
      .font(theme.font(.button))
      .foregroundStyle((isHovered || isPressed ? theme.margin.text : theme.margin.link).color)
      .lineLimit(lines)
      .padding(.horizontal, padding)
      .frame(minHeight: theme.grown(MarginButton.Size.small.height))
      .fixedSize(horizontal: false, vertical: true)
      .background {
        if padding > 0 {
          RoundedRectangle.rounded(Corner.small)
            .fill(theme.wash(isPressed ? theme.margin.pressed : theme.margin.hovered, on: Palette.margin))
            .opacity(isHovered || isPressed ? 1 : 0)
            .padding(.vertical, 3)
        }
      }
      .focusRing(isFocused, corner: Corner.small, on: .warm)
      .padding(EdgeInsets(top: 0, leading: 0, bottom: reach.below, trailing: reach.trailing))
      .frame(maxWidth: reach.isRest ? .infinity : nil, alignment: .leading)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
  }
}

/// Words that are pressed as a whole: they go darker at once, and have the ring of the keyboard round them.
struct MarginPlainStyle: ButtonStyle {
  let corner: CGFloat

  func makeBody(configuration: Configuration) -> some View {
    MarginPlainFace(label: configuration.label, isPressed: configuration.isPressed, corner: corner)
  }
}

private struct MarginPlainFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let corner: CGFloat
  @Environment(\.isFocused) private var isFocused
  @Themed private var theme

  var body: some View {
    label
      .opacity(isPressed ? 0.7 : 1)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
      .focusRing(isFocused, corner: corner, on: .warm)
  }
}

/// The ground of one line on the margin: the thin line under it, and the light on it while something happens to it.
struct MarginLine: View {
  var isHovered = false
  /// What is being worked on, or read.
  var isActive = false
  @Themed private var theme

  /// It reaches a little further than its words at the left, and at the right as far as the small cross.
  static let leading: CGFloat = Measure.noteLeading - 8
  static let trailing: CGFloat = 8

  var body: some View {
    ZStack(alignment: .bottom) {
      theme.wash(theme.margin.hovered, on: Palette.margin).opacity(isHovered && !isActive ? 1 : 0)
      theme.wash(theme.margin.chosen, on: Palette.margin).opacity(isActive ? 1 : 0)
      (isActive ? Palette.find : theme.margin.hairline).color.frame(height: 1)
    }
    .padding(.leading, Self.leading)
    .padding(.trailing, Self.trailing)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
