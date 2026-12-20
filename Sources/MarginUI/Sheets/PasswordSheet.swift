import SwiftUI

/// Asks for the password of a locked PDF, inside the window.
public struct PasswordSheet: View {
  public static let width: CGFloat = 400

  private let name: String
  private let isWrong: Bool
  private let isOpening: Bool
  private let onOpen: (String) -> Void
  private let onCancel: () -> Void

  @Themed private var theme
  @State private var password = ""
  /// It takes longer than anyone would notice, so that it should be said.
  @State private var isLate = false
  @FocusState private var hasFocus: Bool

  /// - Parameters:
  ///   - name: Of the document.
  ///   - isWrong: The password typed before doesn't open it.
  ///   - isOpening: The file is being read with the password.
  public init(
    name: String, isWrong: Bool, isOpening: Bool = false, onOpen: @escaping (String) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.name = name
    self.isWrong = isWrong
    self.isOpening = isOpening
    self.onOpen = onOpen
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.password
    VStack(alignment: .leading, spacing: 22) {
      SheetHeading(title: words.title, detail: isWrong ? words.wrong : words.explanation)
      VStack(alignment: .leading, spacing: 5) {
        SecureField("", text: $password)
          .textFieldStyle(.plain)
          .font(.system(size: 14.5 * theme.textScale, weight: .medium))
          .foregroundStyle(Palette.pen.color)
          .tint(Palette.find.color)
          .focused($hasFocus)
          .onSubmit(open)
          .accessibilityLabel("\(words.field), \(name)")
          .padding(.horizontal, 4)
          .frame(height: theme.line(28))
          .overlay(alignment: .bottom) {
            (hasFocus ? Palette.find : theme.signatureLine).color.frame(height: hasFocus ? 2 : 1)
          }
        Text(isLate ? Words.current.empty.opening(name) : name)
          .font(theme.font(.second))
          .foregroundStyle(theme.paperSoft.color)
          .lineLimit(1)
          .truncationMode(.middle)
          .padding(.leading, 4)
          .accessibilityHidden(true)
      }
      HStack(spacing: 8) {
        Spacer()
        MarginButton(Words.current.general.cancel, kind: .outlineOnPaper, key: .cancel, action: onCancel)
        MarginButton(words.open, kind: .deep, key: .main, action: open)
          .disabled(password.isEmpty || isOpening)
      }
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: Self.width)
    .accessibilityAction(.escape, onCancel)
    .accessibilityLabel(words.title)
    .onAppear { hasFocus = true }
    .task(id: isOpening) {
      if isOpening { try? await Task.sleep(for: .milliseconds(400)) }
      if !Task.isCancelled { isLate = isOpening }
    }
    .onChange(of: isWrong) { if isWrong { password = "" } }
  }

  private func open() {
    if !password.isEmpty, !isOpening { onOpen(password) }
  }
}
