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
        if padding > 0, isHovered || isPressed {
          RoundedRectangle.rounded(Corner.small)
            .fill(theme.wash(isPressed ? theme.margin.pressed : theme.margin.hovered, on: Palette.margin))
            .padding(.vertical, 3)
        }
      }
      .overlay { RingOfTheKeys(isShown: isFocused, corner: Corner.small) }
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
      .overlay { RingOfTheKeys(isShown: isFocused, corner: corner) }
  }
}

/// The ring of the keyboard round something in a note. There are hundreds of notes with a button or two each, and nearly
/// always none of them has it, so it is only there when it is seen.
private struct RingOfTheKeys: View {
  let isShown: Bool
  let corner: CGFloat

  var body: some View { if isShown { Color.clear.focusRing(true, corner: corner, on: .warm) } }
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
    // Of hundreds of notes one is lit at a time. The light of the others isn't there at all, or it would have to go along
    // with each of them.
    ZStack {
      if isActive {
        theme.wash(theme.margin.chosen, on: Palette.margin)
      } else if isHovered {
        theme.wash(theme.margin.hovered, on: Palette.margin)
      }
      (isActive ? Palette.find : theme.margin.hairline).color.frame(height: 1)
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
    .padding(.leading, Self.leading)
    .padding(.trailing, Self.trailing)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}
