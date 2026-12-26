import MarginUI
import SwiftUI

/// The column of saved things.
struct YoursPart: View {
  let model: DocumentModel

  var body: some View {
    SavedColumn(
      things: model.savedThings, carried: model.carried, isOpen: model.yoursIsOpen,
      onTake: { model.takeSaved($0) },
      onDrag: { id in
        model.dragged = id
        let value = model.savedThings.first { $0.id == id }?.value ?? ""
        return NSItemProvider(object: (value.isEmpty ? " " : value) as NSString)
      },
      onSign: { model.askForSignature() },
      onEdit: { NSApplication.shared.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) },
      onClose: { model.switchYours() })
  }
}
