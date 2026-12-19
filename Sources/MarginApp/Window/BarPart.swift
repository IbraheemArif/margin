import MarginUI
import SwiftUI

/// The bar, for whatever the window shows.
struct BarPart: View {
  let state: WindowState
  let status: String
  let zoom: () -> DeskPlace?
  let onZoom: (Double) -> Void
  let onFit: (ZoomFit) -> Void

  var body: some View {
    let model = state.model
    TitleBar(
      document: model.map { BarDocument(name: $0.name, status: status) },
      leading: state.isFullScreen ? 20 : Measure.barLeading,
      find: Binding {
        model?.find ?? FindState()
      } set: {
        model?.setFind($0)
      },
      zoom: Binding {
        zoom()?.zoom ?? 1
      } set: {
        onZoom($0)
      },
      onFit: onFit, onFindStep: { model?.findStep($0) }, onSend: { model?.send(aim: .send) }
    )
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

/// The empty window, and what it says while a file is read.
struct EmptyPart: View {
  let state: WindowState
  let onOpen: () -> Void
  let onOpenRecent: (String) -> Void
  let onDrop: ([NSItemProvider]) -> Bool
  let onMessage: () -> Void

  var body: some View {
    ZStack {
      DeskGround()
      switch state.phase {
      case .empty, .document:
        EmptyWindow(
          recents: state.recents, accepts: DroppedFiles.kinds, onOpen: onOpen,
          onOpenRecent: onOpenRecent, onDrop: onDrop)
      case .opening(let name): OpeningNotice(name: name)
      case .locked: Color.clear
      }
    }
    .marginMessage(
      Binding {
        state.message
      } set: {
        state.message = $0
      }
    ) { _ in onMessage() }
  }
}

/// Appears only when a file takes longer to read than anyone would notice.
private struct OpeningNotice: View {
  let name: String
  @State private var isLate = false
  @Themed private var theme

  var body: some View {
    Text("Opening \(name)")
      .font(theme.font(.lead))
      .foregroundStyle(theme.soft.color)
      .opacity(isLate ? 1 : 0)
      .task {
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation(theme.animation(.hover)) { isLate = true }
      }
  }
}

/// Our own sheets with the veil behind them, over the whole window.
struct SheetPart: View {
  let state: WindowState
  let person: Person
  let onPassword: (URL, String) -> Void
  let onCancelPassword: () -> Void
  let onShare: () -> Void
  let onSave: () -> Void
  let onPrint: () -> Void
  let onForget: (DocumentModel) -> Void

  @Themed private var theme

  var body: some View {
    ZStack {
      if case .locked(let url, let isWrong, let isOpening) = state.phase {
        PasswordSheet(
          name: url.lastPathComponent, isWrong: isWrong, isOpening: isOpening,
          onOpen: { onPassword(url, $0) }, onCancel: onCancelPassword
        )
        .transition(theme.arrival(y: 8))
      }
      if let model = state.model, let sheet = model.sheet {
        Veil { model.closeSheet() }
          .transition(.opacity)
        card(sheet, model)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(theme.animation(.slip), value: state.model?.sheet?.kind)
    .animation(theme.animation(.slip), value: state.phase)
  }

  @ViewBuilder private func card(_ sheet: DocumentSheet, _ model: DocumentModel) -> some View {
    switch sheet {
    case .lastLook(let look):
      LastLook(
        state: look, aim: model.aim, onSend: onShare, onSave: onSave, onPrint: onPrint,
        onRetry: { model.send() }, onClose: { model.closeSheet() }
      )
      .padding(.top, Measure.bar + 6)
      .padding(.trailing, 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      .transition(LastLook.transition(theme))
    case .signature:
      SignaturePad(
        kept: person.signatures.map { KeptSignature(id: $0.id.uuidString, strokes: $0.strokes) },
        onKeep: { model.keepSignature($0) },
        onUse: { if let id = UUID(uuidString: $0) { model.useSignature(id) } },
        onDelete: { if let id = UUID(uuidString: $0) { person.delete(id) } },
        onClose: { model.closeSheet() }
      )
      .transition(theme.arrival(y: 8))
    case .forget:
      ForgetSheet(request: .document(name: model.name)) {
        onForget(model)
      } onCancel: {
        model.closeSheet()
      }
      .transition(theme.arrival(y: 8))
    case .goToPage:
      GoToPageSheet(
        current: (model.currentPage.flatMap { model.packet.index(of: $0) } ?? 0) + 1,
        count: model.packet.pages.count, onGo: { model.goToPage(number: $0) },
        onCancel: { model.closeSheet() }
      )
      .transition(theme.arrival(y: 8))
    }
  }
}

extension DocumentSheet {
  /// The slip stays the same slip while its state changes.
  fileprivate var kind: Int {
    switch self {
    case .lastLook: 0
    case .signature: 1
    case .forget: 2
    case .goToPage: 3
    }
  }
}
