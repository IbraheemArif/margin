import AppKit
import SwiftUI

/// Selects what a field already says when it gets the keyboard, unless by a click. SwiftUI does so or doesn't, depending
/// on whether the words or the keyboard come first.
struct SelectsWhatIsThere: NSViewRepresentable {
  let hasFocus: Bool

  func makeCoordinator() -> Coordinator { Coordinator() }
  func makeNSView(context: Context) -> NSView { NSView() }

  func updateNSView(_ view: NSView, context: Context) {
    // One that is opened again while it still fades out is the same field.
    guard hasFocus else { return context.coordinator.isDone = false }
    guard !context.coordinator.isDone else { return }
    context.coordinator.isDone = true
    // A click puts the caret where it is meant.
    guard NSApp.currentEvent?.type != .leftMouseDown else { return }
    // The field editor is only there once this update is over.
    DispatchQueue.main.async { [weak view] in
      guard let editor = view?.window?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
      editor.selectAll(nil)
    }
  }

  @MainActor
  final class Coordinator {
    var isDone = false
  }
}
