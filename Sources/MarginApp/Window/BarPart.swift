import AppKit
import MarginUI
import SwiftUI

/// The bar, for whatever the window shows.
struct BarPart: View {
  let state: WindowState
  let desk: () -> DeskController?
  let onLens: () -> Void
  let onCard: (BarCard, _ middle: CGFloat) -> Void
  /// The keyboard was in the bar for a moment, and can go back.
  let onTyped: () -> Void

  var body: some View {
    let model = state.model
    TitleBar(
      // What was only opened and read isn't anybody's work, also if the place is remembered.
      document: model.map {
        BarDocument(name: $0.name, status: $0.saver.standing == .kept && !$0.hasWork ? "" : $0.saver.status)
      },
      leading: state.isFullScreen ? 20 : Measure.barLeading,
      find: Binding {
        model?.find ?? FindState()
      } set: {
        model?.setFind($0)
      },
      zoom: Binding {
        desk()?.place.zoom ?? 1
      } set: {
        desk()?.dragSize(to: $0)
      },
      fitted: { desk()?.fitted },
      card: state.card?.card, onCard: onCard,
      onWord: {
        state.words[$0] = $1
        // It stays under its word when the window gets another size.
        if state.card?.card == $0 { state.card?.middle = $1 }
      },
      hasLens: desk()?.place.hasLens ?? false, onLens: onLens, onZoom: { desk()?.show($0) },
      onZoomDragged: { desk()?.endSizeDrag() }, onTyped: onTyped,
      onFindStep: { model?.findStep($0) }, onSend: { model?.send(aim: .send) }
    )
    .frame(maxHeight: .infinity, alignment: .top)
  }
}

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
          recents: state.recents, offersPractice: state.knowsRecents, accepts: DroppedFiles.kinds, onOpen: onOpen,
          onPractice: onPractice,
          onOpenRecent: onOpenRecent, onDrop: onDrop)
      case .opening(let name): OpeningNotice(name: name, onCancel: onCancel)
      case .locked: Color.clear
      }
    }
    .marginMessage(state.message) { _, answer in state.endMessage(answer) }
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

/// Our own sheets with the veil behind them, over the whole window.
struct SheetPart: View {
  let state: WindowState
  let person: Person
  let onPassword: (URL, String) -> Void
  let onCancelPassword: () -> Void
  let onShare: (NSView?) -> Void
  let onSave: () -> Void
  let onPrint: () -> Void
  let onForget: () -> Void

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
        Veil { if !model.hasInk { model.leaveSheet() } }
          .transition(.opacity)
        card(sheet, model)
      }
      if let document = state.forgetting {
        Veil { state.forgetting = nil }
          .transition(.opacity)
        ForgetSheet(request: document.request, onForget: onForget) {
          state.forgetting = nil
        }
        .transition(theme.arrival(y: 8))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(theme.animation(.slip), value: state.model?.sheet?.kind)
    .animation(theme.animation(.slip), value: state.phase)
    .animation(theme.animation(.slip), value: state.forgetting)
  }

  @ViewBuilder private func card(_ sheet: DocumentSheet, _ model: DocumentModel) -> some View {
    switch sheet {
    case .lastLook(let look):
      LastLook(
        state: look, aim: model.aim, progress: model.lookProgress, lines: model.lookLines,
        problem: model.lookProblem, isSaving: model.isSaving, onSend: onShare, onSave: onSave, onPrint: onPrint,
        onRetry: { model.send() }, onClose: { model.leaveSheet() }
      )
      .padding(.top, Measure.bar + 6)
      .padding([.trailing, .bottom], 12)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
      .transition(LastLook.transition(theme))
    case .signature:
      SignaturePad(
        ink: model.padInk,
        kept: person.signatures.map { KeptSignature(id: $0.id.uuidString, strokes: $0.strokes) },
        most: person.isFull ? Person.mostSignatures : nil,
        onInk: { model.padInk = $0 },
        onKeep: { model.keepSignature($0) },
        onUse: { if let id = UUID(uuidString: $0) { model.useSignature(id) } },
        onDelete: { if let id = UUID(uuidString: $0) { person.delete(id) } },
        onClose: { model.closeSheet() }
      )
      .transition(theme.arrival(y: 8))
    case .forget:
      ForgetSheet(
        request: .document(name: model.name, isOpen: true, otherWork: model.otherWork), onForget: onForget
      ) {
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
