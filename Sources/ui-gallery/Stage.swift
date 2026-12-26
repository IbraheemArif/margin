import AppKit
import MarginUI
import SwiftUI

/// Puts the pieces together the way the window will.
struct Stage: View {
  var size = Measure.openingWindow
  var document: BarDocument?
  var find = FindState()
  var pages: [PageItem] = []
  var selection: Set<String> = []
  /// Pages that aren't in the copy, and their picture.
  var staying: [StayingPage] = []
  var notesPage: Image?
  /// The sheets of paper on the desk, and where the first one starts under the top of the window.
  var papers: [PaperPage.Content] = []
  var paperTop: CGFloat = 0
  var paperLeading: CGFloat = 238
  var paperWidth: CGFloat = 690
  var head = MarginHead(title: "", detail: "")
  var notes: [MarginNote] = []
  var active: String?
  var tool = ToolbarTool.select
  var options = ToolOptions()
  var message: MarginMessage?
  var empty: EmptyWindow?
  var look: LookState?
  var signature: [InkStroke]?
  var kept: [KeptSignature] = []

  @Environment(\.displayScale) private var displayScale

  static let notes = [StayingPage(id: "notes", name: "My notes", aspect: 792 / 612)]

  static func strip(
    _ pages: [PageItem], staying: [StayingPage], current: String?, selection: Set<String>, notes: Image?
  ) -> PageStrip<EmptyView> {
    PageStrip(
      pages: pages, staying: staying, current: current, selection: .constant(selection),
      picture: { _ in PageImages(sharp: notes) },
      onGo: { _ in }, onMove: { _, _ in },
      actions: PageActions(onTurn: { _ in }, onHoldBack: { _ in false }, onDelete: { _ in }, onPutBack: { _, _ in }),
      onAddBlank: {}
    ) { _ in EmptyView() }
  }

  private var zoom: CGFloat { paperWidth / 612 }
  private var toolbar: ToolbarMeasure { ToolbarMeasure(window: size) }

  var body: some View {
    let bar = Measure.bar
    let below = size.height - bar
    ZStack(alignment: .topLeading) {
      DeskGround()
      if let empty {
        empty
          .frame(width: size.width, height: below)
          .offset(y: bar)
      } else {
        desk
        Toolbar(toolbar, lit: .tool(tool), hasOptions: ToolOptionsRow.isFor(tool), onChoose: { _ in }) {
          ToolOptionsRow(tool: tool, options: .constant(options))
        }
        .offset(y: bar)
      }
      TitleBar(document: document, window: size, find: .constant(find), zoom: .constant(zoom))
      WindowButtons()
        .offset(x: 20, y: (bar - 12) / 2)
      sheets
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .circular))
    .overlay {
      RoundedRectangle(cornerRadius: 12, style: .circular)
        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
    }
    .background(Color(red: 12 / 255, green: 21 / 255, blue: 18 / 255))
  }

  @ViewBuilder private var desk: some View {
    let bar = Measure.bar + toolbar.height
    let below = size.height - bar
    let paperTop = paperTop + toolbar.height
    // All shadows first: one page's shadow must not fall on the page before it.
    ForEach(papers.indices, id: \.self) { index in
      Palette.paper.color
        .frame(width: paperWidth, height: 792 * zoom)
        .casting(CastShadow.page)
        .offset(x: paperLeading, y: paperTop + CGFloat(index) * (792 + 16) * zoom)
    }
    ForEach(Array(papers.enumerated()), id: \.offset) { index, paper in
      PaperPage(content: paper, zoom: zoom)
        .offset(x: paperLeading, y: paperTop + CGFloat(index) * (792 + 16) * zoom)
    }
    let top = max(paperTop, bar + Measure.marginFoot)
    if look == nil {
      margin(top, paperTop)
    }
    PagesPlace(
      size: .usual,
      foot: PagesFoot(
        size: .usual, count: 1, canGo: pages.count > 1, onTurn: {}, onDelete: {}, onLeaveOut: {}, more: { [] }),
      onGlance: {}
    ) {
      Self.strip(pages, staying: staying, current: pages.first?.id, selection: selection, notes: notesPage)
    }
    .frame(height: below)
    .offset(y: bar)
    Color.clear
      .frame(width: paperWidth, height: below)
      .marginMessage(message) { _, _ in }
      .offset(x: paperLeading, y: bar)
  }

  private func margin(_ top: CGFloat, _ paperTop: CGFloat) -> some View {
    MarginSheet(paperTop: paperTop - top) {
      MarginColumn(
        head: head, notes: notes, active: active, scroll: top - paperTop, onGo: { _ in }, onUse: { _ in },
        onPutBack: { _ in })
    }
    .frame(height: size.height - top - Measure.marginFoot)
    .offset(x: paperLeading + paperWidth - Measure.arrowReach, y: top)
  }

  @ViewBuilder private var sheets: some View {
    if let look {
      let top = Measure.bar + toolbar.height + Measure.marginFoot
      let width = LastLook.width(besideMargin: Measure.margin(in: size))
      LastLook(
        margin: Measure.margin(in: size), paperTop: paperTop + toolbar.height - top, state: look,
        name: LookName(says: [], text: "Rental agreement", proposed: "Rental agreement", stillSays: []),
        onSend: { _ in }, onSave: {},
        onRetry: {}, onClose: {}
      )
      .frame(height: size.height - top - Measure.marginFoot)
      .offset(x: min(paperLeading + paperWidth, size.width - 12 - width), y: top)
    }
    if let signature {
      Veil()
      SignaturePad(ink: signature, kept: kept, onKeep: { _ in }, onClose: {})
        .frame(width: size.width, height: size.height)
    }
  }
}

/// The window's own buttons. The system draws the real ones.
private struct WindowButtons: View {
  var body: some View {
    HStack(spacing: 8) {
      ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { colour in
        Circle().fill(Tint(colour).color).frame(width: 12, height: 12)
      }
    }
  }
}
