import AppKit
import MarginUI
import SwiftUI

/// The title bar, for whatever the window shows.
struct BarPart: View {
  let state: WindowState
  let desk: () -> DeskController?
  /// Sends what an item of the menu bar would.
  let onCommand: (Selector) -> Void
  /// What the menu under *Saved* has.
  let onStanding: () async -> [StandingLine]
  let onView: (_ middle: CGFloat) -> Void
  /// The keyboard was in the bar for a moment, and can go back.
  let onTyped: () -> Void

  var body: some View {
    let model = state.model
    TitleBar(
      // What was only opened and read isn't anybody's work, also if the place is remembered.
      document: model.map {
        BarDocument(
          name: $0.name, status: $0.saver.standing == .kept && !$0.hasWork ? "" : $0.saver.status,
          isAtRisk: $0.saver.standing == .failed || !$0.saver.lasts, sendIsMain: $0.picking == nil)
      },
      window: state.size, leading: state.isFullScreen ? 12 : Measure.barLeading,
      find: Binding {
        model?.find ?? FindState()
      } set: {
        model?.setFind($0)
      },
      zoom: SizeOfPages {
        desk()?.place.zoom ?? 1
      } set: {
        desk()?.dragSize(to: $0)
      },
      fitted: { desk()?.fitted }, page: { page }, undo: state.undo, redo: state.redo,
      pagesAreOpen: model?.pagesAreSeen ?? true, marginIsOpen: model?.marginIsOpen ?? true,
      cardIsOpen: state.card != nil, actions: actions
    )
    .frame(maxHeight: .infinity, alignment: .top)
    .accessibilityHidden(state.isCovered)
  }

  private var page: BarPage? {
    guard let model = state.model, let number = model.currentPage.flatMap({ model.packet.index(of: $0) }) else {
      return nil
    }
    return BarPage(
      number + 1, of: model.packet.pages.count, isAlone: model.isPaged, isEnabled: !model.gridIsOpen)
  }

  private var actions: BarActions {
    var actions = BarActions()
    actions.undo = { onCommand(#selector(DocumentWindow.undo(_:))) }
    actions.redo = { onCommand(#selector(DocumentWindow.redo(_:))) }
    actions.standing = onStanding
    actions.pages = { onCommand(#selector(DocumentWindowController.switchPages(_:))) }
    actions.margin = { onCommand(#selector(DocumentWindowController.switchMargin(_:))) }
    actions.view = onView
    actions.viewIsAt = {
      state.viewIsAt = $0
      // It stays under its sign when the window gets another size.
      if state.card != nil { state.card = $0 }
    }
    actions.goToPage = { onCommand(#selector(DocumentWindowController.askForPage(_:))) }
    actions.pageStep = {
      onCommand(
        $0 == .next
          ? #selector(DocumentWindowController.nextPage(_:)) : #selector(DocumentWindowController.previousPage(_:)))
    }
    actions.zoom = { desk()?.show($0) }
    actions.zoomDragged = { desk()?.endSizeDrag() }
    actions.typed = onTyped
    actions.findStep = { state.model?.findStep($0) }
    actions.print = { onCommand(#selector(DocumentWindowController.printDocument(_:))) }
    actions.save = { onCommand(#selector(DocumentWindowController.saveCopy(_:))) }
    actions.send = { onCommand(#selector(DocumentWindowController.sendCopy(_:))) }
    return actions
  }
}
