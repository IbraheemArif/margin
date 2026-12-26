import MarginUI
import SwiftUI

struct MessagePart: View {
  let state: WindowState

  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .marginMessage(state.shown, most: state.shown == nil ? nil : most) { message, answer in
        let place = answer == .action ? state.messages.shown?.place : nil
        state.messages.end(message.id, answer)
        if let place { state.model?.look(at: place.page, place.area) }
      }
  }

  /// As wide as the paper that is seen without 12 at each side, so that no message covers the margin. Without anything
  /// beside the paper it may be wider than that.
  private var most: CGFloat? {
    guard let model = state.model, let place = (model.desk as? DeskController)?.place else { return nil }
    let desk = state.size.width - place.left
    let isBeside = model.marginIsOpen || model.sheet?.isLook == true
    // Pages that are being picked lie over all of it, and the message in the middle of them.
    let half =
      model.gridIsOpen
      ? state.size.width / 2
      : isBeside ? place.marginLeft - place.paperMiddle : min(place.paperMiddle, desk - place.paperMiddle)
    return min(max(2 * half - 24, Self.least), Self.widest)
  }

  /// Even if the pages are shown very small.
  private static let least: CGFloat = 340
  /// What `DocumentStage` gives it.
  private static let widest: CGFloat = 600
}
