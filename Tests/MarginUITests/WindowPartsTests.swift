import AppKit
import SwiftUI
import Testing

@testable import MarginUI

/// What the window needs from the views beyond how they look.
@MainActor
@Suite("In the window", .serialized)
struct WindowPartsTests {
  private final class Areas {
    var all: [CGRect] = []
  }

  private func areas(of view: some View, in size: CGSize) -> [CGRect] {
    let areas = Areas()
    let host = NSHostingView(
      rootView: view.frame(width: size.width, height: size.height)
        .coordinateSpace(.named(PressableAreas.space))
        .onPreferenceChange(PressableAreas.self) { new in MainActor.assumeIsolated { areas.all = new } })
    host.frame = CGRect(origin: .zero, size: size)
    for _ in 0..<4 {
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    return areas.all
  }

  private func tray(_ chosen: TrayTool?, styled: TrayTool?) -> some View {
    Tray(chosen: chosen, styled: styled, options: .constant(ToolOptions())) { _ in }.fixedSize()
  }

  @Test("The tray answers on itself and on the strip above it, and nowhere else")
  func trayAreas() {
    let size = CGSize(width: 700, height: 240)
    let alone = areas(of: tray(.fill, styled: nil), in: size)
    #expect(alone.count == 1)
    #expect(alone.first?.height == Measure.tray && alone.first?.midX == 350)
    let withStrip = areas(of: tray(.draw, styled: .draw), in: size)
    #expect(withStrip.count == 2)
    #expect(withStrip.map(\.maxY).min() ?? 0 < withStrip.map(\.maxY).max() ?? 0)
  }

  @Test("A selected mark brings the options of its tool, without picking the tool up")
  func styledTray() {
    #expect(areas(of: tray(nil, styled: .draw), in: CGSize(width: 700, height: 240)).count == 2)
    #expect(areas(of: tray(nil, styled: nil), in: CGSize(width: 700, height: 240)).count == 1)
  }

  @Test("For a mark the strip has only what changes it, and Sign has one of its own")
  func partsOfTheStrip() throws {
    func width(_ tool: TrayTool, _ shown: Set<DrawOption>, _ signature: [InkStroke]? = nil) -> CGFloat? {
      let tray = Tray(
        chosen: tool, styled: tool, options: .constant(ToolOptions()), shown: shown, signature: signature
      ) { _ in }.fixedSize()
      return areas(of: tray, in: CGSize(width: 700, height: 240)).min { $0.maxY < $1.maxY }?.width
    }
    let all = try #require(width(.draw, [.shape, .width, .colour]))
    let some = try #require(width(.draw, [.width, .colour]))
    let least = try #require(width(.draw, [.colour]))
    #expect(all > some + 100 && some > least + 80)
    let first = try #require(width(.sign, []))
    let stroke = InkStroke(points: [InkPoint(x: 0, y: 0, width: 2), InkPoint(x: 60, y: 20, width: 2)])
    let other = try #require(width(.sign, [], [stroke]))
    #expect(first > 80 && other > first)
  }

  @Test("The margin lets clicks through where only its arrows are")
  func marginAreas() {
    let margin = MarginColumn(
      head: MarginHead(title: "Ready to send", detail: ""), notes: [], onGo: { _ in }, onUse: { _ in },
      onPutBack: { _ in })
    let found = areas(of: margin, in: CGSize(width: 312, height: 500))
    #expect(found == [CGRect(x: Measure.arrowReach, y: 0, width: Measure.margin, height: 500)])
  }

  @Test("In a low window the first page begins beside the head, and no note lies under it")
  func highestNote() {
    let quiet = MarginHead(title: "Page 1 of 3", detail: "")
    var busy = MarginHead(title: "Eight left to fill", detail: "")
    busy.offers = [MarginHead.Offer(id: .fillIn, title: "Fill in all 4")]
    #expect(MarginColumn.highest(under: quiet, paperTop: nil) == 0)
    #expect(MarginColumn.highest(under: busy, paperTop: 300) == 0, "there is room between the two")
    let low = MarginColumn.highest(under: busy, paperTop: 24)
    #expect(low > MarginColumn.highest(under: quiet, paperTop: 24) && low > 60)
    let notes = ["a", "b"].enumerated().map { NoteLayout.Item(id: $1, anchor: 4 + CGFloat($0), height: 36) }
    let places = NoteLayout.places(for: notes, active: "a", top: low)
    #expect(places[0].top >= low && places[1].top >= places[0].top + places[0].height)
  }

  @Test("The bar answers where its controls are, and leaves the rest for moving the window")
  func barAreas() throws {
    let bar = TitleBar(
      document: BarDocument(name: "Form"), find: .constant(FindState()), zoom: .constant(1), onZoom: { _ in },
      onFindStep: { _ in }, onSend: {})
    let found = areas(of: bar, in: CGSize(width: 1000, height: 52)).sorted { $0.minX < $1.minX }
    #expect(found.count == 2, "the words that open cards, and the controls at the end")
    #expect(found.last?.maxX == 988 && (found.last?.minX ?? 0) > 700)
    #expect((found.first?.minX ?? 0) > 200 && (found.first?.maxX ?? 999) < 680)
  }

  @Test("The large button of the slip is what the person came for")
  func aim() {
    func sizes(_ aim: LastLook.Aim) -> CGSize {
      let look = LastLook(
        state: .ready([]), aim: aim, onSend: { _ in }, onSave: {}, onRetry: {}, onClose: {})
      return NSHostingView(rootView: look).fittingSize
    }
    #expect(sizes(.send) == sizes(.save), "the slip itself stays as it is")
  }
}
