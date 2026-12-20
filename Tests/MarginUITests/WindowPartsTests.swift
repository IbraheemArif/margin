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
    for width in [296.0, 400] {
      let margin = MarginSheet(width: width) {
        MarginColumn(
          head: MarginHead(title: "Ready to send", detail: ""), notes: [], onGo: { _ in }, onUse: { _ in },
          onPutBack: { _ in })
      }
      let found = areas(of: margin, in: CGSize(width: width + Measure.arrowReach, height: 500))
      #expect(found == [CGRect(x: Measure.arrowReach, y: 0, width: width, height: 500)])
    }
  }

  @Test("A page that lies on its side does so beside the gap it left, and flies there as it is")
  func shapeOfHeldPage() throws {
    #expect(NoteMeasure.sheet(1.3) == CGSize(width: 50, height: 65))
    #expect(NoteMeasure.sheet(1 / 1.414) == CGSize(width: 50, height: 35))
    #expect(NoteMeasure.sheet(1.414) == CGSize(width: 46, height: 65))
    #expect(NoteMeasure.sheet(30).height == 65 && NoteMeasure.sheet(0.01).width == 50)
    func frame(_ shape: CGFloat) throws -> CGRect {
      let note = MarginNote(id: "a", kind: .heldPage(nil), title: "Plan", anchor: 200, shape: shape)
      return try #require(MarginColumn.sheetFrame(of: "a", in: [note], active: nil, scroll: 0))
    }
    let (upright, wide) = (try frame(1.3), try frame(0.7))
    #expect(wide.height == 35 && wide.midY == upright.midY && wide.midX == upright.midX)
  }

  @Test("The first page begins beside the head, and no note lies under it, whatever the head offers")
  func highestNote() throws {
    let quiet = MarginHead(title: "Page 1 of 3", detail: "")
    var busy = MarginHead(title: "Eight left to fill", detail: "Your details fit four of them.")
    let plain = MarginColumn.highest(under: busy)
    busy.offers = [MarginHead.Offer(id: .fillIn, title: "Fill in all 4")]
    let low = MarginColumn.highest(under: busy)
    #expect(MarginColumn.highest(under: quiet) < plain && plain < low - Measure.press)
    busy.offers.append(MarginHead.Offer(id: .sign, title: "Sign"))
    #expect(MarginColumn.highest(under: busy) > low, "the second one has a line of its own")
    #expect(MarginColumn.highest(under: busy, width: 400) > MarginColumn.highest(under: busy))
    #expect(MarginColumn.highest(under: busy, textScale: 1.45) > MarginColumn.highest(under: busy))
    let notes = [
      MarginNote(id: "a", kind: .heldPage(nil), title: "Page 1", anchor: 4),
      MarginNote(id: "b", kind: .heldPage(nil), title: "Page 2", anchor: 5),
    ]
    let frames = try notes.map {
      try #require(MarginColumn.sheetFrame(of: $0.id, in: notes, active: "a", scroll: 0, highest: low))
    }
    #expect(frames[0].minY >= low && frames[1].minY > frames[0].maxY)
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

  @Test("A page flies to where the sheet in its note lies")
  func sheetPlace() throws {
    let notes = [
      MarginNote(id: "a", kind: .waiting, title: "Name", anchor: 90),
      MarginNote(id: "b", kind: .heldPage(nil), title: "Page 3", detail: "My notes", anchor: 100),
    ]
    let frame = try #require(MarginColumn.sheetFrame(of: "b", in: notes, active: nil, scroll: 20))
    #expect(frame.size == CGSize(width: 50, height: 65))
    #expect(frame.minX == Measure.arrowReach + Measure.noteLeading)
    // The first note keeps its place, and this one moved down by what it has to.
    #expect(frame.midY > 80 && frame.midY < 130)
    #expect(MarginColumn.sheetFrame(of: "c", in: notes, active: nil, scroll: 0) == nil)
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
