import MarginUI
import SwiftUI

/// The empty window, and what it says while a file is read.
struct EmptyPart: View {
  let state: WindowState
  let onOpen: () -> Void
  let onPractice: () -> Void
  let onOpenRecent: (String) -> Void
  let onDrop: ([NSItemProvider]) -> Bool
  let onCancel: () -> Void

  var body: some View {
    ZStack {
      DeskGround()
      switch state.phase {
      case .empty, .document:
        EmptyWindow(
          recents: state.recents, offersPractice: state.knowsRecents,
          practicePicture: state.recents.isEmpty ? PracticePage.picture.map(Image.init(nsImage:)) : nil,
          accepts: DroppedFiles.kinds, onOpen: onOpen, onPractice: onPractice, onOpenRecent: onOpenRecent,
          onDrop: onDrop)
      case .opening(let name): OpeningNotice(name: name, onCancel: onCancel)
      case .locked, .offering: Color.clear
      }
    }
    .marginMessage(state.shown) { state.messages.end($0.id, $1) }
  }
}

/// Appears only when a file takes longer to read than anyone would notice. A disk that sleeps or doesn't answer can take
/// any time, so there is a way out.
private struct OpeningNotice: View {
  let name: String
  let onCancel: () -> Void
  @State private var isLate = false
  @Themed private var theme

  var body: some View {
    VStack(spacing: 18) {
      Text(Words.current.empty.opening(name))
        .font(theme.font(.lead))
        .foregroundStyle(theme.soft.color)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(name)
      MarginButton(Words.current.general.cancel, kind: .outlineOnGreen, action: onCancel)
    }
    .frame(maxWidth: 560)
    .padding(.horizontal, 40)
    .opacity(isLate ? 1 : 0)
    .task {
      try? await Task.sleep(for: .milliseconds(400))
      withAnimation(theme.animation(.hover)) { isLate = true }
    }
  }
}
