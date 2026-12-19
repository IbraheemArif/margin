import AppKit
import MarginCore

/// The menu that opens under the pointer. It has what the menu bar has for the thing that was
/// clicked, and nothing that can only be found here.
@MainActor
enum DeskMenu {
  static func menu(for model: DocumentModel, at point: DeskPoint) -> NSMenu {
    let menu = NSMenu()
    if let mark = model.selected?.mark {
      if case .text = mark.kind {
        menu.add("Edit Text") { model.editText(mark.id) }
      }
      if mark.isBlackout {
        menu.add("Put Back") { model.putBack(mark.id) }
      } else {
        menu.add("Duplicate") { model.duplicateSelected() }
        menu.add("Delete") { model.deleteSelected() }
      }
      menu.addItem(.separator())
    } else if model.selectedMarks.count > 1 {
      menu.add("Duplicate") { model.duplicateSelected() }
      menu.add("Delete") { model.deleteSelected() }
      menu.addItem(.separator())
    }
    addPageItems(to: menu, model, [point.page.id])
    return menu
  }

  static func addPageItems(to menu: NSMenu, _ model: DocumentModel, _ pages: [Page.ID]) {
    let isOne = pages.count == 1
    menu.add(isOne ? "Turn Page Right" : "Turn Pages Right") { model.turnPages(pages) }
    menu.add(isOne ? "Turn Page Left" : "Turn Pages Left") {
      model.turnPages(pages, by: QuarterTurn(3))
    }
    menu.add(isOne ? "Hold Back Page" : "Hold Back Pages") { model.holdBack(pages) }
      .isEnabled = pages.count < model.packet.pages.count
  }
}

extension NSMenu {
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
