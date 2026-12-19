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
    Divider()
    Button(words.holdBack(pages.count)) { model.holdBack(pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Divider()
    Button(words.savePages(pages.count)) { model.send(aim: .save, only: pages) }
  }
}

struct MarginPart: View {
  let model: DocumentModel
  let state: MarginState
  let place: DeskPlace

  var body: some View {
    MarginColumn(
      head: state.head, notes: state.notes, active: state.active, scroll: place.scroll,
      onGo: { if let target = state.targets[$0] { model.go(to: target) } },
      onUse: {
        if case .blank(let place) = state.targets[$0] { model.useSuggestion(at: place) }
      },
      onPutBack: { if case .held(let id) = state.targets[$0] { model.putBack(id) } },
      onPoint: { model.point(to: $0.flatMap { state.targets[$0] }) }
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }
}

struct TrayPart: View {
  let model: DocumentModel
  @State private var press = DoublePress()

  var body: some View {
    Tray(
      chosen: model.tool, styled: model.styledTool,
      options: Binding {
        model.options
      } set: {
        model.setOptions($0)
      }, swatches: model.swatches, shown: model.shownOptions, signature: model.nextSignature,
      onSignature: { model.askForSignature() }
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
