import MarginUI
import SwiftUI

/// The toolbar under it, for the document that is open.
struct ToolbarPart: View {
  let state: WindowState
  @State private var press = DoublePress()
  @State private var removing = DoublePress()
  /// Goes up when the words of the page in view are there, because the options for text say how these are printed.
  @State private var read = 0
  @Themed private var theme

  var body: some View {
    VStack(spacing: 0) {
      if let model = state.model, let measure = state.toolbar {
        let told = model.toldTool
        let removal = removal(for: model)
        Toolbar(
          measure, lit: model.litPlace, yoursIsOpen: model.yoursIsOpen, hint: Self.hint(for: model),
          // The tool in hand has nothing to say while pages are picked or numbered.
          hasOptions: model.picking == nil
            && (isAsked(model) || model.labels == nil && (ToolOptionsRow.isFor(told) || removal != nil))
        ) { place in
          // A second press puts it down again, but not the second one of a double click.
          if !press.isSecond(on: place) { model.press(place) }
        } options: {
          options(told, model, removal)
        }
        .task(id: state.model.flatMap { $0.tool == .text ? $0.currentPage : nil }) { await readPage(of: model) }
      }
    }
    .onChange(of: theme.textScale, initial: true) { state.textScale = $1 }
    .accessibilityHidden(state.isCovered)
  }

  /// Whether the app asks something in the place of the options.
  private func isAsked(_ model: DocumentModel) -> Bool {
    model.cropping != nil || model.hiding != nil && !model.marginIsOpen
  }

  /// Nil while nothing is selected, and while something else is going on than looking after what is selected.
  private func removal(for model: DocumentModel) -> Removal? {
    guard model.picking == nil, model.cropping == nil, model.hiding == nil, model.labels == nil, model.typing == nil
    else { return nil }
    let marks = model.pickedMarks.map(\.mark)
    guard !marks.isEmpty else { return nil }
    return Removal(isPuttingBack: marks.allSatisfy(\.isBlackout)) {
      // The first press may only lead there, and the second one of a double click comes before anybody has looked.
      if !removing.isSecond() { model.deleteSelectedInSight() }
    }
  }

  /// Whoever leafs on hasn't come to a page yet.
  private func readPage(of model: DocumentModel) async {
    guard model.tool == .text, let page = model.currentPage.flatMap({ model.page($0) }),
      model.texts.text(on: page) == nil
    else { return }
    try? await Task.sleep(for: .milliseconds(150))
    guard !Task.isCancelled else { return }
    _ = await model.texts.text(of: page)
    if !Task.isCancelled { read += 1 }
  }

  /// The few words after the options in the row under the toolbar.
  static func hint(for model: DocumentModel) -> String? {
    if model.picking != nil { return Words.current.picking.hint }
    if model.hiding?.progress != nil { return nil }
    if model.hiding?.choice?.findings.isEmpty == true { return nil }
    // Whatever is in hand is for the paper, and that lies under all the pages.
    if model.gridIsOpen { return Words.current.pages.clickAmongAll(!model.selectedPages.isEmpty) }
    if model.cropping != nil { return Words.current.tools.moments(.cropping) }
    switch model.labels?.kind {
    case .numbers: return Words.current.labels.numbersHint
    case .watermark: return Words.current.labels.watermarkHint
    case nil:
      if let moment = moment(for: model) { return Words.current.tools.moments(moment) }
      if model.litTool == .sign, model.signers.asksWhose { return Words.current.tools.whoseLine }
      return Words.current.tools.hints(model.litTool)
    }
  }

  /// What is going on that says more than the tool in hand. In a blank it doesn't: there Tab goes on to the next one.
  private static func moment(for model: DocumentModel) -> ToolMoment? {
    guard model.hiding == nil else { return nil }
    if model.typing?.target == .text { return .typing }
    if (model.desk as? DeskController)?.place.hasLens == true { return .magnifier }
    let marks = model.pickedMarks.map(\.mark)
    if marks.count == 1, let mark = marks.first {
      return mark.highlight != nil ? .highlight : mark.canBeMoved && !mark.handles.isEmpty ? .selected : nil
    }
    if marks.count > 1 { return marks.allSatisfy(\.canBeMoved) ? .severalSelected : nil }
    if model.hasSelectedWords { return .words }
    return model.litTool == .select && model.known.totals.marked == 0 ? .nothingAdded : nil
  }

  @ViewBuilder private func options(_ tool: ToolbarTool, _ model: DocumentModel, _ removal: Removal?) -> some View {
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
        options: Binding { [read] in
          _ = read
          return model.options
        } set: {
          model.setOptions($0)
        }, swatches: model.swatches, shown: model.shownOptions, signature: model.nextSignature,
        stamp: model.lastStamp, removal: removal, onSignature: { model.askForSignature() },
        onStamp: { model.takeStamp($0) })
    }
  }
}
