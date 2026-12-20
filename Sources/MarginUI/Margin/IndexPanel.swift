import SwiftUI

/// One line of what a document holds: a chapter, a bookmark, or something the person marked.
public struct IndexItem: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    /// Counted from 0.
    case chapter(level: Int)
    case bookmark
    case mark(quote: String?, remark: String?)
    /// Words that were looked for, with what stands beside them.
    case found(before: String, after: String)
  }

  public let id: String
  public var kind: Kind
  public var title: String
  /// Counted from 1.
  public var page: Int
  /// Where the person is reading.
  public var isCurrent: Bool

  public init(id: String, kind: Kind, title: String, page: Int, isCurrent: Bool = false) {
    self.id = id
    self.kind = kind
    self.title = title
    self.page = page
    self.isCurrent = isCurrent
  }
}

public enum IndexTab: CaseIterable, Identifiable, Sendable {
  case contents, marks
  /// Only while someone looks for words.
  case found
  public var id: Self { self }
}

/// What the document holds, in the place of the notes. A press on the head of the margin opens it.
public struct IndexPanel: View {
  @Binding private var tab: IndexTab
  private let contents: [IndexItem]
  private let marks: [IndexItem]
  private let found: [IndexItem]
  private let isBookmarked: Bool
  private let onGo: (IndexItem.ID) -> Void
  private let onBookmark: () -> Void
  private let onCopy: () -> Void
  private let onClose: () -> Void

  @Themed private var theme

  public init(
    tab: Binding<IndexTab>, contents: [IndexItem], marks: [IndexItem], found: [IndexItem] = [], isBookmarked: Bool,
    onGo: @escaping (IndexItem.ID) -> Void, onBookmark: @escaping () -> Void, onCopy: @escaping () -> Void,
    onClose: @escaping () -> Void
  ) {
    _tab = tab
    self.contents = contents
    self.marks = marks
    self.found = found
    self.isBookmarked = isBookmarked
    self.onGo = onGo
    self.onBookmark = onBookmark
    self.onCopy = onCopy
    self.onClose = onClose
  }

  public var body: some View {
    let words = Words.current.index
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: found.isEmpty ? 16 : 13) {
        ForEach(IndexTab.allCases.filter { $0 != .found || !found.isEmpty }) { item in
          let isOn = item == tab
          Button {
            tab = item
          } label: {
            Text(name(of: item))
              .font(theme.font(.name))
              .lineLimit(1)
              .fixedSize()
              .padding(.vertical, 6)
              .overlay(alignment: .bottom) { Palette.sage.color.frame(height: 2).opacity(isOn ? 1 : 0) }
          }
          .buttonStyle(IndexTabStyle(isOn: isOn))
          .focusEffectDisabled()
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
        Spacer()
        NoteCross(name: words.close, action: onClose)
      }
      .padding(.leading, Measure.noteLeading)
      .padding(.top, 12)
      .padding(.bottom, 8)

      let items = tab == .contents ? contents : tab == .marks ? marks : found
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(items) { item in IndexRow(item: item) { onGo(item.id) }.id(item.id) }
            if items.isEmpty {
              Text(tab == .contents ? words.noContents : words.noMarks)
                .font(theme.font(.second))
                .foregroundStyle(theme.softOnMargin.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Measure.noteLeading)
                .padding(.trailing, Measure.noteTrailing)
                .padding(.top, 8)
            }
          }
          .padding(.bottom, 16)
        }
        .scrollIndicators(.automatic)
        .onChange(of: items.first(where: \.isCurrent)?.id) { _, here in if let here { proxy.scrollTo(here) } }
        .onAppear { if let here = items.first(where: \.isCurrent) { proxy.scrollTo(here.id, anchor: .center) } }
      }

      HStack(spacing: 8) {
        if tab == .contents {
          MarginButton(
            isBookmarked ? words.removeBookmark : words.addBookmark, kind: .outlineOnGreen, size: .small,
            action: onBookmark)
        } else if tab == .marks, !marks.isEmpty {
          MarginButton(words.copyAll, kind: .outlineOnGreen, size: .small, action: onCopy)
        }
      }
      .padding(.leading, Measure.noteLeading)
      .padding(.vertical, 12)
    }
    .frame(width: Measure.margin)
    .frame(maxHeight: .infinity, alignment: .top)
    .background { MarginGround(paperTop: nil) }
    .contentShape(Rectangle())
    .onTapGesture {}
    .onExitCommand(perform: onClose)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(name(of: tab))
  }

  private func name(of tab: IndexTab) -> String {
    let words = Words.current.index
    return switch tab {
    case .contents: words.contents
    case .marks: words.marks
    case .found: words.found
    }
  }
}

/// The word of a list, which is lit under the pointer and dark while it is pressed.
private struct IndexTabStyle: ButtonStyle {
  let isOn: Bool

  func makeBody(configuration: Configuration) -> some View {
    IndexTabFace(label: configuration.label, isOn: isOn, isPressed: configuration.isPressed)
  }
}

private struct IndexTabFace<Label: View>: View {
  let label: Label
  let isOn: Bool
  let isPressed: Bool
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @State private var isHovered = false

  var body: some View {
    label
      .foregroundStyle((isOn || isHovered ? theme.text : theme.softOnMargin).color)
      .opacity(isPressed ? 0.7 : 1)
      .focusRing(isFocused, corner: Corner.small, on: .green)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
  }
}

/// A line of the list, from one edge of the margin to the other. So its ring lies inside.
private struct IndexRowStyle: ButtonStyle {
  let isCurrent: Bool

  func makeBody(configuration: Configuration) -> some View {
    IndexRowFace(label: configuration.label, isCurrent: isCurrent, isPressed: configuration.isPressed)
  }
}

private struct IndexRowFace<Label: View>: View {
  let label: Label
  let isCurrent: Bool
  let isPressed: Bool
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @State private var isHovered = false

  var body: some View {
    label
      .background {
        Palette.sage.opacity(isCurrent ? 0.16 : isHovered ? 0.08 : 0).color
        if isPressed { theme.wash(Palette.shade, 0.2, on: Palette.margin) }
      }
      .overlay {
        RoundedRectangle.rounded(Corner.small)
          .strokeBorder(Palette.sage.color, lineWidth: Measure.focusWidth)
          .padding(.horizontal, 4)
          .opacity(isFocused ? 1 : 0)
      }
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
  }
}

private struct IndexRow: View {
  let item: IndexItem
  let onGo: () -> Void
  @Themed private var theme

  var body: some View {
    Button(action: onGo) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        label.frame(maxWidth: .infinity, alignment: .leading)
        Text("\(item.page)")
          .font(theme.font(.second).monospacedDigit())
          .foregroundStyle(theme.softOnMargin.color)
      }
      .padding(.leading, Measure.noteLeading + indent)
      .padding(.trailing, Measure.noteTrailing)
      .padding(.vertical, 6)
    }
    .buttonStyle(IndexRowStyle(isCurrent: item.isCurrent))
    .focusEffectDisabled()
    .accessibilityAddTraits(item.isCurrent ? .isSelected : [])
  }

  private var indent: CGFloat {
    if case .chapter(let level) = item.kind { CGFloat(min(level, 4)) * 14 } else { 0 }
  }

  @ViewBuilder private var label: some View {
    switch item.kind {
    case .chapter(let level):
      Text(item.title)
        .font(.system(size: 13.5 * theme.textScale, weight: level == 0 ? .semibold : .regular))
        .foregroundStyle((level == 0 ? theme.text : theme.softOnMargin).color)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
    case .bookmark:
      HStack(spacing: 7) {
        Image(systemName: "bookmark.fill").font(.system(size: 10)).foregroundStyle(Palette.sage.color)
        Text(item.title).font(.system(size: 13.5 * theme.textScale)).foregroundStyle(theme.text.color).lineLimit(1)
      }
    case .mark(let quote, let remark):
      VStack(alignment: .leading, spacing: 2) {
        if let quote {
          Text("“" + quote + "”")
            .font(.system(size: 12.5 * theme.textScale, design: .serif).italic())
            .foregroundStyle(theme.softOnMargin.color)
            .lineLimit(3)
        }
        if let remark {
          Text(remark).font(.system(size: 13.5 * theme.textScale)).foregroundStyle(theme.text.color).lineLimit(6)
        }
      }
      .multilineTextAlignment(.leading)
    case .found(let before, let after):
      (Text(before + " ").foregroundStyle(theme.softOnMargin.color)
        + Text(item.title).foregroundStyle(theme.text.color).bold()
        + Text(" " + after).foregroundStyle(theme.softOnMargin.color))
        .font(.system(size: 12.5 * theme.textScale))
        .lineLimit(2)
        .multilineTextAlignment(.leading)
    }
  }
}
