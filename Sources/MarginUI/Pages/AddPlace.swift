import SwiftUI

/// The place under the last page, where more are added.
struct AddPlace: View {
  static let height: CGFloat = 44

  let onBlank: () -> Void
  let onFiles: () -> Void
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let words = Words.current.pages
    Menu {
      Button(words.blank, action: onBlank)
      Button(words.fromFile, action: onFiles)
    } label: {
      Image(systemName: "plus")
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle((isHovered ? theme.text : theme.softOnMargin).color)
        .frame(width: Measure.thumb, height: Self.height)
        .background {
          RoundedRectangle(cornerRadius: Corner.small, style: .circular)
            .strokeBorder(theme.softOnMargin.opacity(isHovered ? 0.7 : 0.35).color, style: StrokeStyle(dash: [4, 4]))
        }
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .help(words.add)
    .accessibilityLabel(words.add)
  }
}
