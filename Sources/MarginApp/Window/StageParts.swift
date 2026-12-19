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
      onGo: { if let id = ids[$0] { model.go(to: id) } },
      onMove: { chosen, gap in model.movePages(chosen.compactMap { ids[$0] }, to: gap) },
      onInsert: { providers, index in
        DroppedFiles.read(providers) { model.insert(dropped: $0, at: index) }
      },
      onRemove: { chosen in model.holdBack(chosen.compactMap { ids[$0] }) },
      onCarryOut: { chosen in
        carrier.stage?.carryOut(pages.map(\.id).filter { chosen.contains($0.uuidString) }) ?? false
      }
    ) { chosen in
      StripMenu(model: model, pages: pages.map(\.id).filter { chosen.contains($0.uuidString) })
    }
  }
}

private struct StripMenu: View {
  let model: DocumentModel
  let pages: [Page.ID]

  var body: some View {
    let isOne = pages.count == 1
    Button(isOne ? "Turn Page Right" : "Turn Pages Right") { model.turnPages(pages) }
    Button(isOne ? "Turn Page Left" : "Turn Pages Left") {
      model.turnPages(pages, by: QuarterTurn(3))
    }
    Divider()
    Button(isOne ? "Hold Back Page" : "Hold Back Pages") { model.holdBack(pages) }
      .disabled(pages.count >= model.packet.pages.count)
    Divider()
    Button(Words.current.menus.savePages(pages.count)) { model.send(aim: .save, only: pages) }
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

  var body: some View {
    Tray(
      chosen: model.tool, styled: model.styledTool,
      options: Binding {
        model.options
      } set: {
        model.setOptions($0)
      }, swatches: model.swatches, shown: model.shownOptions, signature: model.nextSignature,
      onSignature: { model.askForSignature() }
    ) { model.press($0) }
    .fixedSize()
    .padding(.bottom, Measure.trayBottom)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

/// One message at a time: what just happened to the document, then a question about it, and then
/// anything else.
struct MessagePart: View {
  let model: DocumentModel
  let state: WindowState

  var body: some View {
    Color.clear
      .allowsHitTesting(false)
      .marginMessage(model.message ?? model.question?.message() ?? state.message) { _, answer in
        if model.message != nil {
          model.endMessage(answer)
        } else if model.question != nil {
          model.endQuestion(answer)
        } else {
          state.endMessage(answer)
        }
      }
  }
}
