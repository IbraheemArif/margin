import MarginCore
import MarginUI

// All pages at a glance, worked with the keys: where they are there, and which pages they have chosen.

/// Where the keys are while all pages are shown at a glance.
struct GridHand: Equatable {
  var page: Page.ID?
  /// Where choosing a row of pages began.
  var anchor: Page.ID?
  /// A key has moved it. Whoever only has the pointer needs no second frame beside the one round the page in view.
  var isSeen = false
}

extension DocumentModel {
  func toggleGrid() {
    endTyping()
    gridIsOpen.toggle()
  }

  /// Goes there, and puts the pages away again.
  func goFromGrid(to page: Page.ID?) {
    gridIsOpen = false
    if let page { go(to: page) }
  }

  /// Escape there: first it lets go of the pages that are chosen. Pages that are picked for a new PDF have *None* for that.
  func escapeGrid() {
    if selectedPages.isEmpty { gridIsOpen = false } else { select(pages: []) }
  }

  /// What is asked for now is about the document itself, and nobody could see it under all the pages.
  func leaveGrid() { if gridIsOpen { gridIsOpen = false } }

  /// Chooses a page, or a row of them. The keys go on from there.
  func chooseInGrid(_ id: Page.ID, _ click: PageSelection.Click) {
    if picking != nil {
      gridHand.page = id
      return pickPage(id, isRow: click == .extend)
    }
    let start = (selectedPages.isEmpty ? nil : gridHand.anchor) ?? gridHand.page ?? currentPage
    select(
      pages: PageSelection.clicked(
        id, click, in: packet.pages.map(\.id), selection: selectedPages, anchor: click == .extend ? start : nil))
    gridHand.anchor = click == .extend ? start : id
    gridHand.page = id
  }

  /// - Parameter columns: How many pages lie side by side.
  func pressInGrid(_ key: PageKey, columns: Int) {
    gridHand.isSeen = true
    let pages = gridPages.map(\.id)
    switch key {
    case .all: if picking == nil { select(pages: Set(pages)) } else { pickAll() }
    // The document stays as it is while pages are picked.
    case .move(let step): if picking == nil { moveChosenPages(by: step) }
    case .go(let step), .extend(let step):
      guard let here = gridHand.page.flatMap({ pages.firstIndex(of: $0) }) else { return }
      var next = here + step
      if abs(step) >= pages.count || abs(step) == 1 {
        next = min(max(next, 0), pages.count - 1)
      } else if next >= pages.count, here / columns < (pages.count - 1) / columns {
        // The last row isn't full, and there is nothing right under this page.
        next = pages.count - 1
      }
      guard pages.indices.contains(next) else { return }
      if case .extend = key { chooseInGrid(pages[next], .extend) } else { gridHand.page = pages[next] }
    }
  }

  /// Space: the page in hand is chosen, or isn't any more.
  func toggleInGrid() {
    gridHand.isSeen = true
    if let page = gridHand.page { chooseInGrid(page, .toggle) }
  }
}
