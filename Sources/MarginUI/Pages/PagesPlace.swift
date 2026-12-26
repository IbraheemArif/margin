import SwiftUI

/// The place of the pages at the left: its head, the pages, and at the foot what is done with them.
public struct PagesPlace<Strip: View, Foot: View>: View {
  private let size: PagesSize
  private let chosen: @MainActor () -> Int
  private let onLetGo: () -> Void
  private let onGlance: () -> Void
  private let strip: Strip
  private let foot: Foot
  @Themed private var theme

  /// - Parameters:
  ///   - foot: A `PagesFoot`.
  ///   - chosen: How many pages are chosen. Only the head asks, so that nothing else is worked out again for it.
  ///   - onLetGo: Lets go of all of them.
  ///   - onGlance: Shows all pages at once.
  public init(
    size: PagesSize, foot: Foot, chosen: @escaping @MainActor () -> Int = { 0 }, onLetGo: @escaping () -> Void = {},
    onGlance: @escaping () -> Void, @ViewBuilder strip: () -> Strip
  ) {
    self.size = size
    self.chosen = chosen
    self.onLetGo = onLetGo
    self.onGlance = onGlance
    self.foot = foot
    self.strip = strip()
  }

  public var body: some View {
    VStack(spacing: 0) {
      PagesHead(chosen: chosen, onLetGo: onLetGo, onGlance: onGlance)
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

/// Their name, or how many are chosen with a cross that lets go of them, and the sign for all of them at a glance.
private struct PagesHead: View {
  let chosen: @MainActor () -> Int
  let onLetGo: () -> Void
  let onGlance: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.pages
    let chosen = chosen()
    HStack(spacing: 0) {
      if chosen > 0 {
        QuietButton(
          name: words.letGo, size: CGSize(width: Measure.press, height: Measure.press), corner: Corner.small,
          action: onLetGo
        ) {
          Icon(.close, size: 14).foregroundStyle(theme.soft.color)
        }
        .answersToPointer()
      }
      Text(chosen > 0 ? words.chosenCount(chosen) : words.pages)
        .font(theme.font(.button).monospacedDigit())
        .foregroundStyle(theme.text.color)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      QuietButton(name: words.glance, size: CGSize(width: 30, height: 30), corner: Corner.large, action: onGlance) {
        Icon(.glance, size: 17).foregroundStyle(theme.soft.color)
      }
      .answersToPointer()
    }
    // The middle of the cross stands where the name begins.
    .padding(EdgeInsets(top: 0, leading: chosen > 0 ? 4 : 18, bottom: 0, trailing: 10))
    .frame(height: PagesSize.head)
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
  private let canGo: Bool
  private let drop: LeaveOutDrop?
  private let onTurn: () -> Void
  private let onDelete: () -> Void
  private let onLeaveOut: () -> Void
  private let more: () -> [[Entry]]

  @State private var menu = MenuAnchor()
  @State private var press = DoublePress()
  @Themed private var theme

  /// - Parameters:
  ///   - count: How many pages it is about.
  ///   - canGo: Whether any would be left for the copy without them.
  ///   - drop: Tells the strip where *Leave out* is, so that it takes pages that are dropped on it.
  ///   - more: What else can be done now, in groups. It is asked when the menu opens.
  public init(
    size: PagesSize, count: Int, canGo: Bool, drop: LeaveOutDrop? = nil, onTurn: @escaping () -> Void,
    onDelete: @escaping () -> Void, onLeaveOut: @escaping () -> Void, more: @escaping () -> [[Entry]]
  ) {
    self.size = size
    self.count = count
    self.canGo = canGo
    self.drop = drop
    self.onTurn = onTurn
    self.onDelete = onDelete
    self.onLeaveOut = onLeaveOut
    self.more = more
  }

  public var body: some View {
    let words = Words.current.pages
    Grid(horizontalSpacing: 2, verticalSpacing: 2) {
      GridRow {
        button(.turn, words.turn, help: words.turnThese(count), onTurn)
        // The second half of a double click would be about the page that comes next.
        button(.delete, words.delete, help: words.deleteThese(count)) {
          if !press.isSecond(on: "delete") { onDelete() }
        }
        .disabled(!canGo)
      }
      GridRow {
        button(.leaveOut, words.leaveOutThese(1), help: words.leaveOutHelp(count)) {
          if !press.isSecond(on: "leave out") { onLeaveOut() }
        }
        .overlay { LeavingLight(corner: Corner.large, isOver: drop?.isOver == true) }
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { drop?.button = $0 })
        .disabled(!canGo)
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
