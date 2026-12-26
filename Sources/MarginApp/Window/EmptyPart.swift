import MarginUI
import SwiftUI

/// The empty window, also while a file is read and while the saved work doesn't open.
struct EmptyPart: View {
  let state: WindowState
  let onOpen: () -> Void
  let onPractice: () -> Void
  let onOpenRecent: (String) -> Void
  let onDrop: ([NSItemProvider]) -> Bool
  let onCancel: () -> Void

  /// The folder has been seen here. A window that was made for a file only shows it if that takes long.
  @State private var hasLain = false
  /// A file takes longer to read than anyone would notice. A disk that sleeps or doesn't answer can take any time, so
  /// there is a way out.
  @State private var isLate = false
  @Themed private var theme

  var body: some View {
    ZStack {
      DeskGround()
      switch state.phase {
      case .locked, .offering: Color.clear
      case .empty, .document: folder(opening: nil)
      case .opening(let name): if hasLain || isLate { folder(opening: isLate ? name : nil) }
      }
    }
    .animation(theme.animation(.hover), value: isLate)
    .onChange(of: state.phase, initial: true) { _, phase in if phase == .empty { hasLain = true } }
    .task(id: state.isOpening) {
      isLate = false
      guard state.isOpening else { return }
      try? await Task.sleep(for: .milliseconds(400))
      if !Task.isCancelled { isLate = true }
    }
    .marginMessage(state.messages.shownBesideStore?.message) { state.messages.end($0.id, $1) }
  }

  private func folder(opening name: String?) -> some View {
    EmptyWindow(
      recents: state.recents, offersPractice: offersPractice,
      practicePicture: state.recents.isEmpty ? PracticePage.picture.map(Image.init(nsImage:)) : nil,
      accepts: DroppedFiles.kinds, opening: name, trouble: trouble, onOpen: onOpen, onPractice: onPractice,
      onOpenRecent: onOpenRecent, onCancel: onCancel, onDrop: onDrop)
  }

  /// Whoever has the practice form among their documents needs no second way to it.
  private var offersPractice: Bool {
    state.knowsRecents && !state.recents.contains { $0.name == Words.current.empty.practiceName }
  }

  private var trouble: EmptyWindow.Trouble? {
    guard let notice = state.messages.store, let words = notice.atHome else { return nil }
    return EmptyWindow.Trouble(
      title: words.title, detail: words.detail ?? "", button: notice.message.action,
      isMain: notice.message.action == Words.current.keeping.tryAgain, isTried: state.messages.storeIsTried
    ) { state.messages.answerStore() }
  }
}
