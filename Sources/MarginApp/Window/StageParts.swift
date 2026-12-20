import MarginCore
import MarginUI
import SwiftUI

// What lies over the desk: the pages at the left, the margin, the tray and messages.

struct StripPart: View {
  let model: DocumentModel
  let pictures: PagePictures
  let carrier: Carrier

  var body: some View {
    let pages = model.faces
    let ids = Dictionary(uniqueKeysWithValues: pages.map { ($0.id.uuidString, $0.id) })
    PageStrip(
      pages: pages.enumerated().map { index, page in
        PageItem(
          id: page.id.uuidString, number: index + 1, image: nil,
          aspect: page.size.height / page.size.width)
      },
      current: { model.currentPage?.uuidString },
      selection: Binding {
        Set(model.selectedPages.map(\.uuidString))
      } set: {
        model.select(pages: Set($0.compactMap { ids[$0] }))
      },
      picture: { id in ids[id].flatMap { pictures.strip[$0] } }, accepts: DroppedFiles.kinds,
      onGo: {
        model.endTyping()
        if let id = ids[$0] { model.go(to: id) }
      },
      onMove: { chosen, gap in
        // Under one of our sheets the document stays as it is.
        if model.sheet == nil { model.movePages(chosen.compactMap { ids[$0] }, to: gap) }
      },
      onInsert: { providers, index in
        model.sheet == nil
          && DroppedFiles.read(providers) {
            model.insert(dropped: $0, at: index, goesThere: true)
          }
      },
      onRemove: { chosen in model.holdBack(chosen.compactMap { ids[$0] }) },
      onAddBlank: { if model.sheet == nil { model.insertBlankPage(after: model.packet.pages.last?.id) } },
      onAddFiles: {
        NSApplication.shared.sendAction(#selector(DocumentWindowController.insertPages(_:)), to: nil, from: nil)
      },
      onCarryOut: { chosen, place in
        let ids = pages.map(\.id).filter { chosen.contains($0.uuidString) }
        return carrier.stage?.carryOut(ids, to: place) ?? false
      }
    ) { chosen in
      StripMenu(model: model, pages: pages.map(\.id).filter { chosen.contains($0.uuidString) })
    }
  }
}

struct StripMenu: View {
  let model: DocumentModel
  let pages: [Page.ID]

  var body: some View {
    let words = Words.current.menus
    Button(words.turnRight(pages.count)) { model.turnPages(pages) }
    Button(words.turnLeft(pages.count)) { model.turnPages(pages, by: QuarterTurn(3)) }
    if model.engines.pages.canStraighten { Button(Words.current.pages.straighten) { model.straighten(pages) } }
    if pages.count == 1 {
      Button(Words.current.pages.crop) {
        model.go(to: pages[0])
        model.beginCropping()
      }
    }
    if pages.contains(where: { model.page($0)?.isTrimmed == true }) {
      Button(Words.current.pages.showWhole) { model.showWhole(pages) }
    }
    Divider()
    Button(words.addBlankPage) { model.insertBlankPage(after: pages.last) }
    Divider()
    Button(words.holdBack(pages.count)) { model.holdBack(pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Button(words.deletePages(pages.count)) { model.delete(pages: pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Divider()
    Button(words.savePages(pages.count)) { model.send(aim: .save, only: pages) }
  }
}

/// The column of saved things, or nothing.
struct YoursPart: View {
  let model: DocumentModel

  var body: some View {
    SavedColumn(
      things: model.savedThings, carried: model.carried,
      // In a small window the options over the tray reach over it.
      foot: model.yoursHasRoom ? 0 : 84, onTake: { model.takeSaved($0) },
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

/// At the foot of the pages, where the column opens beside it.
struct YoursSwitchPart: View {
  let model: DocumentModel

  var body: some View { SavedSwitch(isOpen: model.yoursIsOpen) { model.switchYours() } }
}

struct MarginPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace

  var body: some View {
    // From the top of the sheet, which is where the first page begins before anybody scrolls.
    let scroll = place.scroll + place.paperTop
    MarginSheet(width: place.marginWidth, paperTop: -scroll) {
      ZStack(alignment: .topLeading) {
        if let hiding = model.hiding {
          list(hiding).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else if let tab = model.shownIndex {
          index(tab).padding(.leading, Measure.arrowReach).transition(.opacity)
        } else {
          notes(scroll).transition(.opacity)
        }
      }
      .animation(.easeOut(duration: 0.16), value: model.shownIndex)
      .animation(.easeOut(duration: 0.16), value: model.hiding == nil)
    }
    .padding(.top, place.paperTop)
    .padding(.bottom, Measure.marginFoot)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func notes(_ scroll: CGFloat) -> some View {
    MarginColumn(
      head: state.head, notes: state.notes, active: state.active, scroll: scroll, chosen: state.chosen,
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
      onDelete: { if case .held(let id) = state.targets[$0] { model.delete(pages: [id]) } },
      onChoose: { if case .blank(let place) = state.targets[$0] { model.useSuggestion(at: place, $1) } },
      onEditDetails: { NSApplication.shared.sendAction(#selector(AppDelegate.showSettings(_:)), to: nil, from: nil) },
      onIgnore: { if case .blank(let place) = state.targets[$0] { model.ignore(place) } },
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
        onType: { model.typeRemark($0) }, onDone: { model.endRemark() },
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

  /// What was found, kind by kind, in the order of the pages.
  private func list(_ hiding: Hiding) -> some View {
    let numbers = Dictionary(uniqueKeysWithValues: model.faces.enumerated().map { ($0.element.id, $0.offset + 1) })
    let found = Dictionary(grouping: hiding.found.indices) { hiding.found[$0].kind }
    return PrivateList(
      kinds: PrivateKind.allCases.compactMap { kind in
        guard let places = found[kind] else { return nil }
        return PrivateList.Kind(
          kind, count: places.map { hiding.found[$0] }.areaCount, isOn: hiding.kinds.contains(kind),
          places: places.map { index in
            let place = hiding.found[index].place
            return PrivateList.Place(
              id: index, words: place.text, page: numbers[place.page] ?? 0, isCovered: hiding.isCovered(index))
          })
      }, covered: hiding.covered.areaCount, progress: hiding.progress, current: hiding.inHand,
      onKind: { model.toggleHiding($0) }, onPlace: { model.toggleHiding(at: $0) },
      onShow: { model.goToPrivatePlace($0) }, onHide: { model.hideWhatWasFound() }, onCancel: { model.endHiding() })
  }
}

struct TrayPart: View {
  let model: DocumentModel
  @State private var press = DoublePress()

  var body: some View {
    if model.cropping != nil {
      cropBar
    } else if let hiding = model.hiding {
      hidingBar(hiding)
    } else if let labels = model.labels {
      labelsBar(labels)
    } else {
      tray
    }
  }

  private func labelsBar(_ labels: PageLabels) -> some View {
    LabelsBar(
      labels: Binding {
        labels
      } set: {
        model.labels = $0
      }, pages: model.packet.pages.count
    ) {
      model.putLabels(isEverywhere: $0)
    } onCancel: {
      model.labels = nil
    }
    .fixedSize()
    .padding(.bottom, Measure.trayBottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }

  private func hidingBar(_ hiding: Hiding) -> some View {
    let counts = Dictionary(grouping: hiding.found, by: \.kind).mapValues(\.areaCount)
    return HidingBar(
      kinds: PrivateKind.allCases.compactMap { kind in
        counts[kind].map { HidingBar.Kind(kind, count: $0, isOn: hiding.kinds.contains(kind)) }
      }, covered: hiding.covered.areaCount, progress: hiding.progress, onKind: { model.toggleHiding($0) },
      onHide: { model.hideWhatWasFound() }, onCancel: { model.endHiding() }
    )
    .fixedSize()
    .padding(.bottom, Measure.trayBottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }

  private var cropBar: some View {
    CropBar(pages: model.packet.pages.count) {
      model.crop(isEverywhere: $0)
    } onCancel: {
      model.endCropping()
    }
    .fixedSize()
    .padding(.bottom, Measure.trayBottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }

  private var tray: some View {
    Tray(
      chosen: model.tool, styled: model.styledTool,
      options: Binding {
        model.options
      } set: {
        model.setOptions($0)
      }, swatches: model.swatches, shown: model.shownOptions, signature: model.nextSignature,
      onSignature: { model.askForSignature() }, onFindPrivate: { model.beginHiding() }
    ) { tool in
      // A second press puts it down again, but not the second one of a double click.
      if !press.isSecond(on: tool) { model.choose(tool == model.tool ? nil : tool) }
    }
    .fixedSize()
    .padding(.bottom, Measure.trayBottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

struct MessagePart: View {
  let state: WindowState

  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .marginMessage(state.shown) { state.endShown($1) }
  }
}
