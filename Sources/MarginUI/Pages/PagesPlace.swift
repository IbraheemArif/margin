import SwiftUI

/// The place of the pages at the left: its head, the pages, and at the foot what is done with them.
public struct PagesPlace<Strip: View, Foot: View>: View {
  private let size: PagesSize
  private let onGlance: () -> Void
  private let strip: Strip
  private let foot: Foot
  @Themed private var theme

  /// - Parameters:
  ///   - foot: A `PagesFoot`.
  ///   - onGlance: Shows all pages at once.
  public init(size: PagesSize, foot: Foot, onGlance: @escaping () -> Void, @ViewBuilder strip: () -> Strip) {
    self.size = size
    self.onGlance = onGlance
    self.foot = foot
    self.strip = strip()
  }

  public var body: some View {
    let words = Words.current.pages
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        Text(words.pages)
          .font(theme.font(.button))
          .foregroundStyle(theme.text.color)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        QuietButton(name: words.glance, size: CGSize(width: 30, height: 30), corner: Corner.large, action: onGlance) {
          Icon(.glance, size: 17).foregroundStyle(theme.soft.color)
        }
        .answersToPointer()
      }
      .padding(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 10))
      .frame(height: PagesSize.head)
      strip.frame(maxHeight: .infinity)
      foot
    }
    .frame(width: size.strip)
    .background {
      Palette.shade.opacity(0.16).over(Palette.desk).color
        .overlay(alignment: .trailing) { theme.hairline.color.frame(width: 1) }
    }
    .environment(\.colorScheme, .dark)
  }
}

/// What is done with the chosen pages, or with the one in view, with names.
public struct PagesFoot: View {
  /// One line in the menu behind *More*.
  public struct Entry {
    let title: String
    let action: () -> Void

    public init(_ title: String, _ action: @escaping () -> Void) { (self.title, self.action) = (title, action) }
  }

  private let size: PagesSize
  private let count: Int
  private let canCrop: Bool
  private let canDelete: Bool
  private let onTurn: () -> Void
  private let onDelete: () -> Void
  private let onCrop: () -> Void
  private let more: () -> [[Entry]]

  @State private var menu = MenuAnchor()
  @State private var press = DoublePress()
  @Themed private var theme

  /// - Parameters:
  ///   - count: How many pages it is about.
  ///   - more: What else can be done now, in groups. It is asked when the menu opens.
  public init(
    size: PagesSize, count: Int, canCrop: Bool, canDelete: Bool, onTurn: @escaping () -> Void,
    onDelete: @escaping () -> Void, onCrop: @escaping () -> Void, more: @escaping () -> [[Entry]]
  ) {
    self.size = size
    self.count = count
    self.canCrop = canCrop
    self.canDelete = canDelete
    self.onTurn = onTurn
    self.onDelete = onDelete
    self.onCrop = onCrop
    self.more = more
  }

  public var body: some View {
    let words = Words.current.pages
    Grid(horizontalSpacing: 2, verticalSpacing: 2) {
      GridRow {
        button(.turn, words.turn, help: words.turnThese(count), onTurn)
        // The second half of a double click would delete the page that comes next.
        button(.delete, words.delete, help: words.deleteThese(count)) { if !press.isSecond() { onDelete() } }
          .disabled(!canDelete)
      }
      GridRow {
        button(.crop, words.cropShort, help: words.cropShort, onCrop).disabled(!canCrop)
        button(.more, words.more, help: words.more) { menu.show(items) }
          .background { MenuAnchorView(anchor: menu) }
      }
    }
    .padding(EdgeInsets(top: 8, leading: 8, bottom: 12, trailing: 8))
    .answersToPointer()
    .overlay(alignment: .top) { theme.hairline.color.frame(height: 1) }
  }

  private func button(_ icon: IconArt, _ name: String, help: String, _ action: @escaping () -> Void) -> some View {
    QuietButton(
      name: name, help: help, size: CGSize(width: (size.strip - 18) / 2, height: size.footButton),
      corner: Corner.large, action: action
    ) {
      VStack(spacing: 3) {
        Icon(icon, size: size.footIcon)
        Text(name).font(.system(size: size.words * theme.textScale)).lineLimit(1)
      }
      .foregroundStyle(theme.toolText.color)
    }
  }

  private var items: [MenuAnchor.Item] {
    let groups = more().filter { !$0.isEmpty }.map { group in
      group.map { entry in MenuAnchor.Item.choice(entry.title, isOn: false, entry.action) }
    }
    return Array(groups.joined(separator: [.divider]))
  }
}
