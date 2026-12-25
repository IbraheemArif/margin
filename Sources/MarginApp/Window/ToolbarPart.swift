import MarginUI
import SwiftUI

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
