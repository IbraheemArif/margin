import SwiftUI

/// Asks before the document goes back to its original, and says what goes. Undo brings it back, so Return may revert.
public struct RevertSheet: View {
  private let question: String
  private let goes: String
  private let onRevert: () -> Void
  private let onCancel: () -> Void
  @Themed private var theme

  /// - Parameter goes: What there is that goes, and nothing about what isn't.
  public init(question: String, goes: String, onRevert: @escaping () -> Void, onCancel: @escaping () -> Void) {
    self.question = question
    self.goes = goes
    self.onRevert = onRevert
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current
    VStack(alignment: .leading, spacing: 22) {
      SheetHeading(title: question, detail: goes)
      HStack(spacing: 8) {
        Spacer()
        MarginButton(words.general.cancel, kind: .outlineOnPaper, key: .cancel, action: onCancel)
        MarginButton(words.reverting.revert, kind: .deep, key: .main, action: onRevert)
      }
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: 440 * theme.textScale)
    .accessibilityAction(.escape, onCancel)
    .accessibilityLabel(question)
  }
}
