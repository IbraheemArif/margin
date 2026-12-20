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

  private func toolbar(_ tool: ToolbarTool, in window: CGSize, shown: Set<DrawOption> = Set(DrawOption.allCases))
    -> some View
  {
    Toolbar(
      ToolbarMeasure(window: window), lit: tool, hint: "Drag over words.", hasOptions: ToolOptionsRow.isFor(tool),
      onChoose: { _ in }
    ) {
      ToolOptionsRow(tool: tool, options: .constant(ToolOptions()), shown: shown)
    }
  }

  @Test("The toolbar answers on the tools and on the options, and leaves the rest for moving the window")
  func toolbarAreas() throws {
    for window in [Measure.smallestWindow, Measure.openingWindow, CGSize(width: 2505, height: 1303)] {
      let measure = ToolbarMeasure(window: window)
      let alone = areas(of: toolbar(.note, in: window), in: CGSize(width: window.width, height: measure.height))
      #expect(alone.count == 1, "a hint isn't anything to press")
      let tools = try #require(alone.first)
      #expect(tools.minX == measure.side && tools.maxX <= window.width - measure.side, "\(tools) in \(window)")
      #expect(tools.minY == 2 && tools.height == measure.tileHeight)
      for tool in ToolbarTool.allCases where ToolOptionsRow.isFor(tool) {
        let both = areas(of: toolbar(tool, in: window), in: CGSize(width: window.width, height: measure.height))
        let options = try #require(both.first { $0 != tools }, "\(tool)")
        #expect(both.contains(tools), "\(tool) moves the tools")
        #expect(options.maxX <= window.width - measure.side && !options.intersects(tools), "\(tool): \(options)")
        #expect(options.minY >= 0 && options.maxY <= measure.height + 0.5, "\(tool): \(options)")
      }
    }
  }

  @Test("What takes the place of the options fits as well, with everything in it that can be")
  func placeOfTheOptions() throws {
    let kinds = PrivateKind.allCases.map { HidingBar.Kind($0, count: 24, isOn: true) }
    for window in [Measure.smallestWindow, Measure.openingWindow, CGSize(width: 2505, height: 1303)] {
      let measure = ToolbarMeasure(window: window)
      @MainActor func check(_ name: String, _ view: some View) throws {
        let bar = Toolbar(measure, lit: .select, hasOptions: true, onChoose: { _ in }) { view }
        let found = areas(of: bar, in: CGSize(width: window.width, height: measure.height))
        let place = try #require(found.max { $0.maxX < $1.maxX })
        #expect(found.count == 2 && place.maxX <= window.width - measure.side, "\(name): \(found) in \(window)")
      }
      try check(
        "private", HidingBar(kinds: kinds, covered: 168, progress: nil, onKind: { _ in }, onHide: {}, onCancel: {}))
      try check("crop", CropBar(pages: 240, onCrop: { _ in }, onCancel: {}))
      let mark = PageLabels(.watermark, word: "DRAFT")
      try check("watermark", LabelsBar(labels: .constant(mark), pages: 240, onPut: { _ in }, onCancel: {}))
    }
  }

  @Test("For a mark there is only what changes it")
  func partsOfTheOptions() throws {
    let window = Measure.openingWindow
    func width(_ shown: Set<DrawOption>) -> CGFloat? {
      let size = CGSize(width: window.width, height: ToolbarMeasure(window: window).height)
      return areas(of: toolbar(.shapes, in: window, shown: shown), in: size).max { $0.maxY < $1.maxY }?.width
    }
    let all = try #require(width([.shape, .width, .colour]))
    let some = try #require(width([.width, .colour]))
    let least = try #require(width([.colour]))
    #expect(all > some + 100 && some > least + 80)
  }

  @Test("The margin lets clicks through where only its arrows are")
  func marginAreas() {
    let margin = MarginColumn(
      head: MarginHead(title: "Ready to send", detail: ""), notes: [], onGo: { _ in }, onUse: { _ in },
      onPutBack: { _ in })
    let found = areas(of: margin, in: CGSize(width: 312, height: 500))
    #expect(found == [CGRect(x: Measure.arrowReach, y: 0, width: Measure.margin, height: 500)])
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

  @Test("In a low window the first page begins beside the head, and no note lies under it")
  func highestNote() throws {
    let quiet = MarginHead(title: "Page 1 of 3", detail: "")
    var busy = MarginHead(title: "Eight left to fill", detail: "")
    busy.offers = [MarginHead.Offer(id: .fillIn, title: "Fill in all 4")]
    #expect(MarginColumn.highest(under: quiet, paperTop: nil) == 0)
    #expect(MarginColumn.highest(under: busy, paperTop: 300) == 0, "there is room between the two")
    let low = MarginColumn.highest(under: busy, paperTop: 24)
    #expect(low > MarginColumn.highest(under: quiet, paperTop: 24) && low > 60)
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
    for width in [900.0, 1100, 1440, 2505] {
      let window = CGSize(width: width, height: 1000)
      for find in [FindState(), FindState(isOpen: true, text: "Nora", result: .found(current: 13, total: 240))] {
        let bar = TitleBar(
          document: BarDocument(name: "An application with a rather long name", status: "Kept on this Mac"),
          window: window, find: .constant(find), zoom: .constant(1))
        let found = areas(of: bar, in: CGSize(width: width, height: 52)).sorted { $0.minX < $1.minX }
        #expect(found.count == 2, "the sign for the pages, and the controls at the end")
        #expect(found.first?.minX == Measure.barLeading && found.last?.maxX == width - 12, "\(found) in \(width)")
        #expect((found.last?.minX ?? 0) > (found.first?.maxX ?? 999), "\(found) in \(width)")
      }
    }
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
