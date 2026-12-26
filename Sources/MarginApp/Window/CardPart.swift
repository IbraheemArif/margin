import AppKit
import MarginUI
import SwiftUI

/// The card, over everything but the bar. A press beside it closes it.
struct CardPart: View {
  let state: WindowState
  let content: () -> CardContent
  let onChoose: (CardItem) -> Void
  let onPoint: (CardItem.ID?) -> Void
  @Themed private var theme

  var body: some View {
    GeometryReader { room in
      let width = room.size.width
      ZStack(alignment: .topLeading) {
        if let middle = state.card {
          Color.clear.contentShape(Rectangle()).onTapGesture { state.card = nil }
            .accessibilityHidden(true)
          CommandCard(
            content(), lit: Binding(get: { state.lit }, set: { onPoint($0) }), isKeyed: state.keyedAt != nil,
            onChoose: onChoose
          )
          .fixedSize()
          .alignmentGuide(.leading) { size in
            // Under its sign, and never over the edge of the window.
            -min(max(middle - size.width / 2, 12), max(width - size.width - 12, 12))
          }
          .padding(.top, 8)
          .transition(theme.arrival(y: -8))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    .animation(theme.animation(state.card == nil ? .press : .hover), value: state.card == nil)
  }
}

// What is on the card. Each thing on it is in the menus too, and works only when it does there.
extension DocumentWindowController {
  private static let actions: [String: Selector] = [
    "single": #selector(showOnePage(_:)), "one": #selector(showPageByPage(_:)), "double": #selector(showTwoPages(_:)),
    "all": #selector(toggleGrid(_:)), "lens": #selector(toggleLens(_:)), "dark": #selector(toggleDarkPaper(_:)),
    "width": #selector(fitWidth(_:)), "page": #selector(fitPage(_:)), "contents": #selector(showContents(_:)),
    "notes": #selector(showMarks(_:)),
    "bookmark": #selector(toggleBookmark(_:)), "goTo": #selector(askForPage(_:)),
  ]

  func action(of item: CardItem) -> Selector? { Self.actions[item.id] }

  func choose(_ item: CardItem) {
    guard let action = action(of: item) else { return }
    NSApplication.shared.sendAction(action, to: self, from: nil)
  }

  /// The ways to look at the pages, and to find one's way among them.
  var card: CardContent {
    let (words, index) = (Words.current.card, Words.current.index)
    let bookmark = model?.isBookmarked == true ? index.removeBookmark : index.addBookmark
    return CardContent(
      layouts: [
        item("single", "single", title: words.scroll), item("one", "one", title: words.onePage),
        item("double", "double", title: words.twoPages), item("all", "all", title: words.allPages),
      ],
      groups: [
        CardGroup(
          words.look,
          [
            item("lens", "", art: .magnifier), item("dark", "moon"), item("width", "arrow.left.and.right"),
            item("page", "arrow.up.and.down"),
          ]),
        CardGroup(
          words.goTo,
          [
            item("contents", "list.bullet.indent"), item("notes", "note.text"),
            item("bookmark", "bookmark", title: bookmark), item("goTo", "arrow.right.to.line"),
          ]),
      ])
  }

  /// - Parameter title: Instead of what the menu calls it.
  private func item(
    _ id: String, _ symbol: String, art: IconArt? = nil, title: String? = nil
  ) -> CardItem {
    let words = Words.current.card
    let known = Self.actions[id].flatMap { NSApplication.shared.mainMenu?.item(doing: $0) }
    let asked = NSMenuItem(title: known?.title ?? "", action: Self.actions[id], keyEquivalent: "")
    let isEnabled = validateMenuItem(asked)
    return CardItem(
      id: id, symbol: symbol, art: art, title: title ?? words.titles(id) ?? asked.title,
      detail: words.details(id),
      key: known?.writtenKey, isOn: asked.state == .on, isEnabled: isEnabled)
  }
}

extension NSMenu {
  /// The item that does something, in this menu or in one of those in it.
  fileprivate func item(doing action: Selector) -> NSMenuItem? {
    for item in items {
      if item.action == action { return item }
      if let found = item.submenu?.item(doing: action) { return found }
    }
    return nil
  }
}
