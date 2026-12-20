import SwiftUI

/// The place under the last page, where more are added.
struct AddPlace: View {
  let size: PagesSize
  let onBlank: () -> Void
  let onFiles: () -> Void
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let words = Words.current.pages
    let shape = RoundedRectangle.rounded(Corner.large)
    Menu {
      Button(words.blank, action: onBlank)
      Button(words.fromFile, action: onFiles)
    } label: {
      HStack(spacing: 6) {
        Icon(.plus, size: 15)
        Text(words.add).font(theme.font(.button))
      }
      .foregroundStyle((isHovered ? theme.text : theme.soft).color)
      .frame(width: size.thumb, height: size.add)
      .background {
        shape.fill(isHovered ? theme.wash(Palette.line, 0.06, on: Palette.desk) : Palette.line.opacity(0).color)
        shape.strokeBorder(
          Palette.line.opacity(theme.increasesContrast ? 0.6 : 0.26).color, style: StrokeStyle(dash: [3.5, 3.5]))
      }
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .help(words.addHelp)
    .accessibilityLabel(words.addHelp)
    .answersToPointer()
  }
}
