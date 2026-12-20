import SwiftUI

/// Something that was saved, or today's date: what can be put anywhere on a page.
public struct SavedThing: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case today
    case signature([InkStroke])
    case detail
    /// A word to be stamped on a page.
    case stamp
  }

  public let id: String
  public var kind: Kind
  /// What it is: *Address*.
  public var name: String
  /// What it says.
  public var value: String
  /// The blank in hand asks for it.
  public var isWanted: Bool

  public var isSignature: Bool { if case .signature = kind { true } else { false } }
  /// The name it stands under, together with others of its kind.
  var group: String { isSignature ? Words.current.shelf.signature : name }

  public init(id: String, kind: Kind, name: String, value: String, isWanted: Bool = false) {
    self.id = id
    self.kind = kind
    self.name = name
    self.value = value
    self.isWanted = isWanted
  }
}

/// Everything that was saved, in a column of its own beside the pages: to be dragged onto the page, or pressed and then
/// put down with a click. Things keep their places, so that the hand learns where they are.
public struct SavedColumn: View {
  public static let width: CGFloat = 224

  private let things: [SavedThing]
  private let carried: SavedThing.ID?
  private let foot: CGFloat
  private let onTake: (SavedThing.ID) -> Void
  private let onDrag: (SavedThing.ID) -> NSItemProvider
  private let onSign: () -> Void
  private let onEdit: () -> Void
  private let onClose: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - carried: The one that waits for a click on the page.
  ///   - foot: How much of the list may lie under something else. It can be scrolled out from there.
  ///   - onSign: Makes the first signature.
  ///   - onEdit: Opens everything that is saved, to add to it or to change it.
  public init(
    things: [SavedThing], carried: SavedThing.ID? = nil, foot: CGFloat = 0, onTake: @escaping (SavedThing.ID) -> Void,
    onDrag: @escaping (SavedThing.ID) -> NSItemProvider, onSign: @escaping () -> Void = {},
    onEdit: @escaping () -> Void, onClose: @escaping () -> Void = {}
  ) {
    self.things = things
    self.carried = carried
    self.foot = foot
    self.onTake = onTake
    self.onDrag = onDrag
    self.onSign = onSign
    self.onEdit = onEdit
    self.onClose = onClose
  }

  /// Things of one kind, under its name.
  private struct Group: Identifiable {
    let id: String
    var things: [SavedThing]
  }

  private var groups: [Group] {
    things.reduce(into: []) { groups, thing in
      if let index = groups.firstIndex(where: { $0.id == thing.group }) {
        groups[index].things.append(thing)
      } else {
        groups.append(Group(id: thing.group, things: [thing]))
      }
    }
  }

  public var body: some View {
    let words = Words.current.shelf
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .top, spacing: 4) {
        VStack(alignment: .leading, spacing: 5) {
          DisplayLine(words.title, type: .margin).foregroundStyle(theme.text.color).accessibilityAddTraits(.isHeader)
          Text(words.hint)
            .font(.system(size: 12.5 * theme.textScale))
            .foregroundStyle(theme.soft.color)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
        QuietButton(name: words.close, size: CGSize(width: 28, height: 28), action: onClose) {
          Icon(.close, size: 14).foregroundStyle(theme.soft.color)
        }
      }
      .padding(EdgeInsets(top: 14, leading: Self.side, bottom: 14, trailing: 10))
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          VStack(alignment: .leading, spacing: 18) {
            ForEach(groups) { group in
              section(group.id) {
                ForEach(group.things) { thing in
                  SavedRow(thing: thing, isCarried: thing.id == carried) {
                    onTake(thing.id)
                  } onDrag: {
                    onDrag(thing.id)
                  }
                  .id(thing.id)
                }
              }
              // Where the signatures will be, so that nothing changes its place with the first one.
              if group.id == words.today, !things.contains(where: \.isSignature) {
                section(words.signature) { addition(words.addSignature, onSign) }
              }
            }
            if !things.contains(where: { $0.kind == .detail }) {
              Text(words.empty)
                .font(theme.font(.second))
                .foregroundStyle(theme.soft.color)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Self.side)
            }
          }
          .padding(.top, 6)
          .padding(.bottom, 6 + foot)
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        // What the blank in hand asks for comes into view, and nothing changes its place.
        .onChange(of: things.first(where: \.isWanted)?.id) { _, wanted in
          if let wanted { withAnimation(theme.movement(.travel)) { proxy.scrollTo(wanted) } }
        }
      }
      addition(things.contains { $0.kind == .detail } ? words.edit : words.add, onEdit)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { theme.hairline.color.frame(height: 1) }
    }
    .frame(width: Self.width)
    .frame(maxHeight: .infinity, alignment: .top)
    .background {
      Palette.shade.opacity(0.16).over(Palette.desk).color
        .overlay(alignment: .trailing) { theme.hairline.color.frame(width: 1) }
        .overlay(alignment: .leading) { theme.hairline.color.frame(width: 1) }
    }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.title)
  }

  fileprivate static let side: CGFloat = 18

  private func section(_ name: String, @ViewBuilder _ content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(name)
        .font(.system(size: 11 * theme.textScale, weight: .medium))
        .foregroundStyle(theme.faint.color)
        .padding(.horizontal, Self.side)
        .padding(.bottom, 1)
      content()
    }
  }

  private func addition(_ name: String, _ action: @escaping () -> Void) -> some View {
    QuietButton(name: name, size: CGSize(width: 40, height: 28), action: action) {
      HStack(spacing: 6) {
        Icon(.plus, size: 13)
        Text(name).font(theme.font(.second))
      }
      .foregroundStyle(theme.soft.color)
      .padding(.horizontal, 8)
    }
    .padding(.horizontal, Self.side - 8)
  }
}

/// One saved thing, as it will stand on the page.
private struct SavedRow: View {
  let thing: SavedThing
  let isCarried: Bool
  let onTake: () -> Void
  let onDrag: () -> NSItemProvider

  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.large)
    let isLit = isCarried || thing.isWanted
    Button(action: onTake) {
      Group {
        if case .signature(let strokes) = thing.kind {
          SignatureShape(strokes: strokes)
            .fill((isLit ? Palette.ink : theme.text).color)
            .frame(width: 128, height: 36)
            .padding(.vertical, 3)
        } else if thing.kind == .stamp {
          Text(thing.value)
            .font(.system(size: 11.5 * theme.textScale, weight: .bold))
            .tracking(0.8)
            .foregroundStyle((isLit ? Palette.pencil : Palette.pencilOnGreen).color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay {
              RoundedRectangle.rounded(4).strokeBorder(
                (isLit ? Palette.pencil : Palette.pencilOnGreen).color, lineWidth: 1.2)
            }
        } else {
          Text(thing.value)
            .font(theme.font(.body))
            .foregroundStyle((isLit ? Palette.ink : theme.text).color)
            .lineLimit(3)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, minHeight: theme.line(20), alignment: .leading)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(
        isLit ? Palette.cream.color : Palette.sage.opacity(isHovered ? 0.2 : 0.07).color, in: shape
      )
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .padding(.horizontal, SavedColumn.side - 10)
    .onHover { isInside in
      isHovered = isInside
      if isInside { NSCursor.openHand.push() } else { NSCursor.pop() }
    }
    // It may go from under the pointer, which then never leaves it.
    .onDisappear {
      if isHovered { NSCursor.pop() }
      isHovered = false
    }
    .onDrag(onDrag) { preview }
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isLit)
    .help(Words.current.shelf.help(thing.name))
    .accessibilityLabel(thing.name + ", " + thing.value)
    .accessibilityHint(Words.current.shelf.help(thing.name))
    .accessibilityAddTraits(isLit ? .isSelected : [])
  }

  /// What is carried looks the way it will on the page.
  @ViewBuilder private var preview: some View {
    if case .signature(let strokes) = thing.kind {
      SignatureShape(strokes: strokes).fill(Palette.pen.color).frame(width: 150, height: 44).padding(4)
    } else {
      Text(thing.value).font(.system(size: 14)).foregroundStyle(Palette.pen.color).padding(6)
        .background(Palette.paper.color.opacity(0.92), in: .rounded(5))
    }
  }
}

/// Opens and closes the column, at the foot of the pages.
public struct SavedSwitch: View {
  private let isOpen: Bool
  private let action: () -> Void
  @Themed private var theme

  public init(isOpen: Bool, action: @escaping () -> Void) {
    self.isOpen = isOpen
    self.action = action
  }

  public var body: some View {
    let words = Words.current.shelf
    QuietButton(
      name: words.title, help: words.switchHelp, size: CGSize(width: Measure.strip - 24, height: 32), isOn: isOpen,
      action: action
    ) {
      HStack(spacing: 7) {
        Icon(.sign, size: 17)
        Text(words.title).font(theme.font(.button))
      }
      .foregroundStyle((isOpen ? theme.text : theme.soft).color)
    }
    .accessibilityValue(isOpen ? words.open : words.closed)
    .frame(width: Measure.strip, height: 52)
    .overlay(alignment: .top) { theme.hairline.color.frame(height: 1).padding(.horizontal, 12) }
  }
}
