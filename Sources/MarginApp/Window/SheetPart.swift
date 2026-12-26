import AppKit
import MarginUI
import SwiftUI

/// Our own sheets with the veil behind them, over the whole window.
struct SheetPart: View {
  let state: WindowState
  let person: Person
  let place: () -> DeskPlace?
  let onPassword: (URL, String) -> Void
  let onCancelOpening: () -> Void
  let onContinue: (_ id: String, _ always: Bool) -> Void
  let onFresh: (_ always: Bool) -> Void
  let onShare: (NSView?) -> Void
  let onSave: () -> Void
  let onSaveInFolder: () -> Void
  /// Somebody wants one folder for finished PDFs.
  let onFolder: () -> Void
  let onEachTime: () -> Void
  /// The quiet line in the last look: the question about one folder once more.
  let onAskFolder: () -> Void
  let onPrint: () -> Void
  let onForget: () -> Void

  @Themed private var theme

  var body: some View {
    ZStack {
      if case .locked(let url, let isWrong, let isOpening) = state.phase {
        PasswordSheet(
          name: url.title, isWrong: isWrong, isOpening: isOpening,
          onOpen: { onPassword(url, $0) }, onCancel: onCancelOpening
        )
        .transition(theme.arrival(y: 8))
      }
      if case .offering(let offers, let isOpening) = state.phase {
        AgainSheet(
          offers: offers, isOpening: isOpening, onContinue: onContinue, onFresh: onFresh, onClose: onCancelOpening
        )
        .transition(theme.arrival(y: 8))
      }
      if let model = state.model, let sheet = model.sheet {
        Veil(isClear: sheet.isLook) { if !model.hasInkInSight { model.leaveSheet() } }
          .transition(.opacity)
        card(sheet, model)
          .disabled(model.asksForFolder)
          .accessibilityHidden(model.asksForFolder)
        if model.asksForFolder {
          Veil { model.asksForFolder = false }
            .transition(.opacity)
          FolderSheet(onUse: onFolder, onEachTime: onEachTime) { model.asksForFolder = false }
            .transition(theme.arrival(y: 8))
        }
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
    .animation(theme.animation(.slip), value: state.model?.asksForFolder)
    .animation(theme.animation(.slip), value: state.phase)
    .animation(theme.animation(.slip), value: state.forgetting)
  }

  @ViewBuilder private func card(_ sheet: DocumentSheet, _ model: DocumentModel) -> some View {
    switch sheet {
    case .lastLook(let look):
      let place = LookPlace(
        beside: place(), isOverPages: model.gridIsOpen, under: state.deskTop, in: state.size)
      LastLook(
        margin: place.margin, paperTop: place.paperTop, above: place.above, state: look, aim: model.aim,
        progress: model.lookProgress,
        lines: model.lookLines, name: model.naming.map(LookName.init), problem: model.lookProblem,
        isSaving: model.isSaving, saysSaving: model.saysSaving,
        folder: Settled.finished.folder?.name, asksEachTime: Settled.finished.asksEachTime, onAskFolder: onAskFolder,
        onSend: onShare, onSave: onSave, onSaveInFolder: onSaveInFolder,
        onPrint: onPrint, onRetry: { model.send() },
        onName: { model.nameCopy($0) }, onStep: { model.goOn(with: $0) }, onClose: { model.leaveSheet() }
      )
      .frame(height: place.frame.height)
      .offset(x: place.frame.minX, y: place.frame.minY)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      // It comes from the paper, as the margin does.
      .transition(theme.arrival(x: -8))
    case .signature, .whoSigns:
      SignatureSheet(question: question(sheet, model), pad: pad(sheet, model))
        .transition(theme.arrival(y: 8))
    case .forget:
      ForgetSheet(
        request: .document(name: model.name, isOpen: true, otherWork: model.otherWork), onForget: onForget
      ) {
        model.closeSheet()
      }
      .transition(theme.arrival(y: 8))
    case .revert:
      let words = model.revertWords
      RevertSheet(question: words.title, goes: words.detail ?? "", onRevert: { model.revert() }) {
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

extension SheetPart {
  /// Nil for the pad, and as well if nothing is kept any more that could be chosen.
  private func question(_ sheet: DocumentSheet, _ model: DocumentModel) -> WhoSignsQuestion? {
    guard case .whoSigns(let question) = sheet, !person.signatures.isEmpty else { return nil }
    return WhoSignsQuestion(
      id: question.id, reason: model.words(for: question.reason), choices: model.signaturesToChoose(question),
      isSomebodyNew: model.isSomebodyNew(question),
      onChoose: { if let id = UUID(uuidString: $0) { model.signHere(with: id) } },
      onDraw: { model.drawForQuestion() }, onClose: { model.closeSheet() })
  }

  private func pad(_ sheet: DocumentSheet, _ model: DocumentModel) -> SignaturePad {
    // Whoever comes from the question has seen those that are kept, and none of them was right.
    let isForLine = if case .signature(nil) = sheet { false } else { true }
    let kept = person.signatures.map { KeptSignature(id: $0.id.uuidString, strokes: $0.strokes) }
    return SignaturePad(
      ink: model.padInk, kept: isForLine && !person.isFull ? [] : kept, isAnother: !kept.isEmpty,
      goal: model.goalOfPad, lasts: model.engines.keeper.lasts,
      most: person.isFull ? Person.mostSignatures : nil,
      onInk: { model.padInk = $0 },
      onKeep: { model.keepSignature($0) },
      onUse: { if let id = UUID(uuidString: $0) { model.useSignature(id) } },
      onDelete: { if let id = UUID(uuidString: $0) { person.delete(id) } },
      onClose: { model.closeSheet() })
  }
}

/// Where the last look lies: where the margin does, with its left edge at the paper's right edge and its top level with
/// the first page at rest. Where there is no room beside the paper, it stands at the right edge of the window from the
/// bars to the foot, as the margin does then, and the paper ends where it begins.
struct LookPlace: Equatable {
  let frame: CGRect
  /// How wide the margin is in this window.
  let margin: CGFloat
  /// Where the paper beside it begins, from the top of what lies on it.
  let paperTop: CGFloat
  /// If it stands alone, how much higher than what lies on it it begins.
  let above: CGFloat?

  private static let edge: CGFloat = 12

  /// - Parameter isOverPages: All pages are seen at a glance, and make room for it at the right edge.
  @MainActor
  init(beside place: DeskPlace?, isOverPages: Bool = false, under bars: CGFloat, in window: CGSize) {
    self.init(
      paperRight: (place?.left ?? 0) + (place?.marginLeft ?? window.width),
      margin: place?.marginWidth ?? Measure.margin, stands: isOverPages || (place?.aside ?? 0) > 0,
      paperTop: place?.paperTop ?? 0, scroll: place?.scroll ?? 0, under: bars, in: window)
  }

  /// - Parameters:
  ///   - stands: There is no room beside the paper, which ends at `paperRight` for it.
  ///   - paperTop: From the bars to the first page before anybody scrolls.
  ///   - scroll: The point of the document at the top of the desk.
  init(
    paperRight: CGFloat, margin: CGFloat, stands: Bool = false, paperTop: CGFloat, scroll: CGFloat, under bars: CGFloat,
    in window: CGSize
  ) {
    let width = min(LastLook.width(besideMargin: margin), window.width - 2 * Self.edge)
    let top = bars + paperTop
    if stands {
      frame = CGRect(
        x: window.width - width, y: bars, width: width, height: max(window.height - bars, 0))
    } else {
      frame = CGRect(
        x: max(min(paperRight, window.width - Self.edge - width), Self.edge), y: top, width: width,
        height: max(window.height - Measure.marginFoot - top, 0))
    }
    self.margin = margin
    self.paperTop = -(scroll + paperTop)
    above = stands ? paperTop : nil
  }
}

extension DocumentSheet {
  var isLook: Bool { if case .lastLook = self { true } else { false } }

  /// The last look stays the same one while its state changes.
  fileprivate var kind: Int {
    switch self {
    case .lastLook: 0
    // The question turns into the pad without closing.
    case .signature, .whoSigns: 1
    case .forget: 2
    case .goToPage: 3
    case .revert: 4
    }
  }
}
