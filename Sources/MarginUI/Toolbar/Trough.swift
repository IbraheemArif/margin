import SwiftUI

// How something is chosen on green. One of several lies in a trough with the others, and the chosen one on the plate that
// the tool in hand lies on. What is on or off has a tick before its name. Neither changes its size when it is pressed.

/// Holds everything that one of is chosen.
struct Trough<Content: View>: View {
  let name: String
  var ground = Palette.bar
  @ViewBuilder let content: Content
  @Themed private var theme

  /// Between what is chosen and the edge of what it lies in.
  static var padding: CGFloat { 2 }

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.small + Self.padding)
    HStack(spacing: 2) { content }
      .padding(Self.padding)
      .background {
        shape.fill(theme.wash(Palette.shade, 0.34, on: ground))
          .overlay { shape.strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.4 : 0.1).color, lineWidth: 1) }
          .accessibilityHidden(true)
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(name)
  }
}

/// The plate under what is chosen or in hand.
struct ChosenPlate: View {
  let corner: CGFloat
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(corner)
    shape.fill(
      LinearGradient(colors: [Palette.plate.color, Palette.plateFoot.color], startPoint: .top, endPoint: .bottom)
    )
    .overlay { TopLight(corner: corner).fill(Tint.white.opacity(0.16).color) }
    .overlay {
      if theme.increasesContrast { shape.strokeBorder(Palette.line.opacity(0.6).color, lineWidth: 1) }
    }
    .casting([CastShadow(y: 1, blur: 4, strength: 0.5)], from: shape)
  }
}

/// One of those in a trough.
struct TroughButton<Label: View>: View {
  let name: String
  var help: String?
  let isOn: Bool
  let action: () -> Void
  @ViewBuilder let label: Label

  var body: some View {
    Button(action: action) { label }
      .buttonStyle(TroughButtonStyle(isOn: isOn))
      .focusEffectDisabled()
      .help(help ?? name)
      // VoiceOver would otherwise say the name twice.
      .accessibilityHint(help ?? "")
      .accessibilityLabel(name)
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct TroughButtonStyle: ButtonStyle {
  let isOn: Bool

  func makeBody(configuration: Configuration) -> some View {
    TroughButtonFace(label: configuration.label, isOn: isOn, isPressed: configuration.isPressed)
  }
}

private struct TroughButtonFace<Label: View>: View {
  let label: Label
  let isOn: Bool
  let isPressed: Bool
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let hovered = isHovered || pose.contains(.hovered)
    let pressed = isPressed || pose.contains(.pressed)
    let shape = RoundedRectangle.rounded(Corner.small)
    let ground = isOn ? Palette.plate : Palette.bar
    label
      .foregroundStyle((isOn ? Tint.white : hovered ? theme.text : theme.toolText).color)
      .frame(minWidth: 34)
      .frame(height: theme.grown(Measure.press))
      .background {
        if isOn { ChosenPlate(corner: Corner.small) }
        shape.fill(theme.wash(Palette.line, 0.09, on: ground))
          .opacity(hovered && !pressed ? 1 : 0)
          .animation(theme.animation(.hover), value: hovered)
        if pressed { shape.fill(theme.wash(Palette.shade, 0.3, on: ground)) }
      }
      .focusRing(isFocused || pose.contains(.focused), corner: Corner.small, on: .green)
      .contentShape(Rectangle().inset(by: -2))
      .onHover { isHovered = $0 }
  }
}

/// Something that is on or off. The tick has its place all the time, so that nothing moves when it comes.
struct TickButton<Label: View>: View {
  let name: String
  var help: String?
  let isOn: Bool
  /// It shows a sign instead of its name, and the tick comes nearer to that.
  var isSign = false
  let action: () -> Void
  @ViewBuilder let label: Label
  @Themed private var theme

  var body: some View {
    QuietButton(name: name, help: help, size: CGSize(width: 34, height: 32), corner: Corner.large, action: action) {
      HStack(spacing: isSign ? 2 : 5) {
        Icon(.done, size: theme.icon(13), weight: 2.4)
          .foregroundStyle(Palette.sage.color)
          .opacity(isOn ? 1 : 0)
        label.foregroundStyle((isOn ? theme.text : theme.toolText).color)
      }
      .padding(.leading, isSign ? 3 : 8)
      .padding(.trailing, isSign ? 7 : 10)
    }
    .fixedSize()
    .accessibilityAddTraits(.isToggle)
    .accessibilityValue(isOn ? Words.current.general.on : Words.current.general.off)
  }
}
