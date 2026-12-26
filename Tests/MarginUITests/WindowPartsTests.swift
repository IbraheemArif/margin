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
      ToolbarMeasure(window: window), lit: .tool(tool), hint: Words.english.tools.hints(tool),
      hasOptions: ToolOptionsRow.isFor(tool),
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
    for window in [Measure.smallestWindow, Measure.openingWindow, CGSize(width: 2505, height: 1303)] {
      let measure = ToolbarMeasure(window: window)
      @MainActor func check(_ name: String, _ view: some View) throws {
        let bar = Toolbar(measure, lit: .tool(.select), hasOptions: true, onChoose: { _ in }) { view }
        let found = areas(of: bar, in: CGSize(width: window.width, height: measure.height))
        let place = try #require(found.max { $0.maxX < $1.maxX })
        #expect(found.count == 2 && place.maxX <= window.width - measure.side, "\(name): \(found) in \(window)")
      }
      #expect(measure.optionScale == 1, "nothing is written smaller because of the widest")
      for bar in HidingBar.widest { try check("private", bar) }
      try check("crop", CropBar(pages: 240, onCrop: { _ in }, onCancel: {}))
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

  @Test("The first page begins beside the head, and no note lies under it, whatever the head offers")
  func highestNote() {
    let quiet = MarginHead(title: "Page 1 of 3", detail: "")
    var busy = MarginHead(title: "Eight left to fill", detail: "Your details fit four of them.")
    let plain = MarginColumn.highest(under: busy)
    busy.offers = [MarginHead.Offer(id: .fillIn, title: "Go through 4 blanks")]
    let low = MarginColumn.highest(under: busy)
    #expect(MarginColumn.highest(under: quiet) < plain && plain < low - Measure.press)
    let later = MarginHead(
      title: busy.title, detail: busy.detail, offers: [.init(id: .sign, title: "Sign", isQuiet: true)])
    #expect(later.next == nil && later.others.count == 1)
    #expect(plain < MarginColumn.highest(under: later) && MarginColumn.highest(under: later) < low, "no wide button")
    busy.offers.append(MarginHead.Offer(id: .sign, title: "Sign", isQuiet: true))
    #expect(MarginColumn.highest(under: busy) > low, "the second one has a line of its own")
    #expect(MarginColumn.highest(under: busy, width: 400) > MarginColumn.highest(under: busy))
    #expect(MarginColumn.highest(under: busy, textScale: 1.45) > MarginColumn.highest(under: busy))
    let notes = ["a", "b"].enumerated().map { NoteLayout.Item(id: $1, anchor: 4 + CGFloat($0), height: 36) }
    let places = NoteLayout.places(for: notes, active: "a", top: low)
    #expect(places[0].top >= low && places[1].top >= places[0].top + places[0].height)
  }

  @Test("Where the button has no room for who signs, the line under it says so, and long names take a second line")
  func signersInTheHead() {
    func fit(_ name: String, detail: String = "", width: CGFloat = Measure.margin, textScale: CGFloat = 1) -> HeadFit {
      let offer = MarginHead.Offer(
        id: .sign, title: "Sign the other 2 as \(name)",
        shorter: .init(title: "Sign the other 2", note: "As \(name). Landlord stays empty."))
      let head = MarginHead(title: "", detail: detail, offers: [offer], note: "Landlord stays empty.")
      return HeadFit(head, Theme(textScale: textScale), width)
    }
    let offer = MarginHead.Offer(id: .sign, title: "Sign")
    #expect(fit("Tenant").note == "Landlord stays empty." && fit("Tenant").noteLines == 1)
    #expect(fit("Parent or guardian").note == "As Parent or guardian. Landlord stays empty.")
    #expect(fit("Parent or guardian").noteLines == 2)
    #expect(fit("Tenant", textScale: 1.45).note?.hasPrefix("As Tenant.") == true)
    #expect(fit("Parent or guardian", width: 400).note == "Landlord stays empty.")
    #expect(fit("Tenant").title(of: offer) == "Sign")
    #expect(fit("Tenant", detail: "Tenant, Landlord and Witness sign here.").detailLines == 1)
    #expect(fit("Tenant", detail: "Authorised representative, Landlord and Witness sign here.").detailLines == 2)
    var head = MarginHead(title: "Two left", detail: "", offers: [offer])
    let without = MarginColumn.highest(under: head)
    head.note = "Landlord stays empty."
    #expect(MarginColumn.highest(under: head) > without + 18, "the notes begin under it")
  }

  @Test("A long title takes a second line before it is made small, and a value one before it is cut")
  func secondLines() {
    func fit(_ title: String, _ scale: CGFloat) -> HeadFit {
      HeadFit(MarginHead(title: title, detail: ""), Theme(textScale: scale), Measure.margin)
    }
    let last = Words.english.margin.onlySignatureLeft
    #expect(
      fit(last, 1).titleLines == 1 && fit(last, 1.45).titleLines == 2 && fit("Ready to send", 1.45).titleLines == 1)
    let long = "14 Alder Lane, Apartment 3, by the harbour of Port Ellery"
    func height(_ kind: MarginNote.Kind, isActive: Bool = true, _ scale: CGFloat = 1) -> CGFloat {
      MarginColumn.height(
        of: MarginNote(id: "a", kind: kind, title: "Address", anchor: 0), isActive: isActive, textScale: scale)
    }
    #expect(height(.suggestion(long), isActive: false) == height(.suggestion("14"), isActive: false) + 19)
    #expect(height(.stop(.proposal(long))) == height(.stop(.proposal("14"))) + 19)
    // Nothing moves with the first letter, whatever was proposed there.
    #expect(height(.stop(.bare)) == height(.stop(.typed("1", instead: nil))))
    #expect(height(.stop(.proposal("14"))) == height(.stop(.typed("1", instead: "14 Alder Lane, Apartment 3"))))
    #expect(height(.stop(.typed("1", instead: long)), 1.45) > height(.stop(.typed("1", instead: "14")), 1.45))
  }

  @Test("The bar answers where its controls are, and leaves the rest for moving the window")
  func barAreas() throws {
    for width in [900.0, 1100, 1440, 2505] {
      let window = CGSize(width: width, height: 1000)
      for find in [FindState(), FindState(isOpen: true, text: "Nora", result: .found(current: 13, total: 240))] {
        let bar = TitleBar(
          document: BarDocument(name: "An application with a rather long name", status: "Saved"),
          window: window, find: .constant(find), zoom: .constant(1))
        let found = areas(of: bar, in: CGSize(width: width, height: 52)).sorted { $0.minX < $1.minX }
        // The name gets shorter first. Where the open field leaves too little even then, the name stays and the word goes,
        // and in the smallest window both go.
        let hasWord = !find.isOpen || width > 1100
        #expect(
          found.count == (hasWord ? 3 : 2), "the sign for the pages, *Saved*, and the controls at the end: \(width)")
        #expect(found.first?.minX == Measure.barLeading && found.last?.maxX == width - 12, "\(found) in \(width)")
        #expect((found.last?.minX ?? 0) > (found.first?.maxX ?? 999), "\(found) in \(width)")
      }
    }
  }

  @Test("How the work is saved is said beside every name, however long, which gets shorter for it")
  func barAtRisk() {
    for isAtRisk in [false, true] {
      let document = BarDocument(
        name: String(repeating: "A long name ", count: 12), status: "Not saved", isAtRisk: isAtRisk)
      for width in [900.0, 1440] {
        let bar = TitleBar(
          document: document, window: CGSize(width: width, height: 1000), find: .constant(FindState()),
          zoom: .constant(1))
        #expect(areas(of: bar, in: CGSize(width: width, height: 52)).count == 3, "\(width) \(isAtRisk)")
      }
    }
  }

  @Test("The large button of the last look is what the person came for")
  func aim() {
    func sizes(_ aim: LastLook.Aim) -> CGSize {
      let look = LastLook(
        state: .ready([]), aim: aim, onSend: { _ in }, onSave: {}, onRetry: {}, onClose: {})
      return NSHostingView(rootView: look).fittingSize
    }
    #expect(sizes(.send) == sizes(.save), "the list itself stays as it is")
  }
}
