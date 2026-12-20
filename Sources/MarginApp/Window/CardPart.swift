import AppKit
import MarginUI
import SwiftUI

/// A card that is open under the bar, and where it hangs.
struct OpenCard: Equatable {
  var card: BarCard
  var middle: CGFloat
}

/// The card, over everything but the bar. A press beside it closes it.
struct CardPart: View {
  let state: WindowState
  let content: (BarCard) -> CardContent
  let onChoose: (CardItem) -> Void
  let onPoint: (CardItem.ID?) -> Void
  @Themed private var theme

  var body: some View {
    GeometryReader { room in
      let width = room.size.width
      ZStack(alignment: .topLeading) {
        if let open = state.card {
          Color.clear.contentShape(Rectangle()).onTapGesture { state.card = nil }
            .accessibilityHidden(true)
          CommandCard(content(open.card), lit: Binding(get: { state.lit }, set: { onPoint($0) }), onChoose: onChoose)
            .fixedSize()
            .alignmentGuide(.leading) { size in
              // Under its word, and never over the edge of the window.
              -min(max(open.middle - size.width / 2, 12), max(width - size.width - 12, 12))
            }
            .padding(.top, 8)
            .id(open.card)
            .transition(theme.arrival(y: -8))
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    // Only the first one arrives and only the last one leaves. From one to the next nobody waits.
    .animation(theme.animation(state.card == nil ? .press : .hover), value: state.card == nil)
  }
}

// What is on the cards. Each thing on them is in the menus too, and works only when it does there.
extension DocumentWindowController {
  private static let actions: [String: Selector] = [
    "left": #selector(turnLeft(_:)), "right": #selector(turnRight(_:)), "crop": #selector(cropPage(_:)),
    "straighten": #selector(straighten(_:)), "hold": #selector(holdBackPages(_:)), "delete": #selector(deletePages(_:)),
    "blank": #selector(addBlankPage(_:)), "insert": #selector(insertPages(_:)),
    "numbers": #selector(addPageNumbers(_:)),
    "watermark": #selector(addWatermark(_:)), "whole": #selector(showWholePage(_:)),
    "single": #selector(showOnePage(_:)),
    "one": #selector(showPageByPage(_:)), "double": #selector(showTwoPages(_:)), "all": #selector(toggleGrid(_:)),
    "lens": #selector(toggleLens(_:)), "dark": #selector(toggleDarkPaper(_:)), "contents": #selector(showContents(_:)),
    "notes": #selector(showMarks(_:)), "bookmark": #selector(toggleBookmark(_:)), "goTo": #selector(askForPage(_:)),
    "width": #selector(fitWidth(_:)), "save": #selector(saveCopy(_:)), "savePages": #selector(savePages(_:)),
    "print": #selector(printDocument(_:)), "split": #selector(splitFile(_:)), "private": #selector(findPrivate(_:)),
    "compare": #selector(compareFile(_:)), "join": #selector(joinFiles(_:)), "forget": #selector(forgetDocument(_:)),
    "note": #selector(addRemark(_:)),
  ]

  func action(of item: CardItem) -> Selector? { Self.actions[item.id] }

  func choose(_ item: CardItem) {
    guard let action = action(of: item) else { return }
    NSApplication.shared.sendAction(action, to: self, from: nil)
  }

  func content(of card: BarCard) -> CardContent {
    let words = Words.current.cards
    switch card {
    case .pages:
      let chosen = model?.chosenPages.count ?? 1
      return CardContent(groups: [
        CardGroup(
          words.these(chosen),
          [
            item("left", "rotate.left", isRepeated: true), item("right", "rotate.right", isRepeated: true),
            item("crop", "crop"), item("straighten", "level"),
            item("hold", "tray.and.arrow.down"), item("delete", "trash"),
          ]),
        CardGroup(
          words.add,
          [
            item("blank", "plus.rectangle.portrait"), item("insert", "doc.badge.plus"),
            item("numbers", "textformat.123"), item("watermark", "seal"),
            item("all", "square.grid.2x2", title: words.sort, detail: words.sortDetail),
          ]),
      ])
    case .view:
      let index = Words.current.index
      let bookmark = model?.isBookmarked == true ? index.removeBookmark : index.addBookmark
      return CardContent(
        layouts: [
          item("single", "single", title: words.scroll), item("one", "one", title: words.onePage),
          item("double", "double", title: words.twoPages), item("all", "all", title: words.allPages),
        ],
        groups: [
          CardGroup(
            words.look,
            [item("lens", "", art: .magnifier), item("dark", "moon"), item("width", "arrow.left.and.right")]),
          CardGroup(
            words.goTo,
            [
              item("contents", "list.bullet.indent"), item("notes", "note.text"),
              item("bookmark", "bookmark", title: bookmark),
            ]),
        ])
    case .document:
      return CardContent(groups: [
        CardGroup(
          words.copies,
          [
            item("save", "square.and.arrow.down"), item("print", "printer"),
            item("split", "scissors"), item("join", "plus.square.on.square"),
          ]),
        CardGroup(
          words.check,
          [
            item("private", "text.magnifyingglass"), item("compare", "arrow.left.arrow.right"),
            item("note", "square.and.pencil"), item("forget", "clock.arrow.circlepath"),
          ]),
      ])
    }
  }

  /// - Parameter title: Instead of what the menu calls it.
  private func item(
    _ id: String, _ symbol: String, art: IconArt? = nil, title: String? = nil, detail: String? = nil,
    isRepeated: Bool = false
  ) -> CardItem {
    let words = Words.current.cards
    let known = Self.actions[id].flatMap { NSApplication.shared.mainMenu?.item(doing: $0) }
    let asked = NSMenuItem(title: known?.title ?? "", action: Self.actions[id], keyEquivalent: "")
    let isEnabled = validateMenuItem(asked)
    return CardItem(
      id: id, symbol: symbol, art: art, title: title ?? words.titles(id) ?? asked.title,
      detail: detail ?? words.details(id),
      key: known?.writtenKey, isOn: asked.state == .on, isEnabled: isEnabled, isRepeated: isRepeated)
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
