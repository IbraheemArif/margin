import SwiftUI

/// Words that are put on many pages at once, and how.
public struct PageLabels: Equatable, Sendable {
  public enum Kind: Sendable { case numbers, watermark }
  public enum Position: String, CaseIterable, Sendable { case bottomMiddle, bottomRight, bottomLeft, topRight }
  /// *3*, *Page 3* or *3 of 12*.
  public enum Style: String, CaseIterable, Sendable { case plain, page, ofAll }

  public var kind: Kind
  public var position = Position.bottomMiddle
  public var style = Style.plain
  public var word: String

  /// Nothing is put on the pages without a word.
  public var saysSomething: Bool { kind == .numbers || word.contains { !$0.isWhitespace } }

  public init(_ kind: Kind, word: String = "") {
    self.kind = kind
    self.word = word
  }
}

/// Takes the place of the tray while page numbers or a watermark are chosen.
public struct LabelsBar: View {
  @Binding private var labels: PageLabels
  private let pages: Int
  private let onPut: (_ isEverywhere: Bool) -> Void
  private let onCancel: () -> Void
  @Themed private var theme
  @FocusState private var isFocused: Bool

  public init(
    labels: Binding<PageLabels>, pages: Int, onPut: @escaping (_ isEverywhere: Bool) -> Void,
    onCancel: @escaping () -> Void
  ) {
    _labels = labels
    self.pages = pages
    self.onPut = onPut
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.labels
    HStack(spacing: 8) {
      switch labels.kind {
      case .numbers:
        choice(words.position, labels.position, PageLabels.Position.allCases, words.positions) { labels.position = $0 }
        choice(words.style, labels.style, PageLabels.Style.allCases, { words.styles($0, pages) }) { labels.style = $0 }
      case .watermark:
        TextField(words.word, text: $labels.word, prompt: Text(words.word).foregroundStyle(theme.softOnMargin.color))
          .textFieldStyle(.plain)
          .font(theme.font(.body))
          .foregroundStyle(theme.text.color)
          .tint(Palette.sage.color)
          .focused($isFocused)
          .padding(.horizontal, 12)
          .frame(width: 190, height: 32)
          .background(Palette.shade.opacity(0.3).color, in: .rounded(Corner.large))
          .onSubmit { onPut(true) }
          .onExitCommand(perform: onCancel)
          .onAppear { isFocused = true }
      }
      MarginButton(words.all(pages), kind: .cream) { onPut(true) }.disabled(!labels.saysSomething)
      if labels.kind == .watermark, pages > 1 {
        MarginButton(words.one, kind: .outlineOnGreen) { onPut(false) }.disabled(!labels.saysSomething)
      }
      MarginButton(Words.current.margin.cancel, kind: .outlineOnGreen, action: onCancel)
    }
    .padding(Measure.panelPadding)
    .background { TrayPlate(corner: Corner.panel) }
    .answersToPointer()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(labels.kind == .numbers ? words.numbers : words.watermark)
  }

  private func choice<Value: Hashable>(
    _ name: String, _ chosen: Value, _ all: [Value], _ title: @escaping (Value) -> String,
    _ choose: @escaping (Value) -> Void
  ) -> some View {
    ListButton(name: name, title: title(chosen)) {
      all.map { value in .choice(title(value), isOn: value == chosen) { choose(value) } }
    }
  }
}

/// Shows what is chosen, and opens the list of all.
private struct ListButton: View {
  let name: String
  let title: String
  let items: () -> [MenuAnchor.Item]
  @State private var menu = MenuAnchor()
  @Themed private var theme

  var body: some View {
    QuietButton(name: name, size: CGSize(width: 60, height: 32), corner: Corner.large) {
      menu.show(items())
    } label: {
      HStack(spacing: 6) {
        Text(title).font(theme.font(.tool))
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
      }
      .foregroundStyle(theme.toolText.color)
      .padding(.horizontal, 10)
    }
    .fixedSize()
    .accessibilityValue(title)
    .background { MenuAnchorView(anchor: menu) }
  }
}
