import SwiftUI

extension View {
  /// Turns a view into one of our own sheets of paper.
  func sheetCard(width: CGFloat) -> some View {
    modifier(SheetCard(width: width))
  }

  /// Closes a sheet with Escape, and with VoiceOver's own gesture for leaving.
  func closes(_ close: @escaping () -> Void) -> some View {
    background {
      Button("", action: close)
        .keyboardShortcut(.cancelAction)
        .opacity(0)
        .accessibilityHidden(true)
    }
    .accessibilityAction(.escape, close)
  }
}

private struct SheetCard: ViewModifier {
  let width: CGFloat
  @Themed private var theme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Corner.sheet, style: .circular)
    content
      .frame(width: width)
      .background(Palette.paper.color)
      .clipShape(shape)
      .overlay {
        // Drawn outside, where it separates the sheet from a page that is just as bright.
        ParallelRectangle(corner: Corner.sheet, insetAmount: -1)
          .strokeBorder(Palette.shade.opacity(theme.increasesContrast ? 0.7 : 0.2).color, lineWidth: 1)
          .allowsHitTesting(false)
      }
      .casting(CastShadow.slip, from: shape)
      .environment(\.colorScheme, .light)
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isModal)
  }
}

/// The serif line and the soft line that begin every sheet.
struct SheetHeading: View {
  let title: String
  let detail: String
  var type: DisplayType = .sheet
  var spacing: CGFloat = 6
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: spacing) {
      DisplayLine(title, type: type)
        .foregroundStyle(Palette.ink.color)
        .accessibilityAddTraits(.isHeader)
      Text(detail)
        .font(.system(size: (type == .slip ? 13 : 13.5) * theme.textScale).monospacedDigit())
        .foregroundStyle(theme.paperSoft.color)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
