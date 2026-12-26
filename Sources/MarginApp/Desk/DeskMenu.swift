import AppKit
import MarginCore
import MarginUI

/// The menu that opens under the pointer. It has what the menu bar has for the thing that was
/// clicked, and nothing that can only be found here.
@MainActor
enum DeskMenu {
  /// - Parameter highlight: The one that lies on the words that are selected.
  static func menu(
    for model: DocumentModel, at point: DeskPoint, highlight: Mark.ID? = nil
  ) -> NSMenu {
    let words = Words.current.menus
    let menu = NSMenu()
    if let highlight {
      menu.add(words.deleteHighlight) { model.delete([highlight]) }
      menu.addItem(.separator())
    } else if let mark = model.selected?.mark {
      if case .text = mark.kind {
        menu.add(words.edit) { model.editText(mark.id) }
      }
      if mark.isBlackout {
        menu.add(words.putBack) { model.putBack(mark.id) }
      } else {
        if mark.canBeMoved { menu.add(words.duplicate) { model.duplicateSelected() } }
        menu.add(words.delete) { model.deleteSelected() }
      }
      menu.addItem(.separator())
    } else if model.selectedMarks.count > 1 {
      if !model.movableMarks.isEmpty { menu.add(words.duplicate) { model.duplicateSelected() } }
      menu.add(words.delete) { model.deleteSelectedInSight() }
      menu.addItem(.separator())
    }
    addPageItems(to: menu, model, [point.page.id])
    return menu
  }

  /// Over everything else, because the click was on the blank.
  static func addBlankItem(for place: BlankPlace, to menu: NSMenu, _ model: DocumentModel) {
    let items = NSMenu()
    items.add(Words.current.menus.notABlank) { [weak model] in model?.ignore(place) }
    items.addItem(.separator())
    menu.insert(items)
  }

  static func addPageItems(to menu: NSMenu, _ model: DocumentModel, _ pages: [Page.ID]) {
    let words = Words.current.menus
    menu.add(words.turnRight(pages.count)) { model.turnPages(pages) }
    menu.add(words.turnLeft(pages.count)) { model.turnPages(pages, by: QuarterTurn(3)) }
    menu.add(words.leaveOut(pages.count)) { model.holdBack(pages) }
      .isEnabled = pages.count < model.packet.pages.count
    menu.add(words.deletePages(pages.count)) { model.delete(pages: pages) }
      .isEnabled = pages.count < model.packet.pages.count
    menu.add(words.addBlankPage) { model.insertBlankPage(after: pages.last) }
  }
}

extension NSMenu {
  /// Puts the items of another menu over the ones that are there.
  func insert(_ other: NSMenu) {
    for (index, item) in other.items.enumerated() {
      other.removeItem(item)
      insertItem(item, at: index)
    }
  }

  @discardableResult
  func add(_ title: String, _ action: @escaping () -> Void) -> NSMenuItem {
    autoenablesItems = false
    let item = ActionMenuItem(title, action)
    addItem(item)
    return item
  }
}

/// A menu item that knows what to do by itself.
final class ActionMenuItem: NSMenuItem {
  private let perform: () -> Void

  init(_ title: String, _ action: @escaping () -> Void) {
    perform = action
    super.init(title: title, action: #selector(choose), keyEquivalent: "")
    target = self
  }

  @available(*, unavailable)
  required init(coder: NSCoder) { fatalError("Menus here are never read from a file.") }

  @objc private func choose() { perform() }
}
