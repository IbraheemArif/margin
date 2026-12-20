import SwiftUI

/// A button that shows no ground until the pointer is on it: icons in the bar, small arrows, crosses.
struct QuietButton<Label: View>: View {
  let name: String
  var help: String?
  var size = CGSize(width: 34, height: 30)
  var corner = Corner.small
  var ground: Ground = .green
  var isOn = false
  /// Whether the keys are at it, where it can't tell by itself: within something that has the keyboard as a whole, such
  /// as the small pages, every button would think that it has it.
  var hasFocus: Bool?
  let action: () -> Void
  @ViewBuilder let label: Label

  var body: some View {
    Button(action: action) { label }
      .buttonStyle(QuietButtonStyle(size: size, corner: corner, ground: ground, isOn: isOn, hasFocus: hasFocus))
      .focusEffectDisabled()
      .help(help ?? name)
      // VoiceOver would otherwise say the name twice.
      .accessibilityHint(help ?? "")
      .accessibilityLabel(name)
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

struct QuietButtonStyle: ButtonStyle {
  let size: CGSize
  let corner: CGFloat
  let ground: Ground
  var isOn = false
  var hasFocus: Bool?

  func makeBody(configuration: Configuration) -> some View {
    QuietButtonFace(
      label: configuration.label, isPressed: configuration.isPressed, size: size, corner: corner, ground: ground,
      isOn: isOn, hasFocus: hasFocus)
  }
}

private struct QuietButtonFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let size: CGSize
  let corner: CGFloat
  let ground: Ground
  let isOn: Bool
  let hasFocus: Bool?

  @Themed private var theme
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let pressed = isPressed || pose.contains(.pressed)
    let hovered = (isHovered || pose.contains(.hovered)) && isEnabled
    let shape = RoundedRectangle.rounded(corner)
    label
      .frame(minWidth: size.width, minHeight: size.height)
      .background {
        shape.fill(plate(hovered: hovered, pressed: pressed))
        if isOn { shape.strokeBorder(Palette.sage.opacity(theme.increasesContrast ? 0.9 : 0.35).color) }
      }
      .opacity(isEnabled ? 1 : 0.4)
      .focusRing(hasFocus ?? isFocused || pose.contains(.focused), corner: corner, on: ground)
      .hitArea(size)
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: hovered)
      .animation(theme.animation(.hover), value: isOn)
      .animation(pressed ? nil : theme.animation(.press), value: pressed)
  }

  private func plate(hovered: Bool, pressed: Bool) -> Color {
    if ground == .warm {
      let wash = pressed ? theme.margin.pressed : theme.margin.hovered
      return pressed || hovered ? theme.wash(wash, on: Palette.margin) : Palette.paper.opacity(0).color
    }
    let under = ground == .green ? Palette.raised : Palette.paper
    let light = ground == .green ? Palette.line : Palette.deep
    if pressed { return theme.wash(Palette.shade, ground == .green ? 0.22 : 0.1, on: under) }
    if isOn { return theme.wash(Palette.sage, hovered ? 0.25 : 0.2, on: under) }
    return hovered ? theme.wash(light, ground == .green ? 0.1 : 0.06, on: under) : light.opacity(0).color
  }
}
