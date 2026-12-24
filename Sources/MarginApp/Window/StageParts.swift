import MarginCore
import MarginUI
import SwiftUI

// What lies over the desk: the pages at the left, the margin and messages.

struct StripPart: View {
  let model: DocumentModel
  let pictures: PagePictures
  let carrier: Carrier

  var body: some View {
    let size = model.pagesSize
    PagesPlace(size: size, foot: foot, onGlance: { model.toggleGrid() }) { strip(size) }
      .onChange(of: model.pagesAreSeen, initial: true) { pictures.show(.strip, $1) }
  }

  private func strip(_ size: PagesSize) -> some View {
    let pages = model.faces
    let staying = model.stayingFaces
    let ids = Dictionary(uniqueKeysWithValues: (pages + staying).map { ($0.id.uuidString, $0.id) })
    return PageStrip(
      pages: pages.enumerated().map { index, page in
        PageItem(
          id: page.id.uuidString, number: index + 1, image: nil,
          aspect: page.size.height / page.size.width)
      },
      staying: staying.map { page in
        StayingPage(
          id: page.id.uuidString, name: model.title(ofHeld: page.id), aspect: page.size.height / page.size.width)
      },
      size: size,
      // While the strip is closed it follows nothing.
      current: { model.pagesAreSeen ? model.currentPage?.uuidString : nil },
      selection: Binding {
        Set(model.selectedPages.map(\.uuidString))
      } set: {
        model.select(pages: Set($0.compactMap { ids[$0] }))
      },
      picture: { id in ids[id].map { pictures.images(of: $0) } ?? PageImages() }, accepts: DroppedFiles.kinds,
      onSee: { pictures.see($0, in: .strip) },
      onGo: {
        model.endTyping()
        if let id = ids[$0] { model.go(to: id) }
      },
      onMove: { chosen, gap in
        // Under one of our sheets the document stays as it is.
        if model.sheet == nil { model.movePages(chosen.compactMap { ids[$0] }, to: gap) }
      },
      onInsert: { providers, index, isOver in
        model.sheet == nil
          && DroppedFiles.read(providers) {
            model.insert(dropped: $0, at: index, goesThere: true, then: isOver)
          }
      },
      actions: PageActions(
        onTurn: { if model.sheet == nil { model.turnPages($0.compactMap { ids[$0] }) } },
        onHoldBack: { model.sheet == nil && model.holdBack($0.compactMap { ids[$0] }) },
        onDelete: { if model.sheet == nil { model.delete(pages: $0.compactMap { ids[$0] }) } },
        onPutBack: { id, gap in if model.sheet == nil, let id = ids[id] { model.putBack(id, at: gap) } }),
      onAddBlank: { if model.sheet == nil { model.insertBlankPage(after: model.packet.pages.last?.id) } },
      onAddFiles: addFiles,
      onCarryOut: { chosen, place in
        let ids = pages.map(\.id).filter { chosen.contains($0.uuidString) }
        return carrier.stage?.carryOut(ids, to: CGPoint(x: place.x, y: place.y + PagesSize.head)) ?? false
      }
    ) { chosen in
      StripMenu(model: model) { pages.map(\.id).filter { chosen.contains($0.uuidString) } }
    }
  }

  private var foot: some View { StripFoot(model: model, onAddFiles: addFiles) }

  private func addFiles() {
    NSApplication.shared.sendAction(#selector(DocumentWindowController.insertPages(_:)), to: nil, from: nil)
  }
}

/// What is done with the chosen pages, or with the one in view. Which one that is it asks when something is done, so that
/// it isn't worked out again whenever another one comes into view.
private struct StripFoot: View {
  let model: DocumentModel
  let onAddFiles: () -> Void

  var body: some View {
    let count = max(model.selectedPages.count, 1)
    PagesFoot(
      size: model.pagesSize, count: count, canGo: count < model.faces.count,
      onTurn: { if model.sheet == nil { model.turnPages(model.chosenPages) } },
      onDelete: { if model.sheet == nil { model.delete(pages: model.chosenPages) } },
      onLeaveOut: { if model.sheet == nil { model.holdBack(model.chosenPages) } }, more: { more(model.chosenPages) })
  }

  /// What can't be done now isn't there.
  private func more(_ pages: [Page.ID]) -> [[PagesFoot.Entry]] {
    guard model.sheet == nil, !pages.isEmpty else { return [] }
    let words = Words.current
    let canSplit = model.faces.count > 1 && model.splitting == nil
    func split() {
      NSApplication.shared.sendAction(#selector(DocumentWindowController.splitFile(_:)), to: nil, from: nil)
    }
    return [
      (pages.count == 1 ? [.init(words.pages.crop) { model.crop(pages[0]) }] : [])
        + [.init(words.menus.turnLeft(pages.count)) { model.turnPages(pages, by: QuarterTurn(3)) }]
        + (model.engines.pages.canStraighten ? [.init(words.pages.straighten) { model.straighten(pages) }] : []),
      [
        .init(words.menus.addBlankPage) { model.insertBlankPage(after: pages.last) },
        .init(words.menus.insertPages, onAddFiles),
      ],
      [
        .init(words.menus.pageNumbers) { model.beginLabels(.numbers) },
        .init(words.menus.watermark) { model.beginLabels(.watermark) },
      ],
      (canSplit ? [.init(words.splitting.split, split)] : [])
        + [.init(words.menus.savePages(pages.count)) { model.send(aim: .save, only: pages) }],
    ]
  }
}

struct StripMenu: View {
  let model: DocumentModel
  /// Asked only once the menu opens. There is one for each of thousands of pages.
  let chosen: () -> [Page.ID]

  var body: some View {
    let pages = chosen()
    let words = Words.current.menus
    Button(words.turnRight(pages.count)) { model.turnPages(pages) }
    Button(words.turnLeft(pages.count)) { model.turnPages(pages, by: QuarterTurn(3)) }
    if model.engines.pages.canStraighten { Button(Words.current.pages.straighten) { model.straighten(pages) } }
    if pages.count == 1 {
      Button(Words.current.pages.crop) {
        model.crop(pages[0])
      }
    }
    if pages.contains(where: { model.page($0)?.isTrimmed == true }) {
      Button(Words.current.pages.showWhole) { model.showWhole(pages) }
    }
    Divider()
    Button(words.addBlankPage) { model.insertBlankPage(after: pages.last) }
    Divider()
    Button(words.leaveOut(pages.count)) { model.holdBack(pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Button(words.deletePages(pages.count)) { model.delete(pages: pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Divider()
    Button(words.savePages(pages.count)) { model.send(aim: .save, only: pages) }
  }
}

/// The column of saved things.
struct YoursPart: View {
  let model: DocumentModel

  var body: some View {
    SavedColumn(
      things: model.savedThings, carried: model.carried, onTake: { model.takeSaved($0) },
      onDrag: { id in
        model.dragged = id
        let value = model.savedThings.first { $0.id == id }?.value ?? ""
        return NSItemProvider(object: (value.isEmpty ? " " : value) as NSString)
      },
      onSign: { model.askForSignature() },
      onEdit: { NSApplication.shared.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) },
      onClose: { model.switchYours() })
  }
}

struct MarginPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace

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
    // The last look lies in its place. It goes once that has come, and is there again before that goes.
    .opacity(isCovered ? 0 : 1)
    .animation(isCovered ? .linear(duration: 0.01).delay(Motion.slip.seconds) : nil, value: isCovered)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private var isCovered: Bool { model.sheet?.isLook == true }

  private func notes(_ scroll: CGFloat) -> some View {
    MarginColumn(
      head: state.head, notes: state.notes, active: state.active, scroll: scroll,
      isLevel: state.isLevel, chosen: state.chosen,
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
        if case .blank(let place) = state.targets[$0], place == model.activeBlank { model.goOnThrough(using: false) }
      },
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
      onHead: { model.openIndex(.contents) }, onOffer: { model.take($0) }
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
      onAdd: { model.putLabels() }, onRemove: { model.removeLabels() }, onCancel: { model.cancelLabels() }
    )
    .id(model.labels?.kind)
  }
}

/// What was found to be private, kind by kind, in the order of the pages. There can be thousands of places, and they
/// aren't listed again for every step of scrolling, because nothing here says how far that has come.
private struct HidingPart: View {
  let model: DocumentModel
  let hiding: Hiding

  var body: some View {
    let found = Dictionary(grouping: hiding.found.indices) { hiding.found[$0].kind }
    return PrivateList(
      kinds: PrivateKind.allCases.compactMap { kind in
        guard let places = found[kind] else { return nil }
        return PrivateList.Kind(
          kind, count: places.map { hiding.found[$0] }.areaCount, isOn: hiding.kinds.contains(kind),
          places: places.map { index in
            let place = hiding.found[index].place
            return PrivateList.Place(
              id: index, words: place.text, page: model.packet.index(of: place.page).map { $0 + 1 } ?? 0,
              isCovered: hiding.isCovered(index))
          })
      }, covered: hiding.covered.areaCount, progress: hiding.progress, soFar: hiding.soFar,
      current: hiding.inHand,
      onKind: { model.toggleHiding($0) }, onPlace: { model.toggleHiding(at: $0) },
      onShow: { model.goToPrivatePlace($0) }, onHide: { model.hideWhatWasFound() }, onCancel: { model.endHiding() })
  }
}

struct MessagePart: View {
  let state: WindowState

  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .marginMessage(state.shown) { state.messages.end($0.id, $1) }
  }
}
