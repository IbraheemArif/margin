import AppKit
import SwiftUI
import Testing

@testable import MarginUI

/// Clicks, drags and keys, sent to the views in a window that is never shown.
@MainActor
@Suite("Handling", .serialized)
struct HandlingTests {
  /// Holds what the views change, as the app would.
  @Observable
  final class Desk {
    var tool = ToolbarTool.select
    var yoursIsOpen = false
    var options = ToolOptions()
    var zoom = 1.0
    var order = ["1", "2", "3", "4"]
    var selection: Set<String> = []
    var current = "1"
    var log: [String] = []
  }

  @MainActor
  final class Stage {
    let window: NSWindow
    private var time = 100.0

    init(_ view: some View, size: CGSize) {
      NSApplication.shared.setActivationPolicy(.prohibited)
      let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
      host.frame = CGRect(origin: .zero, size: size)
      window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = host
      // Only a window in front of the screen takes clicks. This one is clear and lies far outside it.
      window.alphaValue = 0
      window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
      window.orderFrontRegardless()
      settle()
    }

    func settle(_ turns: Int = 4) {
      for _ in 0..<turns {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
      }
    }

    /// - Parameter point: From the top left, the way SwiftUI counts.
    func send(_ type: NSEvent.EventType, _ point: CGPoint) {
      time += 0.02
      let height = window.contentView?.bounds.height ?? 0
      let event = NSEvent.mouseEvent(
        with: type, location: CGPoint(x: point.x, y: height - point.y), modifierFlags: [], timestamp: time,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
      if let event { window.sendEvent(event) }
      settle(1)
    }

    func key(_ letters: String, _ code: UInt16) {
      time += 0.02
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber,
        context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code)
      if let event { window.sendEvent(event) }
      settle(1)
    }

    /// The first thing that scrolls.
    var scrollView: NSScrollView? {
      func find(_ view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        return view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first
      }
      return find(window.contentView)
    }

    func click(_ point: CGPoint) {
      send(.leftMouseDown, point)
      send(.leftMouseUp, point)
      settle()
    }

    /// Starts writing in the first field, the way the Tab key does. A click would not do: a text field
    /// waits for the release in an event loop of its own, and that loop stops the one the tests run in.
    /// The whole run then ends early and still reports success.
    func writeInFirstField() -> NSTextView? {
      func find(_ view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(find).first
      }
      guard let field = find(window.contentView), window.makeFirstResponder(field) else { return nil }
      settle()
      return window.firstResponder as? NSTextView
    }

    func drag(_ points: [CGPoint]) {
      guard let first = points.first, let last = points.last else { return }
      send(.leftMouseDown, first)
      for point in points.dropFirst() { send(.leftMouseDragged, point) }
      send(.leftMouseUp, last)
      settle(30)
    }
  }

  struct ToolbarStage: View {
    @Bindable var desk: Desk
    static let window = Measure.openingWindow
    static let measure = ToolbarMeasure(window: window)

    var body: some View {
      Toolbar(
        Self.measure, lit: .tool(desk.tool), yoursIsOpen: desk.yoursIsOpen, hasOptions: ToolOptionsRow.isFor(desk.tool),
        onChoose: { if case .tool(let tool) = $0 { desk.tool = tool } }
      ) {
        ToolOptionsRow(tool: desk.tool, options: $desk.options)
      }
    }
  }

  @Test("A click picks up a tool, and its options can be changed")
  func toolbar() {
    let desk = Desk()
    let measure = ToolbarStage.measure
    let stage = Stage(ToolbarStage(desk: desk), size: CGSize(width: ToolbarStage.window.width, height: measure.height))
    let middle = ToolbarMeasure.top + measure.tileHeight / 2
    // Select is the first one, and Fill in the next one after the line.
    let fill = measure.side + measure.leastTile + 2 * measure.groupSpace + 1 + measure.leastTile / 2
    stage.click(CGPoint(x: fill, y: middle))
    #expect(desk.tool == .fill)
    // The options begin under the first tool.
    let matches = desk.options.text.matches
    stage.click(CGPoint(x: 50, y: measure.height - measure.optionHeight / 2))
    #expect(desk.options.text.matches != matches)
    stage.click(CGPoint(x: measure.side + 20, y: middle))
    #expect(desk.tool == .select)
  }

  struct StripStage: View {
    @Bindable var desk: Desk
    var body: some View {
      PageStrip(
        pages: desk.order.enumerated().map { PageItem(id: $0.element, number: $0.offset + 1, image: nil) },
        current: desk.current, selection: $desk.selection, onGo: { desk.current = $0 },
        onMove: { ids, gap in
          let lifted = Set(desk.order.indices.filter { ids.contains(desk.order[$0]) })
          desk.order = PageStripLayout.order(count: desk.order.count, moving: lifted, to: gap).map { desk.order[$0] }
        }
      ) { _ in EmptyView() }
    }
  }

  @Test("A click goes to a page")
  func pageClick() {
    let desk = Desk()
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 620))
    stage.click(CGPoint(x: 66, y: 200))
    #expect(desk.current == "2")
    #expect(desk.selection.isEmpty, "that is for Command and Shift")
  }

  @Test("A hand that shakes a little during a click still goes to the page")
  func shakyPageClick() {
    let desk = Desk()
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 620))
    stage.drag([CGPoint(x: 66, y: 200), CGPoint(x: 69, y: 203), CGPoint(x: 70, y: 205)])
    #expect(desk.current == "2")
    #expect(desk.order == ["1", "2", "3", "4"])
  }

  @Test("Escape puts a page that is carried back where it was")
  func pageDragCalledOff() {
    let desk = Desk()
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 620))
    stage.send(.leftMouseDown, CGPoint(x: 66, y: 60))
    for y in [70, 160, 300, 330] { stage.send(.leftMouseDragged, CGPoint(x: 66, y: y)) }
    stage.key("\u{1B}", 53)
    // The rest of the way does nothing, however far it goes.
    for y in [350, 420] { stage.send(.leftMouseDragged, CGPoint(x: 66, y: y)) }
    stage.send(.leftMouseUp, CGPoint(x: 66, y: 420))
    stage.settle(30)
    #expect(desk.order == ["1", "2", "3", "4"])
    // And the next one is as good as any.
    stage.drag([60, 70, 100, 160, 230, 300, 330].map { CGPoint(x: 66, y: $0) })
    #expect(desk.order == ["2", "3", "1", "4"])
  }

  @Test("A page that is held stays under the pointer while a wheel turns the list")
  func pageDragWithAWheel() throws {
    let desk = Desk()
    desk.order = (1...12).map(String.init)
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 620))
    stage.send(.leftMouseDown, CGPoint(x: 66, y: 60))
    for y in [70, 160, 300] { stage.send(.leftMouseDragged, CGPoint(x: 66, y: y)) }
    let list = try #require(stage.scrollView)
    list.contentView.scroll(to: CGPoint(x: list.contentView.bounds.minX, y: 5 * 155))
    list.reflectScrolledClipView(list.contentView)
    stage.settle()
    stage.send(.leftMouseUp, CGPoint(x: 66, y: 300))
    stage.settle(30)
    #expect(desk.order.firstIndex(of: "1") == 7, "\(desk.order)")
  }

  @Test("A page carried down lands in the gap it was let go over")
  func pageDrag() {
    let desk = Desk()
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 620))
    stage.drag([60, 70, 100, 160, 230, 300, 330].map { CGPoint(x: 66, y: $0) })
    #expect(desk.order == ["2", "3", "1", "4"])
  }

  @Test("A page held near the edge scrolls the list, however still the pointer is")
  func pageDragFar() throws {
    let desk = Desk()
    desk.order = (1...12).map(String.init)
    let stage = Stage(StripStage(desk: desk), size: CGSize(width: 132, height: 400))
    stage.send(.leftMouseDown, CGPoint(x: 66, y: 60))
    for y in [70, 200, 330, 392, 396] { stage.send(.leftMouseDragged, CGPoint(x: 66, y: y)) }
    // How far it gets in a while depends on how busy the Mac is, so the page is held until the list is at its end.
    let list = try #require(stage.scrollView)
    let end = try #require(list.documentView).frame.height - list.contentView.bounds.height
    #expect(end > 400)
    for _ in 0..<100 where list.contentView.bounds.minY < end - 1 { stage.settle(10) }
    #expect(list.contentView.bounds.minY >= end - 1)
    stage.send(.leftMouseUp, CGPoint(x: 66, y: 396))
    stage.settle(30)
    #expect((desk.order.firstIndex(of: "1") ?? 0) > 6, "\(desk.order)")
  }

  struct ZoomStage: View {
    @Bindable var desk: Desk
    var body: some View {
      ZoomControl(zoom: SizeOfPages(get: { desk.zoom }, set: { desk.zoom = $0 }), fitted: { .width }) {
        desk.log.append("\($0)")
      }
    }
  }

  /// What the menu of sizes offers instead of opening it.
  private func menus(_ work: () -> Void) -> [[MenuAnchor.Item]] {
    var shown: [[MenuAnchor.Item]] = []
    MenuAnchor.onShow = { shown.append($0) }
    defer { MenuAnchor.onShow = nil }
    work()
    return shown
  }

  @Test("A click on the zoom opens its menu, also if the hand shakes, and not if it thinks better of it")
  func zoomClick() throws {
    let desk = Desk()
    let stage = Stage(ZoomStage(desk: desk), size: CGSize(width: 400, height: 200))
    let shaky = menus { stage.drag([CGPoint(x: 200, y: 100), CGPoint(x: 204, y: 102), CGPoint(x: 205, y: 101)]) }
    #expect(shaky.count == 1 && desk.zoom == 1)
    let backedOut = menus { stage.drag([CGPoint(x: 200, y: 100), CGPoint(x: 200, y: 130), CGPoint(x: 201, y: 180)]) }
    #expect(backedOut.isEmpty && desk.zoom == 1)

    // The menu ticks what is so, and asks for sizes instead of setting them.
    let items = try #require(shaky.first)
    var ticked: [String] = []
    for case .choice(let title, let isOn, let action) in items where isOn || title == "200%" {
      if isOn { ticked.append(title) } else { action() }
    }
    #expect(ticked == ["Fit the width"] && desk.log == ["size(2.0)"] && desk.zoom == 1)
  }

  @Test("Dragging the zoom changes it smoothly")
  func zoomDrag() {
    let desk = Desk()
    let stage = Stage(ZoomStage(desk: desk), size: CGSize(width: 400, height: 60))
    stage.drag([200, 210, 250, 290].map { CGPoint(x: $0, y: 30) })
    // It counts from where the drag was sure to be one, so that nothing jumps.
    #expect(abs(desk.zoom - ZoomScale.dragged(from: 1, by: 80)) < 0.001)
  }

  struct NoteStage: View {
    let desk: Desk
    var body: some View {
      MarginColumn(
        head: MarginHead(title: "One thing left", detail: ""),
        notes: [MarginNote(id: "a", kind: .suggestion("PE4 7LN"), title: "Postcode", anchor: 200)],
        onGo: { desk.log.append("go \($0)") }, onUse: { desk.log.append("use \($0)") },
        onPutBack: { desk.log.append("back \($0)") })
    }
  }

  @Test("A note goes to its place, and its button uses the suggestion")
  func note() {
    let desk = Desk()
    let stage = Stage(NoteStage(desk: desk), size: CGSize(width: 312, height: 500))
    stage.click(CGPoint(x: 90, y: 200))
    stage.click(CGPoint(x: 270, y: 200))
    #expect(desk.log == ["go a", "use a"])
  }

  @Test("What else is forgotten with a document is listed, and only then")
  func otherWork() {
    let kept = KeptDocument(id: "a", name: "Report", detail: "", isOpen: true)
    #expect(kept.request.goes == Words.current.settings.forgetDocumentGoes)
    for (count, text) in [(1, "Your other work on this PDF"), (3, "3 other pieces of work on this PDF")] {
      var more = kept
      more.otherWork = count
      #expect(more.request.goes == kept.request.goes + [text])
      #expect(more.request.stays == kept.request.stays)
    }
  }

  @Observable
  final class Details {
    var fields = DetailField.standard()
    var kept = 0
    var most: Int?
  }

  @Test("A detail that is too long to be kept is refused where it is pasted")
  func longDetail() async throws {
    struct Editor: View {
      @Bindable var details: Details
      var body: some View { DetailsEditor(fields: $details.fields) }
    }
    let details = Details()
    let stage = Stage(Editor(details: details), size: CGSize(width: 500, height: 320))
    let field = try #require(stage.writeInFirstField())
    field.insertText("12 Alder Lane", replacementRange: NSRange(location: 0, length: 0))
    stage.settle()
    #expect(details.fields.map(\.value).filter { !$0.isEmpty } == ["12 Alder Lane"])
    let letter = String(repeating: "x", count: DetailField.mostLetters + 1)
    field.insertText(letter, replacementRange: NSRange(location: 0, length: field.string.utf16.count))
    stage.settle(8)
    #expect(details.fields.map(\.value).filter { !$0.isEmpty } == ["12 Alder Lane"])
    #expect(field.string == "12 Alder Lane", "what is seen is what is kept")
  }

  @Test("With as many signatures as can be kept, the pad says so and takes no other")
  func fullPad() async throws {
    struct Pad: View {
      @Bindable var details: Details
      var body: some View {
        SignaturePad(
          ink: [InkStroke(points: [InkPoint(x: 100, y: 100, width: 2), InkPoint(x: 300, y: 120, width: 2)])],
          most: details.most, onKeep: { _ in details.kept += 1 }, onClose: {})
      }
    }
    let details = Details()
    details.most = 50
    let stage = Stage(Pad(details: details), size: CGSize(width: 660, height: 460))
    // *Keep* is at the lower right, on the foot.
    func pressKeep() {
      for y in stride(from: CGFloat(400), to: 456, by: 12) { stage.click(CGPoint(x: 595, y: y)) }
    }
    pressKeep()
    #expect(details.kept == 0)
    details.most = nil
    stage.settle()
    pressKeep()
    #expect(details.kept > 0, "there is room again")
  }

  @Test("The pad takes ink only while the button is pressed, and never holds the pointer")
  func pad() async throws {
    var strokes: [InkStroke] = []
    var ends = 0
    let pad = SignatureCanvasView(frame: CGRect(x: 0, y: 0, width: 640, height: 238))
    pad.onStroke = { strokes.append($0) }
    pad.onFingerDone = { ends += 1 }
    let window = NSWindow(contentRect: pad.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = pad
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ time: Double) throws -> NSEvent {
      try #require(
        NSEvent.mouseEvent(
          with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: time, windowNumber: 0, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1))
    }
    // Moving over it draws nothing.
    for step in 1...20 { pad.mouseMoved(with: try mouse(.mouseMoved, 100 + CGFloat(step), 100, 0.5)) }
    #expect(strokes.isEmpty && (pad.layer?.sublayers?.count ?? 0) == 0)
    pad.mouseDown(with: try mouse(.leftMouseDown, 100, 100, 1))
    for step in 1...80 {
      pad.mouseDragged(with: try mouse(.leftMouseDragged, 100 + CGFloat(step) * 4, 100, 1 + Double(step) / 90))
    }
    pad.mouseUp(with: try mouse(.leftMouseUp, 420, 100, 2))
    let stroke = try #require(strokes.first)
    #expect(strokes.count == 1)
    #expect(abs((stroke.points.last?.x ?? 0) - 420) < 1)
    // The pad counts from its top.
    #expect(abs((stroke.points.first?.y ?? 0) - 138) < 1)

    let key = try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 3, windowNumber: 0, context: nil,
        characters: "x", charactersIgnoringModifiers: "x", isARepeat: false, keyCode: 7))
    pad.keyDown(with: key)
    #expect(ends == 0)
    // Far outside, the ink stays on the pad.
    pad.mouseDown(with: try mouse(.leftMouseDown, 300, 100, 4))
    pad.mouseDragged(with: try mouse(.leftMouseDragged, 2_000, -900, 4.1))
    pad.mouseUp(with: try mouse(.leftMouseUp, 2_000, -900, 4.2))
    let far = try #require(strokes.last)
    #expect(far.points.allSatisfy { (-1...641).contains($0.x) && (-41...239).contains($0.y) })
    // Writing with a finger is asked for, and a key or a press ends it without a mark.
    pad.takesFinger = true
    pad.keyDown(with: key)
    #expect(ends == 1)
    pad.mouseDown(with: try mouse(.leftMouseDown, 200, 100, 5))
    pad.mouseUp(with: try mouse(.leftMouseUp, 200, 100, 5.1))
    #expect(ends == 2)
    #expect(strokes.count == 2)
    // The clean outline replaces the parts it was drawn with. How soon depends on how busy the Mac is.
    for _ in 0..<500 where pad.layer?.sublayers?.count != 2 { try await Task.sleep(for: .milliseconds(20)) }
    #expect(pad.layer?.sublayers?.count == 2)
    // Clearing takes all ink away at once, also while the outline of the last line is still being made.
    pad.takesFinger = false
    pad.mouseDown(with: try mouse(.leftMouseDown, 100, 100, 6))
    for step in 1...80 {
      pad.mouseDragged(with: try mouse(.leftMouseDragged, 100 + CGFloat(step) * 4, 100, 6 + Double(step) / 90))
    }
    pad.mouseUp(with: try mouse(.leftMouseUp, 420, 100, 7))
    #expect(strokes.count == 3)
    pad.show([])
    #expect((pad.layer?.sublayers?.count ?? 0) == 0)
  }

  @Test("The bin of a kept signature is always there and deletes, and a press beside it uses the signature")
  func binOfASignature() {
    let desk = Desk()
    let line = [InkPoint(x: 0, y: 0, width: 2), InkPoint(x: 80, y: 20, width: 2)]
    let name = KeptSignature(id: "1", strokes: [InkStroke(points: line)])
    let stage = Stage(
      KeptSignatures(signatures: [name]) { _ in
        desk.log.append("used")
      } onDelete: { _ in
        desk.log.append("deleted")
      }, size: CGSize(width: 200, height: 120))
    // The card is 162 by 62 in the middle, and the bin is 28 wide, 5 from its right edge.
    stage.click(CGPoint(x: 80, y: 60))
    stage.click(CGPoint(x: 138, y: 60))
    #expect(desk.log == ["used", "used"])
    stage.click(CGPoint(x: 162, y: 60))
    stage.click(CGPoint(x: 152, y: 70))
    #expect(desk.log == ["used", "used", "deleted", "deleted"])
  }
}
