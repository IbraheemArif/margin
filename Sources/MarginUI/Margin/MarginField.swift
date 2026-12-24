import SwiftUI

/// One line to type in, on the margin and on what looks like it.
struct MarginField: View {
  let name: String
  @Binding var text: String
  /// What stands there while nothing is typed.
  var hint = ""
  /// What always follows and can't be changed, such as *.pdf*.
  var ending = ""
  let onSubmit: () -> Void
  let onEscape: () -> Void
  @Themed private var theme
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 2) {
      TextField(name, text: $text, prompt: Text(hint).foregroundStyle(theme.margin.hint.color))
        .textFieldStyle(.plain)
        .font(theme.font(.body))
        .foregroundStyle(theme.margin.text.color)
        .tint(Palette.find.color)
        .focused($isFocused)
        .onExitCommand(perform: onEscape)
        .onSubmit(onSubmit)
      if !ending.isEmpty {
        Text(ending)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.soft.color)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 8)
    .frame(height: theme.grown(28))
    .background { MarginFieldGround(isFocused: isFocused) }
    .contentShape(Rectangle())
    .onTapGesture { isFocused = true }
  }
}

struct MarginFieldGround: View {
  let isFocused: Bool
  @Themed private var theme

  var body: some View {
    RoundedRectangle.rounded(Corner.small).fill(Palette.paper.opacity(0.55).color)
      .overlay {
        RoundedRectangle.rounded(Corner.small)
          .strokeBorder((isFocused ? Palette.find : theme.margin.outline).color, lineWidth: isFocused ? 1.5 : 1)
      }
  }
}
