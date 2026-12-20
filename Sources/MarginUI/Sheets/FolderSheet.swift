import SwiftUI

/// Asks once where finished PDFs go. It lies over the last look, which waits for the answer.
public struct FolderSheet: View {
  private let onUse: () -> Void
  private let onEachTime: () -> Void
  private let onClose: () -> Void
  @Themed private var theme

  /// - Parameters:
  ///   - onUse: Make the folder, which the person does in a window of the Mac.
  ///   - onEachTime: There is to be none, and nobody asks again.
  ///   - onClose: Not now. It is asked the next time.
  public init(onUse: @escaping () -> Void, onEachTime: @escaping () -> Void, onClose: @escaping () -> Void) {
    self.onUse = onUse
    self.onEachTime = onEachTime
    self.onClose = onClose
  }

  public var body: some View {
    let words = Words.current.finished
    VStack(alignment: .leading, spacing: 22) {
      SheetHeading(title: words.question, detail: words.explanation)
      HStack(spacing: 8) {
        Spacer()
        MarginButton(words.eachTime, kind: .outlineOnPaper, action: onEachTime)
        MarginButton(words.useFolder, kind: .deep, key: .main, action: onUse)
      }
    }
    .padding(EdgeInsets(top: 26, leading: 28, bottom: 20, trailing: 28))
    .sheetCard(width: 440 * theme.textScale)
    .closes(onClose)
    .accessibilityLabel(words.question)
  }
}
