import MarginUI
import SwiftUI

struct MarginPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace
  /// The pointer is on this note, or on none any more.
  let onPoint: (NoteTarget?) -> Void
  @Themed private var theme

  var body: some View {
    let stands = place.marginStands
    MarginForm(
      stands: stands ? 1 : 0, width: place.marginWidth, paperTop: place.paperTop, paperStart: place.paperStart
    ) {
      ZStack(alignment: .topLeading) {
        if let hiding = model.hiding {
          HidingPart(model: model, hiding: hiding).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else if model.labels != nil {
          labels.padding(.leading, Measure.arrowReach).transition(.opacity)
        } else if let tab = model.shownIndex {
          index(tab).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else {
          NotesPart(model: model, state: state, place: place, onPoint: onPoint).transition(.opacity)
        }
      }
      .animation(.easeOut(duration: 0.16), value: model.shownIndex)
      .animation(.easeOut(duration: 0.16), value: model.hiding == nil)
      .animation(.easeOut(duration: 0.16), value: model.labels?.kind)
      // Only the sheet takes its time. The notes that lie on it go along with the paper at once.
      .animation(nil, value: stands)
    }
    .animation(place.formIsSeen && !theme.reducesMotion ? Motion.shut.ending : nil, value: stands)
    .onChange(of: theme.textScale, initial: true) { state.textScale = $1 }
    // The last look lies in its place. It goes once that has come, and is there again before that goes.
    .opacity(isCovered ? 0 : 1)
    .animation(isCovered ? .linear(duration: 0.01).delay(Motion.slip.seconds) : nil, value: isCovered)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var isCovered: Bool { model.sheet?.isLook == true }

  private func index(_ tab: IndexTab) -> some View {
    IndexPanel(
      tab: Binding {
        tab
      } set: {
        model.openIndex($0)
      }, contents: model.contents.map(\.item),
      marks: tab == .marks ? model.markedItems.map(\.item) : [], found: model.find.isOpen ? model.foundItems : [],
      isBookmarked: model.isBookmarked,
      onGo: { id in
        if id.hasPrefix("found "), let index = Int(id.dropFirst(6)) { return model.goToFound(index) }
        if let goal = model.contents.first(where: { $0.item.id == id }) {
          model.go(to: goal.page)
        } else if let goal = model.markedItems.first(where: { $0.item.id == id }) {
          model.go(to: NoteTarget.mark(goal.mark))
        }
      },
      onBookmark: { model.toggleBookmark() },
      onCopy: {
        NSApplication.shared.sendAction(#selector(DocumentWindowController.copyAllMarks(_:)), to: nil, from: nil)
      },
      onClose: { model.openIndex(nil) }
    )
  }

  /// Page numbers or the watermark, while they are chosen.
  private var labels: some View {
    LabelsPanel(
      choices: Binding {
        model.labels ?? LabelChoices(.numbers)
      } set: {
        if model.labels != nil { model.labels = $0 }
      },
      typed: Binding {
        model.labels ?? LabelChoices(.numbers)
      } set: {
        model.typeLabels($0)
      }, count: model.labelledPages, hasLeftOut: !model.heldPages.isEmpty, isChange: model.labelsAreThere,
      about: LabelsAbout(
        firstNumber: model.firstNumber, pages: model.packet.pages.count, hasNumbers: model.labelFacts.hasNumbers,
        hasScan: model.labelFacts.hasScan, showsMore: Settled.showsMoreLabels),
      onMore: { Settled.showsMoreLabels = $0 }, onAdd: { model.putLabels() }, onRemove: { model.removeLabels() },
      onCancel: { model.cancelLabels() }
    )
    .id(model.labels?.kind)
  }
}

/// The margin beside the paper, or alone from the top of the window to its foot, or on its way between the two. What lies on
/// it keeps its place at the top and goes along at the foot.
private struct MarginForm<Content: View>: View, Animatable {
  /// 1 where it stands alone.
  var stands: CGFloat
  let width: CGFloat
  let paperTop: CGFloat
  let paperStart: CGFloat
  @ViewBuilder let content: Content

  nonisolated var animatableData: CGFloat {
    get { stands }
    set { stands = newValue }
  }

  var body: some View {
    MarginSheet(width: width, paperTop: paperStart, above: paperTop * stands, grown: stands) { content }
      .padding(.top, paperTop)
      .padding(.bottom, Measure.marginFoot * (1 - stands))
  }
}

/// The notes. They hear of every step that the paper is scrolled and of every size on the way to another one, and what is
/// around them doesn't.
private struct NotesPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace
  let onPoint: (NoteTarget?) -> Void

  /// The one with the ring, called as the notes call it.
  private var pageInView: String? {
    model.currentPage.flatMap { model.packet.index(of: $0) }.map { Words.current.pages.page($0 + 1).lowercased() }
  }

  /// Until there is a first note, nobody knows that the margin can be written in.
  private var hint: String? {
    state.shown.isEmpty && model.goingThrough == nil && !model.known.signs.hasRemarks
      ? Words.current.margin.writeHere : nil
  }

  var body: some View {
    MarginColumn(
      head: state.head, notes: state.shown, levels: state.levels, active: state.active,
      // From the top of the sheet, which is where the first page begins before anybody scrolls.
      scroll: place.scroll + place.paperTop,
      isLevel: state.isLevel, isOnTheWay: model.goingThrough != nil, hint: hint,
      pageInView: pageInView, chosen: state.chosen,
      onGo: { if let target = state.targets[$0] { model.go(to: target) } },
      onUse: {
        guard case .blank(let place) = state.targets[$0] else { return }
        if state.shown.first(where: { [id = $0] in $0.id == id })?.kind == .savable {
          model.save(at: place)
        } else {
          model.useSuggestion(at: place)
        }
      },
      onPutBack: { if case .held(let id) = state.targets[$0] { model.putBack(id) } },
      onChoose: { if case .blank(let place) = state.targets[$0] { model.useSuggestion(at: place, $1) } },
      onEditDetails: { NSApplication.shared.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) },
      onIgnore: { if case .blank(let place) = state.targets[$0] { model.ignore(place) } },
      onLeaveEmpty: {
        if case .blank(let place) = state.targets[$0], place == model.activeBlank { model.leaveEmpty() }
      },
      onNext: { model.goOnThrough() },
      onChooseNote: { if case .blank(let place) = state.targets[$0] { model.chooseNote(place, isRange: $1) } },
      onPoint: { onPoint($0.flatMap { state.targets[$0] }) },
      remarks: RemarkActions(
        onGround: { y in
          guard model.sheet == nil else { return }
          if model.remark != nil { return model.endRemark() }
          if let (page, height) = model.desk?.place(besideMargin: y) { model.beginRemark(beside: height, on: page) }
        },
        onWrite: {
          switch state.targets[$0] {
          case .mark(let id): model.write(beside: id)
          case .chosenWords: model.remarkOnSelectedWords()
          case .crooked(let page): model.straighten([page])
          default: break
          }
        },
        onType: { model.typeRemark($0) },
        onDone: {
          model.endRemark()
          model.desk?.takeKeyboardFromMargin()
        },
        onDelete: {
          switch state.targets[$0] {
          case .mark(let id): model.deleteRemark(id)
          case .crooked(let page): model.leaveCrooked(page)
          default: break
          }
        },
        onHighlight: { model.highlightSelectedWords() },
        onEdit: { model.rewriteSelectedWords() }),
      onHead: { model.followHead() }, onContents: { model.openIndex(.contents) }, onOffer: { model.take($0) }
    )
  }
}
