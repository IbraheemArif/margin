import SwiftUI

/// One of several on paper: a round mark and what it means, one under the other.
struct RadioRows<Value: Hashable, Beside: View, Under: View>: View {
  struct Row: Identifiable {
    let value: Value
    let title: String
    var id: Value { value }
  }

  /// What is asked, for VoiceOver.
  let name: String
  let rows: [Row]
  /// Nil if nobody has chosen yet.
  let chosen: Value?
  let onChoose: (Value) -> Void
  /// What belongs to one of them, at its right.
  @ViewBuilder let beside: (Value) -> Beside
  /// What is said about one of them, under its words.
  @ViewBuilder let under: (Value) -> Under

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(rows) { row in
        HStack(alignment: .top, spacing: 8) {
          VStack(alignment: .leading, spacing: 0) {
            RadioRow(title: row.title, isOn: row.value == chosen) { onChoose(row.value) }
            under(row.value).padding(.leading, RadioMark.toWords)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          beside(row.value)
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(name)
  }
}

extension RadioRows where Beside == EmptyView, Under == EmptyView {
  init(name: String, rows: [Row], chosen: Value?, onChoose: @escaping (Value) -> Void) {
    self.init(
      name: name, rows: rows, chosen: chosen, onChoose: onChoose, beside: { _ in EmptyView() },
      under: { _ in EmptyView() })
  }
}

private enum RadioMark {
  static let size: CGFloat = 16
  static let gap: CGFloat = 9
  static let toWords = size + gap
}

private struct RadioRow: View {
  let title: String
  let isOn: Bool
  let action: () -> Void

  var body: some View {
    Button(title, action: action)
      .buttonStyle(RadioStyle(isOn: isOn))
      .focusEffectDisabled()
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct RadioStyle: ButtonStyle {
  let isOn: Bool

  func makeBody(configuration: Configuration) -> some View {
    RadioFace(label: configuration.label, isPressed: configuration.isPressed, isOn: isOn)
  }
}

private struct RadioFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let isOn: Bool
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @State private var isHovered = false

  var body: some View {
    HStack(spacing: RadioMark.gap) {
      ZStack {
        Circle().fill((isOn ? Palette.deep : Tint.white).color)
        Circle().strokeBorder((isOn ? Palette.deep : theme.paperOutline).color, lineWidth: 1.5)
        if isOn { Circle().fill(Palette.cream.color).frame(width: 6, height: 6) }
      }
      .frame(width: RadioMark.size, height: RadioMark.size)
      label
        .font(theme.font(.body))
        .foregroundStyle(Palette.ink.color)
        .lineLimit(1)
    }
    .padding(.horizontal, 6)
    .frame(minHeight: theme.grown(Measure.press))
    .background {
      RoundedRectangle.rounded(Corner.small)
        .fill(theme.wash(Palette.deep, isPressed ? 0.1 : 0.06, on: Palette.paper))
        .opacity(isHovered || isPressed ? 1 : 0)
    }
    .focusRing(isFocused, corner: Corner.small, on: .paper)
    .contentShape(Rectangle())
    // The mark is level with the words of the headings, and its ground reaches a little beyond them.
    .padding(.leading, -6)
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isOn)
  }
}
