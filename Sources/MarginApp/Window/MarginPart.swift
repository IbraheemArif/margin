import MarginUI
import SwiftUI

struct MarginPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace
  @Themed private var theme

  var body: some View {
    // From the top of the sheet, which is where the first page begins before anybody scrolls.
    let scroll = place.scroll + place.paperTop
    let stands = place.marginStands
    MarginSheet(width: place.marginWidth, paperTop: -scroll, above: stands ? place.paperTop : nil) {
      ZStack(alignment: .topLeading) {
        if let hiding = model.hiding {
          HidingPart(model: model, hiding: hiding).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else if model.labels != nil {
          labels.padding(.leading, Measure.arrowReach).transition(.opacity)
        } else if let tab = model.shownIndex {
          index(tab).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else {
          notes(scroll).transition(.opacity)
        }
      }
      .animation(.easeOut(duration: 0.16), value: model.shownIndex)
      .animation(.easeOut(duration: 0.16), value: model.hiding == nil)
      .animation(.easeOut(duration: 0.16), value: model.labels?.kind)
    }
    .padding(.top, place.paperTop)
    .padding(.bottom, stands ? 0 : Measure.marginFoot)
    .onChange(of: theme.textScale, initial: true) { state.textScale = $1 }
    // The last look lies in its place. It goes once that has come, and is there again before that goes.
    .opacity(isCovered ? 0 : 1)
    .animation(isCovered ? .linear(duration: 0.01).delay(Motion.slip.seconds) : nil, value: isCovered)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var isCovered: Bool { model.sheet?.isLook == true }

  /// The one with the ring, called as the notes call it.
  private var pageInView: String? {
    model.currentPage.flatMap { model.packet.index(of: $0) }.map { Words.current.pages.page($0 + 1).lowercased() }
  }

  /// Until there is a first note, nobody knows that the margin can be written in.
  private var hint: String? {
    state.notes.isEmpty && model.goingThrough == nil && !model.known.signs.hasRemarks
      ? Words.current.margin.writeHere : nil
  }

  private func notes(_ scroll: CGFloat) -> some View {
    MarginColumn(
      head: state.head, notes: state.notes, active: state.active, scroll: scroll,
      isLevel: state.isLevel, isHeld: state.isHeld, isOnTheWay: model.goingThrough != nil, hint: hint,
      pageInView: pageInView, chosen: state.chosen,
      onGo: { if let target = state.targets[$0] { model.go(to: target) } },
      onUse: {
        guard case .blank(let place) = state.targets[$0] else { return }
        if state.notes.first(where: { [id = $0] in $0.id == id })?.kind == .savable {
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
      onPoint: { model.point(to: $0.flatMap { state.targets[$0] }) },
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
