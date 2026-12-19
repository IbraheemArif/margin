import SwiftUI

/// Something that was saved, or today's date: what can be put anywhere on a page.
public struct SavedThing: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case today
    case signature([InkStroke])
    case detail
  }

  public let id: String
  public var kind: Kind
  /// What it is: *Address*.
  public var name: String
  /// What it says.
  public var value: String
  /// The blank in hand asks for it.
  public var isWanted: Bool

  public init(id: String, kind: Kind, name: String, value: String, isWanted: Bool = false) {
    self.id = id
    self.kind = kind
    self.name = name
    self.value = value
    self.isWanted = isWanted
  }
}

/// The foot of the margin, where everything that was saved lies ready: to be dragged onto the page, or pressed and then
/// put down with a click.
public struct SavedShelf: View {
  private let things: [SavedThing]
  private let offers: [MarginHead.Offer]
  private let carried: SavedThing.ID?
  private let isOpen: Bool
  private let onOpen: (Bool) -> Void
  private let onTake: (SavedThing.ID) -> Void
  private let onDrag: (SavedThing.ID) -> NSItemProvider
  private let onOffer: (MarginHead.Offer.ID) -> Void
  private let onEdit: () -> Void

  @Themed private var theme
  @State private var height: CGFloat = 0
  private static let most: CGFloat = 176

  public init(
    things: [SavedThing], offers: [MarginHead.Offer] = [], carried: SavedThing.ID? = nil, isOpen: Bool,
    onOpen: @escaping (Bool) -> Void, onTake: @escaping (SavedThing.ID) -> Void,
    onDrag: @escaping (SavedThing.ID) -> NSItemProvider,
    onOffer: @escaping (MarginHead.Offer.ID) -> Void = { _ in }, onEdit: @escaping () -> Void
  ) {
    self.things = things
    self.offers = offers
    self.carried = carried
    self.isOpen = isOpen
    self.onOpen = onOpen
    self.onTake = onTake
    self.onDrag = onDrag
    self.onOffer = onOffer
    self.onEdit = onEdit
  }

  public var body: some View {
    let words = Words.current.shelf
    VStack(alignment: .leading, spacing: 10) {
      if !offers.isEmpty {
        HStack(spacing: 8) {
          ForEach(offers) { offer in
            MarginButton(offer.title, kind: .outlineOnGreen, size: .small) { onOffer(offer.id) }
          }
        }
        .transition(.opacity)
      }
      HStack(spacing: 2) {
        Button {
          onOpen(!isOpen)
        } label: {
          HStack(spacing: 6) {
            Text(words.title).font(theme.font(.name)).foregroundStyle(theme.text.color)
            Image(systemName: "chevron.up")
              .font(.system(size: 10, weight: .semibold))
              .foregroundStyle(theme.softOnMargin.color)
              .rotationEffect(.degrees(isOpen ? 180 : 0))
          }
          .frame(minHeight: 28)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words.title)
        .accessibilityValue(isOpen ? words.open : words.closed)
        Spacer()
        if isOpen {
          Button(things.contains { $0.kind != .today } ? words.edit : words.add, action: onEdit)
            .buttonStyle(.plain)
            .font(theme.font(.second))
            .foregroundStyle(theme.softOnMargin.color)
            .frame(minHeight: 28)
        }
      }
      if isOpen { shelf(words).transition(.opacity) }
    }
    .padding(EdgeInsets(top: 10, leading: Measure.noteLeading, bottom: 14, trailing: Measure.noteTrailing))
    .frame(width: Measure.margin, alignment: .leading)
    .background {
      Palette.shade.opacity(0.24).color
        .overlay(alignment: .top) { theme.hairline.color.frame(height: 1) }
    }
    .contentShape(Rectangle())
    .onTapGesture {}
    .animation(theme.animation(.note), value: isOpen)
    .animation(theme.animation(.hover), value: offers)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.title)
  }

  @ViewBuilder private func shelf(_ words: Words.Shelf) -> some View {
    ScrollView(.vertical) {
      VStack(alignment: .leading, spacing: 8) {
        Flow(spacing: 6) {
          ForEach(things) { thing in
            SavedChip(thing: thing, isCarried: thing.id == carried) {
              onTake(thing.id)
            } onDrag: {
              onDrag(thing.id)
            }
          }
        }
        if !things.contains(where: { $0.kind == .detail }) {
          Text(words.empty)
            .font(theme.font(.second))
            .foregroundStyle(theme.softOnMargin.color)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .onGeometryChange(for: CGFloat.self) {
        $0.size.height
      } action: {
        height = $0
      }
    }
    .scrollIndicators(.automatic)
    .frame(height: min(max(height, 28), Self.most))
  }
}

/// One saved thing, as large as what it says.
private struct SavedChip: View {
  let thing: SavedThing
  let isCarried: Bool
  let onTake: () -> Void
  let onDrag: () -> NSItemProvider

  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Corner.large, style: .circular)
    let isLit = isCarried || thing.isWanted
    let ink = isLit ? Palette.ink : theme.text
    Button(action: onTake) {
      Group {
        if case .signature(let strokes) = thing.kind {
          SignatureShape(strokes: strokes).fill(ink.color).frame(width: 74, height: 22)
        } else {
          Text(thing.kind == .today ? thing.name + ", " + thing.value : thing.value)
            .font(theme.font(.button))
            .foregroundStyle(ink.color)
            .lineLimit(1)
            .truncationMode(.tail)
        }
      }
      .padding(.horizontal, 10)
      .frame(height: theme.grown(28))
      .frame(maxWidth: Measure.margin - Measure.noteLeading - Measure.noteTrailing, alignment: .leading)
      .fixedSize(horizontal: true, vertical: false)
      .background((isLit ? Palette.cream : Palette.sage.opacity(isHovered ? 0.34 : 0.16)).color, in: shape)
      .overlay { shape.strokeBorder(theme.hairline.color).opacity(isLit ? 0 : 1) }
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .onDrag(onDrag) { preview }
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isLit)
    .help(Words.current.shelf.help(thing.name))
    .accessibilityLabel(thing.name + ", " + thing.value)
    .accessibilityHint(Words.current.shelf.help(thing.name))
  }

  /// What is carried looks the way it will on the page.
  @ViewBuilder private var preview: some View {
    if case .signature(let strokes) = thing.kind {
      SignatureShape(strokes: strokes).fill(Palette.pen.color).frame(width: 150, height: 44).padding(4)
    } else {
      Text(thing.value).font(.system(size: 14)).foregroundStyle(Palette.pen.color).padding(6)
        .background(Palette.paper.color.opacity(0.92), in: RoundedRectangle(cornerRadius: 5))
    }
  }
}

/// One after another, and on in the next line when there is no more room.
struct Flow: Layout {
  var spacing: CGFloat = 6

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    let places = places(subviews, in: width)
    let used = zip(places, subviews).map { $0.x + $1.sizeThatFits(.unspecified).width }.max() ?? 0
    let height = zip(places, subviews).map { $0.y + $1.sizeThatFits(.unspecified).height }.max() ?? 0
    return CGSize(width: min(used, width), height: height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for (place, view) in zip(places(subviews, in: bounds.width), subviews) {
      let size = view.sizeThatFits(.unspecified)
      view.place(
        at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + place.y),
        proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
    }
  }

  private func places(_ views: Subviews, in width: CGFloat) -> [CGPoint] {
    var (x, y, row) = (CGFloat(0), CGFloat(0), CGFloat(0))
    return views.map { view in
      let size = view.sizeThatFits(.unspecified)
      if x > 0, x + min(size.width, width) > width {
        (x, y, row) = (0, y + row + spacing, 0)
      }
      defer {
        x += size.width + spacing
        row = max(row, size.height)
      }
      return CGPoint(x: x, y: y)
    }
  }
}
