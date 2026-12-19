import SwiftUI

/// Asks for the number of a page.
public struct GoToPageSheet: View {
  public static let width: CGFloat = 320

  private let count: Int
  private let onGo: (Int) -> Void
  private let onCancel: () -> Void

  @Themed private var theme
  @State private var text: String
  @FocusState private var hasFocus: Bool

  /// - Parameters:
  ///   - current: The page that is open, counted from 1.
  ///   - onGo: Called with a page there is.
  public init(current: Int, count: Int, onGo: @escaping (Int) -> Void, onCancel: @escaping () -> Void) {
    self.count = count
    self.onGo = onGo
    self.onCancel = onCancel
    _text = State(initialValue: String(current))
  }

  public var body: some View {
    let words = Words.current.goToPage
    VStack(alignment: .leading, spacing: 20) {
      SheetHeading(title: words.title, detail: words.explanation(count))
      HStack(alignment: .bottom, spacing: 16) {
        TextField("", text: $text)
          .textFieldStyle(.plain)
          .font(.system(size: 14.5 * theme.textScale, weight: .medium).monospacedDigit())
          .foregroundStyle(Palette.pen.color)
          .tint(Palette.find.color)
          .focused($hasFocus)
          .onSubmit(go)
          .accessibilityLabel(words.field)
          .accessibilityHint(words.explanation(count))
          .padding(.horizontal, 4)
          .frame(height: theme.line(28))
          .overlay(alignment: .bottom) {
            (hasFocus ? Palette.find : theme.signatureLine).color.frame(height: hasFocus ? 2 : 1)
          }
        HStack(spacing: 8) {
          MarginButton(Words.current.general.cancel, kind: .outlineOnPaper, key: .cancel, action: onCancel)
          MarginButton(words.go, kind: .deep, key: .main, action: go)
            .disabled(page == nil)
        }
        .fixedSize()
      }
    }
    .padding(EdgeInsets(top: 24, leading: 28, bottom: 22, trailing: 28))
    .sheetCard(width: Self.width)
    .accessibilityAction(.escape, onCancel)
    .accessibilityLabel(words.title)
    .onAppear { hasFocus = true }
  }

  private var page: Int? {
    Int(text.trimmingCharacters(in: .whitespaces)).flatMap { (1...max(count, 1)).contains($0) ? $0 : nil }
  }

  private func go() {
    if let page { onGo(page) }
  }
}
