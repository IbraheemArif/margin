import SwiftUI

/// The ways to look at the pages.
public enum PagesView: CaseIterable, Sendable {
  case single, one, double, all, dark
}

/// The words in the bar that open a card with everything there is to do of one kind.
public enum BarCard: String, CaseIterable, Identifiable, Sendable {
  case pages, view, document

  public var id: Self { self }

  public var name: String {
    let words = Words.current.cards
    return switch self {
    case .pages: words.pages
    case .view: words.view
    case .document: words.document
    }
  }
}

/// Something that can be done, with a few words on what that means.
public struct CardItem: Identifiable, Equatable, Sendable {
  public var id: String
  /// One of the Mac's own symbols, unless there is `art`.
  public var symbol: String
  /// One of our own pictures.
  public var art: IconArt?
  public var title: String
  public var detail: String?
  /// As menus write it: *⌘R*.
  public var key: String?
  public var isOn: Bool
  public var isEnabled: Bool
  /// The card stays open, because it is often done again at once.
  public var isRepeated: Bool

  public init(
    id: String, symbol: String, art: IconArt? = nil, title: String, detail: String? = nil, key: String? = nil,
    isOn: Bool = false, isEnabled: Bool = true, isRepeated: Bool = false
  ) {
    self.art = art
    (self.id, self.symbol, self.title, self.detail, self.key) = (id, symbol, title, detail, key)
    (self.isOn, self.isEnabled, self.isRepeated) = (isOn, isEnabled, isRepeated)
  }
}

public struct CardGroup: Identifiable, Equatable, Sendable {
  public var title: String
  public var items: [CardItem]

  public var id: String { title }

  public init(_ title: String, _ items: [CardItem]) {
    self.title = title
    self.items = items
  }
}

public struct CardContent: Equatable, Sendable {
  /// Ways to look at the pages, as small drawings of them.
  public var layouts: [CardItem]
  /// Side by side.
  public var groups: [CardGroup]

  public init(layouts: [CardItem] = [], groups: [CardGroup]) {
    self.layouts = layouts
    self.groups = groups
  }
}

/// A card that hangs from the bar. Nothing in it is hidden behind another list.
public struct CommandCard: View {
  public static let column: CGFloat = 280

  private let content: CardContent
  private let onChoose: (CardItem) -> Void
  @Binding private var lit: CardItem.ID?
  @Themed private var theme

  /// - Parameter lit: The item that the pointer or the keys are at.
  public init(_ content: CardContent, lit: Binding<CardItem.ID?>, onChoose: @escaping (CardItem) -> Void) {
    self.content = content
    _lit = lit
    self.onChoose = onChoose
  }

  public var body: some View {
    let height = CardMeasure.rowHeight(for: content.groups.flatMap(\.items), scale: theme.textScale)
    VStack(alignment: .leading, spacing: 10) {
      if !content.layouts.isEmpty {
        HStack(spacing: 8) {
          ForEach(content.layouts) { item in LayoutTile(item: item, lit: $lit) { onChoose(item) } }
        }
        .accessibilityElement(children: .contain)
        theme.hairline.color.frame(height: 1).padding(.horizontal, 8).accessibilityHidden(true)
      }
      HStack(alignment: .top, spacing: 8) {
        ForEach(content.groups) { group in
          VStack(alignment: .leading, spacing: 1) {
            Text(group.title)
              .font(theme.font(.count))
              .foregroundStyle(theme.softOnMargin.color)
              .padding(.horizontal, CardMeasure.side)
              .padding(.top, 3)
              .padding(.bottom, 5)
              .accessibilityAddTraits(.isHeader)
            ForEach(group.items) { item in CardRow(item: item, height: height, lit: $lit) { onChoose(item) } }
          }
          .frame(width: CardMeasure.column(scale: theme.textScale))
          // VoiceOver reads a column to its end, as one does with the eyes.
          .accessibilityElement(children: .contain)
        }
      }
    }
    .padding(Measure.cardPadding)
    .background { TrayPlate(corner: Corner.card) }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
  }
}

extension View {
  /// The pointer takes the light with it wherever it moves, also if the keys have just moved it elsewhere.
  fileprivate func lights(_ item: CardItem, _ lit: Binding<CardItem.ID?>) -> some View {
    onContinuousHover { phase in
      switch phase {
      case .active: if lit.wrappedValue != item.id { lit.wrappedValue = item.id }
      case .ended: if lit.wrappedValue == item.id { lit.wrappedValue = nil }
      }
    }
  }
}

/// How high the rows of a card are. All of them are the same, so that both columns line up, and as soon as one needs a
/// second line for its few words, every row has the room for it.
@MainActor
package enum CardMeasure {
  static let side: CGFloat = 11

  /// Wider for larger text, though less than that, so that the titles stay whole and both columns still fit the
  /// smallest window.
  static func column(scale: CGFloat) -> CGFloat {
    (CommandCard.column * Theme(textScale: scale).displayScale).rounded()
  }

  fileprivate static let symbol: CGFloat = 22
  /// What says that something is on.
  fileprivate static let mark: CGFloat = 12
  private static let title: CGFloat = 16
  private static let detail: CGFloat = 15
  private static let space: CGFloat = 14

  package static func rowHeight(for items: [CardItem], scale: CGFloat) -> CGFloat {
    let lines: CGFloat = items.allSatisfy { fits($0, scale: scale) } ? 1 : 2
    return (space + (title + detail * lines) * scale).rounded(.up)
  }

  /// Whether the few words about it stay on one line.
  package static func fits(_ item: CardItem, scale: CGFloat) -> Bool {
    func width(_ text: String) -> CGFloat {
      let type = ControlType.second
      let font = SystemFont.nsFont(size: type.size * scale, weight: type.weight)
      return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
    let end = item.isOn ? mark + side : item.key.map { width($0) + side } ?? 0
    return width(item.detail ?? "") + end <= column(scale: scale) - side * 3 - symbol
  }
}

private struct CardRow: View {
  let item: CardItem
  let height: CGFloat
  @Binding var lit: CardItem.ID?
  let action: () -> Void
  @Themed private var theme
  @Environment(\.controlPose) private var pose

  var body: some View {
    let isLit = (lit == item.id || pose.contains(.hovered)) && item.isEnabled
    let quiet = (isLit ? theme.toolText : theme.softOnMargin).color
    Button(action: action) {
      HStack(spacing: CardMeasure.side) {
        picture
          .foregroundStyle((item.isOn ? Palette.sage : theme.soft).color)
          .frame(width: CardMeasure.symbol)
        VStack(alignment: .leading, spacing: 1.5) {
          Text(item.title).font(theme.font(.tool)).foregroundStyle(theme.text.color).lineLimit(1)
          if let detail = item.detail {
            Text(detail).font(theme.font(.second)).foregroundStyle(quiet)
              .lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        if item.isOn {
          Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.sage.color)
            .frame(width: CardMeasure.mark)
        } else if let key = item.key {
          Text(key).font(theme.font(.second)).foregroundStyle(quiet).fixedSize()
        }
      }
      .padding(.horizontal, CardMeasure.side)
      .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(CardPartStyle(isHovered: isLit))
    .disabled(!item.isEnabled)
    .opacity(item.isEnabled ? 1 : 0.38)
    .lights(item, $lit)
    .focusEffectDisabled()
    .accessibilityLabel(item.title)
    .accessibilityHint(item.detail ?? "")
    .accessibilityAddTraits(item.isOn ? .isSelected : [])
  }

  @ViewBuilder private var picture: some View {
    if let art = item.art {
      Icon(art, size: 20)
    } else {
      // Three digits side by side are as wide as two symbols.
      Image(systemName: item.symbol).font(.system(size: item.symbol == "textformat.123" ? 10 : 14))
    }
  }
}

/// The ground of everything on a card that can be pressed.
private struct CardPartStyle: ButtonStyle {
  let isHovered: Bool
  var isOn = false

  func makeBody(configuration: Configuration) -> some View {
    CardPartFace(label: configuration.label, isPressed: configuration.isPressed, isHovered: isHovered, isOn: isOn)
  }
}

private struct CardPartFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let isHovered: Bool
  let isOn: Bool
  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose

  var body: some View {
    let pressed = isPressed || pose.contains(.pressed)
    let shape = RoundedRectangle.rounded(Corner.large)
    label
      .background {
        shape.fill(ground(pressed: pressed))
        // The light has to be seen on one that is on as well.
        if isOn { shape.strokeBorder(Palette.sage.opacity(theme.increasesContrast || isHovered ? 0.9 : 0.35).color) }
      }
      .focusRing(isFocused || pose.contains(.focused), corner: Corner.large, on: .green)
      // The light follows the arrows at once. Down at once, and back up in ninety milliseconds, as every button.
      .animation(pressed ? nil : theme.animation(.press), value: pressed)
  }

  private func ground(pressed: Bool) -> Color {
    if pressed { return theme.wash(Palette.shade, 0.22, on: Palette.tray) }
    if isOn { return theme.wash(Palette.sage, isHovered ? 0.25 : 0.2, on: Palette.tray) }
    return isHovered ? theme.wash(Palette.line, 0.1, on: Palette.tray) : Palette.line.opacity(0).color
  }
}

/// A way to look at the pages, drawn small.
private struct LayoutTile: View {
  let item: CardItem
  @Binding var lit: CardItem.ID?
  let action: () -> Void
  @Themed private var theme
  @Environment(\.controlPose) private var pose

  var body: some View {
    let isLit = (lit == item.id || pose.contains(.hovered)) && item.isEnabled
    Button(action: action) {
      VStack(spacing: 8) {
        drawing.frame(width: 44, height: 34)
        Text(item.title).font(theme.font(.second))
          .foregroundStyle((item.isOn ? theme.text : isLit ? theme.toolText : theme.softOnMargin).color)
          .multilineTextAlignment(.center)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
      }
      .padding(.horizontal, 6)
      .frame(maxWidth: .infinity, minHeight: 78)
      .contentShape(Rectangle())
    }
    .buttonStyle(CardPartStyle(isHovered: isLit, isOn: item.isOn))
    .disabled(!item.isEnabled)
    .opacity(item.isEnabled ? 1 : 0.38)
    .lights(item, $lit)
    .focusEffectDisabled()
    .accessibilityLabel(item.title)
    .accessibilityAddTraits(item.isOn ? .isSelected : [])
  }

  @ViewBuilder private var drawing: some View {
    switch item.symbol {
    case "one": sheet(22, 29)
    case "double":
      HStack(spacing: 3) {
        sheet(19, 26)
        sheet(19, 26)
      }
    case "all":
      VStack(spacing: 3) {
        ForEach(0..<2, id: \.self) { _ in
          HStack(spacing: 3) { ForEach(0..<3, id: \.self) { _ in sheet(11, 15) } }
        }
      }
    default:
      VStack(spacing: 3) {
        sheet(23, 19)
        sheet(23, 12)
      }
    }
  }

  private func sheet(_ width: CGFloat, _ height: CGFloat) -> some View {
    RoundedRectangle.rounded(1.5)
      .fill(Palette.cream.opacity(item.isOn ? 0.95 : 0.6).color)
      .frame(width: width, height: height)
  }
}

/// The words in the bar.
struct CardWords: View {
  let open: BarCard?
  /// - Parameter middle: Of the word, from the left of the window.
  let onOpen: (BarCard, _ middle: CGFloat) -> Void
  let onPlace: (BarCard, _ middle: CGFloat) -> Void
  @Themed private var theme

  var body: some View {
    HStack(spacing: 2) {
      ForEach(BarCard.allCases) { card in CardWord(card: card, open: open, onOpen: onOpen, onPlace: onPlace) }
    }
    .fixedSize()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.cards.all)
  }
}

private struct CardWord: View {
  let card: BarCard
  let open: BarCard?
  let onOpen: (BarCard, CGFloat) -> Void
  let onPlace: (BarCard, CGFloat) -> Void
  @Themed private var theme
  @State private var middle: CGFloat = 0

  var body: some View {
    QuietButton(name: card.name, help: card.name, size: CGSize(width: 40, height: 30), isOn: open == card) {
      onOpen(card, middle)
    } label: {
      Text(card.name)
        .font(theme.font(.tool))
        .foregroundStyle((open == card ? theme.text : theme.soft).color)
        .fixedSize()
        .padding(.horizontal, 12)
    }
    .fixedSize()
    // While one is open, the others open when the pointer comes to them, as in a menu bar.
    .onHover { if $0, let open, open != card { onOpen(card, middle) } }
    .background {
      GeometryReader { room in
        Color.clear
          .onAppear { middle = room.frame(in: .global).midX }
          .onChange(of: room.frame(in: .global).midX) { middle = $1 }
      }
    }
    .onChange(of: middle) { onPlace(card, $1) }
  }
}
