import MarginCore
import MarginUI
import SwiftUI

struct StripPart: View {
  let model: DocumentModel
  let pictures: PagePictures
  let carrier: Carrier
  /// *Leave out* at the foot takes pages from the strip.
  @State private var drop = LeaveOutDrop()

  var body: some View {
    let size = model.pagesSize
    PagesPlace(
      size: size, foot: foot, chosen: { model.selectedPages.count }, onLetGo: { model.select(pages: []) },
      onGlance: { model.toggleGrid() }
    ) { strip(size) }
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
      drop: drop,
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

  private var foot: some View { StripFoot(model: model, drop: drop, onAddFiles: addFiles) }

  private func addFiles() {
    NSApplication.shared.sendAction(#selector(DocumentWindowController.insertPages(_:)), to: nil, from: nil)
  }
}

/// What is done with the chosen pages, or with the one in view. Which one that is it asks when something is done, so that
/// it isn't worked out again whenever another one comes into view.
private struct StripFoot: View {
  let model: DocumentModel
  let drop: LeaveOutDrop
  let onAddFiles: () -> Void

  var body: some View {
    let count = max(model.selectedPages.count, 1)
    PagesFoot(
      size: model.pagesSize, count: count, canGo: count < model.faces.count, drop: drop,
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
      Button(Words.current.pages.removeCrop) { model.showWhole(pages) }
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
