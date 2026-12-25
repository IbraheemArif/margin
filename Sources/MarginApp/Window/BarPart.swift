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
          isAtRisk: $0.saver.standing == .failed)
      },
      window: state.size, leading: state.isFullScreen ? 12 : Measure.barLeading,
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
      fitted: { desk()?.fitted }, undo: state.undo, redo: state.redo,
      pagesAreOpen: model?.pagesAreSeen ?? true, marginIsOpen: model?.marginIsOpen ?? true,
      cardIsOpen: state.card != nil, actions: actions
    )
    .frame(maxHeight: .infinity, alignment: .top)
    .accessibilityHidden(state.isCovered)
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

/// The toolbar under it, for the document that is open.
struct ToolbarPart: View {
  let state: WindowState
  @State private var press = DoublePress()
  @Themed private var theme

  var body: some View {
    VStack(spacing: 0) {
      if let model = state.model, let measure = state.toolbar {
        let told = model.toldTool
        Toolbar(
          measure, lit: model.litPlace, yoursIsOpen: model.yoursIsOpen, hint: Self.hint(for: model),
          // The tool in hand has nothing to say while pages are picked or numbered.
          hasOptions: model.picking == nil
            && (isAsked(model) || model.labels == nil && ToolOptionsRow.isFor(told))
        ) { place in
          // A second press puts it down again, but not the second one of a double click.
          if !press.isSecond(on: place) { model.press(place) }
        } options: {
          options(told, model)
        }
      }
    }
    .onChange(of: theme.textScale, initial: true) { state.textScale = $1 }
    .accessibilityHidden(state.isCovered)
  }

  /// Whether the app asks something in the place of the options.
  private func isAsked(_ model: DocumentModel) -> Bool {
    model.cropping != nil || model.hiding != nil && !model.marginIsOpen
  }

  /// The few words at the end of the row under the toolbar.
  static func hint(for model: DocumentModel) -> String? {
    if model.picking != nil { return Words.current.picking.hint }
    if model.cropping != nil || model.hiding?.progress != nil { return nil }
    if model.hiding?.choice?.findings.isEmpty == true { return nil }
    switch model.labels?.kind {
    case .numbers: return Words.current.labels.numbersHint
    case .watermark: return Words.current.labels.watermarkHint
    case nil:
      if model.litTool == .sign, model.signers.asksWhose { return Words.current.tools.whoseLine }
      return Words.current.tools.hints(model.litTool)
    }
  }

  @ViewBuilder private func options(_ tool: ToolbarTool, _ model: DocumentModel) -> some View {
    if model.cropping != nil {
      CropBar(pages: model.packet.pages.count) {
        model.crop(isEverywhere: $0)
      } onCancel: {
        model.endCropping()
      }
    } else if let hiding = model.hiding, !model.marginIsOpen {
      HidingBar(
        kinds: PrivateKind.allCases.compactMap { kind in
          hiding.choice.flatMap { choice in
            choice.findings.kinds[kind].map {
              HidingBar.Kind(kind, count: $0.count, isOn: choice.tick(of: kind) != .none)
            }
          }
        }, chosen: hiding.choice?.chosen, progress: hiding.progress, isGoing: hiding.isGoing,
        onKind: { model.toggleHiding($0) },
        onHide: { model.hideWhatWasFound() }, onCancel: { model.endHiding() })
    } else {
      ToolOptionsRow(
        tool: tool,
        options: Binding {
          model.options
        } set: {
          model.setOptions($0)
        }, swatches: model.swatches, shown: model.shownOptions, signature: model.nextSignature,
        stamp: model.lastStamp, onSignature: { model.askForSignature() }, onStamp: { model.takeStamp($0) })
    }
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
          name: url.lastPathComponent, isWrong: isWrong, isOpening: isOpening,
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
        Veil(isClear: sheet.isLook) { if !model.hasInk { model.leaveSheet() } }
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
      let place = LookPlace(beside: place(), under: state.deskTop, in: state.size)
      LastLook(
        margin: place.margin, paperTop: place.paperTop, above: place.above, state: look, aim: model.aim,
        progress: model.lookProgress,
        lines: model.lookLines, name: model.naming.map(LookName.init), problem: model.lookProblem,
        isSaving: model.isSaving, saysSaving: model.saysSaving,
        folder: Settled.finished.folder?.name, asksEachTime: Settled.finished.asksEachTime, onAskFolder: onAskFolder,
        onSend: onShare, onSave: onSave, onSaveInFolder: onSaveInFolder,
        onPrint: onPrint, onRetry: { model.send() },
        onName: { model.nameCopy($0) }, onShow: { model.showProblem() }, onClose: { model.leaveSheet() }
      )
      .frame(height: place.frame.height)
      .offset(x: place.frame.minX, y: place.frame.minY)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      // It comes from the paper, as the margin does.
      .transition(theme.arrival(x: -8))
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

  @MainActor
  init(beside place: DeskPlace?, under bars: CGFloat, in window: CGSize) {
    self.init(
      paperRight: (place?.left ?? 0) + (place?.marginLeft ?? window.width),
      margin: place?.marginWidth ?? Measure.margin, stands: (place?.aside ?? 0) > 0,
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
    case .signature: 1
    case .forget: 2
    case .goToPage: 3
    case .revert: 4
    }
  }
}
