import AppKit
import SwiftUI
import Testing

@testable import MarginUI

/// What VoiceOver is told, read from the views themselves in a window that is never shown.
@MainActor
@Suite("VoiceOver", .serialized)
struct AccessibilityTests {
  struct Element {
    var role: String
    var label: String
    var value: String
    var help: String
    var actions: [String]
    var isEnabled = true
    var isSelected = false
    /// In the window, from its left.
    var frame = CGRect.zero

    /// Plain text can be its own value, and everything else has a label.
    var words: String { [label, value].filter { !$0.isEmpty }.joined(separator: ", ") }
  }

  /// The elements in the order they are read.
  func elements(of view: some View, size: CGSize = CGSize(width: 900, height: 700)) -> [Element] {
    NSApplication.shared.setActivationPolicy(.prohibited)
    // SwiftUI only tells a window's content to assistive apps once one of them has asked.
    NSApplication.shared.setValue(true, forKey: "accessibilityEnhancedUserInterface")
    let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    for _ in 0..<5 {
      host.layoutSubtreeIfNeeded()
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    var found: [Element] = []
    collect(host, into: &found)
    return found
  }

  /// SwiftUI's elements answer the accessibility messages without saying so in their type, so they are asked by name.
  private func collect(_ object: NSObject, into found: inout [Element]) {
    func ask(_ name: String) -> Any? {
      let question = NSSelectorFromString(name)
      return object.responds(to: question) ? object.perform(question)?.takeUnretainedValue() : nil
    }
    func text(_ name: String) -> String { ask(name).map { "\($0)" } ?? "" }
    let actions = ask("accessibilityCustomActions") as? [NSAccessibilityCustomAction] ?? []
    found.append(
      Element(
        role: text("accessibilityRole"), label: text("accessibilityLabel"), value: text("accessibilityValue"),
        help: text("accessibilityHelp"), actions: actions.map(\.name),
        isEnabled: object.responds(to: NSSelectorFromString("isAccessibilityEnabled"))
          && object.value(forKey: "accessibilityEnabled") as? Bool == true,
        isSelected: object.responds(to: NSSelectorFromString("isAccessibilitySelected"))
          && object.value(forKey: "accessibilitySelected") as? Bool == true,
        frame: object.responds(to: NSSelectorFromString("accessibilityFrame"))
          ? (object.value(forKey: "accessibilityFrame") as? NSValue)?.rectValue ?? .zero : .zero))
    let children = ask("accessibilityChildrenInNavigationOrder") ?? ask("accessibilityChildren")
    for child in children as? [NSObject] ?? [] { collect(child, into: &found) }
  }

  /// Everything that can be pressed or typed in must have a name.
  private func expectNames(_ elements: [Element], atLeast count: Int) {
    let controls = elements.filter { ["AXButton", "AXTextField"].contains($0.role) }
    #expect(controls.count >= count, "\(controls.map(\.label))")
    for control in controls { #expect(!control.label.isEmpty, "\(control)") }
  }

  private var strokes: [InkStroke] {
    [InkStroke(points: (0..<20).map { InkPoint(x: Double($0) * 10, y: 100, width: 2) })]
  }

  @Test("The bar names its controls, and the zoom says its size")
  func bar() {
    let found = elements(
      of: TitleBar(
        document: BarDocument(name: "Rental agreement"), find: .constant(FindState()), zoom: .constant(1.13),
        undo: BarStep("Undo Draw", isEnabled: true), marginIsOpen: false), size: CGSize(width: 1440, height: 700))
    expectNames(found, atLeast: 12)
    func button(_ name: String) -> Element? { found.first { $0.role == "AXButton" && $0.label == name } }
    #expect(button("Undo")?.help == "Undo Draw (⌘Z)" && button("Undo")?.isEnabled == true)
    #expect(button("Redo")?.isEnabled == false)
    #expect(button("Pages")?.isSelected == true && button("Margin")?.isSelected == false)
    #expect(button("Margin")?.help == "Show the margin (⌥⌘M)")
    for name in ["Smaller", "Larger", "View", "Find", "Print", "Save…", "Send a copy"] {
      #expect(button(name) != nil, "\(name)")
    }
    #expect(found.contains { $0.label == "Rental agreement" && $0.role == "AXHeading" })
    #expect(found.contains { $0.label == "Zoom" && $0.value == "113%" && !$0.actions.isEmpty })
  }

  @Test("How the work stands is the value of a button that always has the same name")
  func standing() {
    for status in ["Saved", "Saving…", "Not saved", ""] {
      let bar = TitleBar(
        document: BarDocument(name: "Statement", status: status), find: .constant(FindState()), zoom: .constant(1))
      let found = elements(of: bar, size: CGSize(width: 1440, height: 700)).filter { $0.label == "Your work" }
      #expect(found.map(\.value) == (status.isEmpty ? [] : [status]))
    }
  }

  @Test("The question about the folder names both answers, and the last look has both ways to save")
  func folder() {
    let question = elements(of: FolderSheet(onUse: {}, onEachTime: {}, onClose: {}))
    expectNames(question, atLeast: 2)
    for name in ["Use Documents/margin", "Ask me each time"] { #expect(question.contains { $0.label == name }) }
    for aim in [LastLook.Aim.save, .send] {
      let look = elements(
        of: LastLook(
          state: .ready([]), aim: aim, folder: "margin", onSend: { _ in }, onSave: {}, onRetry: {}, onClose: {}))
      for name in ["Save in “margin”", "Save as…", "Send…"] { #expect(look.contains { $0.label == name }, "\(name)") }
    }
    let print = elements(
      of: LastLook(
        state: .ready([]), aim: .print, folder: "margin", onSend: { _ in }, onSave: {}, onRetry: {}, onClose: {}))
    #expect(!print.contains { $0.label == "Save in “margin”" })
  }

  @Test("While a copy is saved nothing can be pressed twice, and it is said only once that takes a while")
  func savingInLastLook() {
    let words = Words.current.look
    for saysSaving in [false, true] {
      let look = elements(
        of: LastLook(
          state: .ready([]), aim: .save, isSaving: true, saysSaving: saysSaving, folder: "margin", onSend: { _ in },
          onSave: {}, onRetry: {}, onClose: {}))
      for name in ["Save in “margin”", "Save as…"] {
        #expect(look.contains { $0.label == name && !$0.isEnabled }, "\(name)")
      }
      for said in [words.savingTitle, words.saving] {
        #expect(look.contains { $0.words == said } == saysSaving, "\(said): \(look.map(\.words))")
      }
      #expect(look.contains { $0.words == words.title } == !saysSaving)
    }
  }

  @Test("The sheet about earlier work reads what there is, its picture, every way out and whether the box is ticked")
  func again() {
    let picture = Image(nsImage: NSImage(size: CGSize(width: 10, height: 10)))
    let offers = ["Today at 14:32", "Yesterday at 9:10"].map {
      WorkOffer(id: $0, moment: $0, made: "12 answers", image: picture)
    }
    let found = elements(of: AgainSheet(offers: offers, onContinue: { _, _ in }, onFresh: { _ in }, onClose: {}))
    // The box is none of the buttons that are counted here.
    expectNames(found, atLeast: 4)
    #expect(found.contains { $0.words.contains("Today at 14:32. 12 answers.") })
    #expect(found.contains { $0.words.contains("If you start fresh, your earlier work is kept.") })
    #expect(found.contains { $0.label == "The first page with that work" && $0.role == "AXImage" })
    for name in ["Continue", "Start fresh", "Other work…", "Close"] { #expect(found.contains { $0.label == name }) }
    #expect(found.contains { $0.label == "Always continue, and don’t ask" && $0.value == Words.current.general.off })
    let one = elements(
      of: AgainSheet(offers: [offers[0]], onContinue: { _, _ in }, onFresh: { _ in }, onClose: {}))
    #expect(!one.contains { $0.label == "Other work…" })
  }

  @Test("Whether to ask about earlier work is in the settings, with the choice that holds")
  func asksAboutWork() {
    for asks in [true, false] {
      let found = elements(
        of: SettingsView(
          section: .constant(.kept), fields: .constant([]), signatures: [], documents: [],
          asksAboutWork: .constant(asks), onNewSignature: {}, onDeleteSignature: { _ in }, onForget: { _ in },
          onForgetEverything: {}))
      #expect(found.first { $0.label == "Ask me first" }?.isSelected == asks)
      #expect(found.first { $0.label == "Continue with my last work" }?.isSelected == !asks)
    }
  }

  @Test("Where finished PDFs go is a part of the settings, with what can be done about it")
  func finishedPlace() {
    func found(_ place: FinishedPlace) -> [Element] {
      elements(
        of: SettingsView(
          section: .constant(.finished), fields: .constant([]), signatures: [], documents: [], finished: place,
          onNewSignature: {}, onDeleteSignature: { _ in }, onForget: { _ in }, onForgetEverything: {}))
    }
    func isOn(_ name: String, _ elements: [Element]) -> Bool { elements.contains { $0.label == name && $0.isEnabled } }
    let folder = found(.folder(name: "margin", parent: "Documents"))
    #expect(folder.contains { $0.words.contains("“margin”, in Documents") })
    for name in ["Show in Finder", "Change…", "Save it into one folder", "Ask me where each time"] {
      #expect(isOn(name, folder), "\(name)")
    }
    #expect(folder.contains { $0.label == "Save it into one folder" && $0.isSelected })
    let gone = found(.folder(name: "margin", parent: "Documents", isThere: false, isUsed: false))
    #expect(gone.contains { $0.words.contains("This folder can’t be found.") } && !isOn("Show in Finder", gone))
    #expect(isOn("Change…", gone) && gone.contains { $0.label == "Ask me where each time" && $0.isSelected })
    let none = found(.eachTime)
    #expect(isOn("Choose…", none) && !none.contains { $0.label == "Show in Finder" })
    #expect(isOn("Save it into one folder", none), "it asks for a folder first")
  }

  @Test("The open find field has names for the field and both arrows")
  func find() {
    let state = FindState(isOpen: true, text: "deposit", result: .found(current: 3, total: 12))
    let found = elements(of: FindField(find: .constant(state)) { _ in })
    expectNames(found, atLeast: 4)
    #expect(found.contains { $0.value == "3 of 12" })
  }

  /// The toolbar with the options of one tool, in a window of the usual size.
  private func toolbar(
    _ tool: ToolbarTool, _ options: ToolOptions = ToolOptions(), signature: [InkStroke]? = nil,
    yoursIsOpen: Bool = false
  ) -> [Element] {
    let window = Measure.openingWindow
    let view = Toolbar(
      ToolbarMeasure(window: window), lit: .tool(tool), yoursIsOpen: yoursIsOpen, hasOptions: true, onChoose: { _ in }
    ) {
      ToolOptionsRow(tool: tool, options: .constant(options), signature: signature, stamp: "PAID")
    }
    return elements(of: view, size: window)
  }

  @Test("Every tool and option has a name, the tools come first, and the one in hand is selected")
  func tools() throws {
    let found = toolbar(.draw)
    expectNames(found, atLeast: 14 + 3 + 3)
    let tools = try #require(found.firstIndex { $0.label == "Tools" })
    let options = try #require(found.firstIndex { $0.label == "Options for Draw" })
    #expect(tools < options)
    #expect(found.contains { $0.label == "Draw" && $0.help == "Draw (D)" })
    for tool in ToolbarTool.allCases {
      let button = try #require(found.first { $0.role == "AXButton" && $0.label == tool.name }, "\(tool)")
      #expect(button.isSelected == (tool == .draw), "\(tool)")
    }
  }

  @Test("Yours is a switch that is on or off, and no tool that is chosen")
  func yours() throws {
    for isOpen in [false, true] {
      let found = toolbar(.draw, yoursIsOpen: isOpen)
      let yours = try #require(found.first { $0.label == "Yours" })
      #expect(yours.role == "AXCheckBox" && yours.value == (isOpen ? "on" : "off"), "\(yours)")
      #expect(found.filter(\.isSelected).map(\.label).contains("Draw"))
    }
  }

  @Test("The options for signing say what is in them")
  func signing() throws {
    let stroke = InkStroke(points: [InkPoint(x: 0, y: 0, width: 2), InkPoint(x: 60, y: 20, width: 2)])
    let kept = toolbar(.sign, signature: [stroke])
    expectNames(kept, atLeast: 14 + 1)
    #expect(kept.contains { $0.label == "Your signature" } && kept.contains { $0.label == "Another signature…" })
    #expect(toolbar(.sign).contains { $0.label == "Draw your name…" })
  }

  @Test("A card names everything on it, says what it means, what is on and what can't be done now")
  func card() throws {
    let content = CardContent(
      layouts: [
        CardItem(id: "single", symbol: "single", title: "Scroll", isOn: true),
        CardItem(id: "double", symbol: "double", title: "Side by side", isEnabled: false),
      ],
      groups: [
        CardGroup(
          "Look",
          [
            CardItem(id: "lens", symbol: "", art: .magnifier, title: "Magnifier", detail: "A glass over small print"),
            CardItem(id: "dark", symbol: "moon", title: "Dark paper", detail: "Easier on the eyes", isOn: true),
          ]),
        CardGroup(
          "Files", [CardItem(id: "split", symbol: "scissors", title: "Split…", detail: "By chapter", isEnabled: false)]),
      ])
    let found = elements(of: CommandCard(content, lit: .constant(nil)) { _ in })
    expectNames(found, atLeast: 5)
    func button(_ name: String) throws -> Element {
      try #require(found.first { $0.role == "AXButton" && $0.label == name })
    }
    #expect(found.filter { $0.role == "AXHeading" }.map(\.label) == ["Look", "Files"])
    #expect(try button("Scroll").isSelected && !button("Side by side").isSelected)
    #expect(try button("Scroll").isEnabled && !button("Side by side").isEnabled)
    #expect(try button("Magnifier").help == "A glass over small print" && !button("Magnifier").isSelected)
    #expect(try button("Dark paper").isSelected && button("Dark paper").isEnabled)
    #expect(try !button("Split…").isEnabled)
  }

  @Test("With larger text the few words take two lines, and the rows of both columns still line up")
  func largeCard() throws {
    func item(_ id: String, _ detail: String) -> CardItem {
      CardItem(id: id, symbol: "moon", title: id, detail: detail, key: "⌥⇧⌘H")
    }
    let short = "Undo brings it back"
    let groups = [
      CardGroup("One", [item("a", short), item("b", "See what changed in a new version"), item("c", short)]),
      CardGroup("Two", [item("d", short), item("e", short), item("f", short)]),
    ]
    for scale in [1.2, 1.3, 1.45] {
      let card = CommandCard(CardContent(groups: groups), lit: .constant(nil)) { _ in }.environment(
        \.themeOverride, Theme(textScale: scale))
      let rows = elements(of: card).filter { $0.role == "AXButton" }.sorted { $0.label < $1.label }
        .map(\.frame)
      #expect(rows.count == 6 && Set(rows.map(\.height)).count == 1, "\(rows)")
      #expect(rows.prefix(3).map(\.minY) == rows.suffix(3).map(\.minY))
      #expect(rows[0].height > 60, "there is room for the second line")
      let ring = Measure.focusDistance + Measure.focusWidth
      let height = CardMeasure.rowHeight(for: groups[0].items, scale: scale) + 2 * ring
      #expect(abs(rows[0].height - height) < 0.6, "the words didn't make it higher: \(rows[0])")
    }
  }

  @Test("What was found to be private is read by kind, with how often, and whether it goes")
  func hiding() throws {
    func bar(_ covered: Int, _ progress: Double? = nil) -> [Element] {
      elements(
        of: HidingBar(
          kinds: [.init(.name, count: 9, isOn: true), .init(.date, count: 2, isOn: false)],
          chosen: PrivateList.Chosen(details: covered, places: covered * 3, isWhole: covered != 8, staying: []),
          progress: progress, onKind: { _ in }, onHide: {}, onCancel: {}))
    }
    let found = bar(9)
    expectNames(found, atLeast: 4)
    #expect(found.contains { $0.label == "Private details" })
    #expect(try #require(found.first { $0.label == "Names, 9" }).isSelected)
    #expect(try !#require(found.first { $0.label == "Dates, 2" }).isSelected)
    #expect(try #require(found.first { $0.label == "Black out 9 details" }).isEnabled)
    #expect(bar(8).contains { $0.label == "Black out 24 places" }, "a part of one stays")
    #expect(try !#require(bar(0).first { $0.label == "Black out" }).isEnabled)
    let looking = bar(0, 0.5)
    #expect(looking.contains { $0.words.contains("Reading the pages") })
    #expect(looking.contains { $0.label == "Cancel" } && !looking.contains { $0.label == "Names, 9" })
  }

  @Test("What opens a list says what is chosen in it")
  func lists() {
    var options = ToolOptions()
    (options.text.alignment, options.text.ground) = (.centre, .yellow)
    (options.draw.shape, options.draw.isDashed, options.draw.fill) = (.star, true, .white)
    let text = toolbar(.text, options)
    #expect(text.contains { $0.label == "Alignment" && $0.value == "Centre" })
    #expect(text.contains { $0.label == "Background" && $0.value == "Yellow" })
    #expect(text.contains { $0.label == "Font" && $0.value == "System" })
    let shapes = toolbar(.shapes, options)
    #expect(shapes.contains { $0.label == "Star" && $0.isSelected })
    #expect(shapes.contains { $0.label == "Line and fill" && $0.value == "Dashed line, Filled white" })
    #expect(!toolbar(.draw, options).contains { $0.label == "Line and fill" }, "the pen has no use for it")
  }

  @Test("No tool moves when another one is chosen, and nothing in the options when another shape is")
  func toolsStay() {
    func places(_ found: [Element], _ names: [String]) -> [String: CGFloat] {
      let buttons = found.filter { $0.role == "AXButton" && names.contains($0.label) }
      return Dictionary(buttons.map { ($0.label, $0.frame.midX) }, uniquingKeysWith: { first, _ in first })
    }
    let names = ToolbarTool.allCases.map(\.name)
    let before = places(toolbar(.select), names)
    #expect(before.count == 14)
    for tool in [ToolbarTool.fill, .highlight, .findPrivate] {
      #expect(places(toolbar(tool), names) == before, "\(tool)")
    }
    let inside = DrawShape.shapes.map(\.name) + LineWidth.allCases.map(\.name) + Swatch.standard.map(\.name)
    func shape(_ shape: DrawShape) -> [String: CGFloat] {
      var options = ToolOptions()
      options.draw.shape = shape
      return places(toolbar(.shapes, options), inside)
    }
    #expect(shape(.arrow).count == 7 + 3 + 3)
    for other in DrawShape.shapes { #expect(shape(other) == shape(.arrow), "\(other)") }
  }

  @Test("Every button of a note says what it does, and for which blank")
  func noteButtons() {
    let notes = [
      MarginNote(id: "a", kind: .savable, title: "City", anchor: 120),
      MarginNote(
        id: "b", kind: .suggestion("Nora Ellis"), title: "Full name", anchor: 180, others: ["Nora May Ellis"]),
      MarginNote(id: "c", kind: .today("14 March 2026"), title: "Date", anchor: 240),
      MarginNote(id: "d", kind: .heldDetail, title: "Account number", anchor: 300),
    ]
    let labels = elements(
      of: MarginColumn(
        head: MarginHead(title: "Three left", detail: ""), notes: notes, active: "a", onGo: { _ in },
        onUse: { _ in }, onPutBack: { _ in }
      ).frame(width: 296, height: 500)
    ).map(\.label)
    for name in [
      "Keep City for other forms", "Not needed, City", "Use Nora Ellis for Full name", "Others you kept for Full name",
      "Use 14 March 2026 for Date", "Put back Account number",
    ] { #expect(labels.contains(name), "\(name) in \(labels)") }
  }

  @Test("On the way only the note in hand has something to press, and one of it is filled")
  func notesOnTheWay() {
    func buttons(_ stop: MarginNote.Stop) -> [String] {
      let notes = [
        MarginNote(
          id: "a", kind: .stop(stop), title: "Address", anchor: 180,
          others: stop == .proposal("14 Alder Lane") ? ["22 Quill Street"] : []),
        MarginNote(id: "b", kind: .suggestion("Port Ellery"), title: "City", anchor: 320, others: ["Harbour End"]),
      ]
      let column = MarginColumn(
        head: MarginHead(title: "3 of 14", detail: "Return goes on.", words: .toNext), notes: notes, active: "a",
        isOnTheWay: true, onGo: { _ in }, onUse: { _ in }, onPutBack: { _ in })
      return elements(of: column.environment(\.controlPose, .hovered).frame(width: 312, height: 500)).map(\.label)
        .filter { label in ["Use", "Next", "Leave", "Not needed, Address", "Others"].contains { label.hasPrefix($0) } }
    }
    #expect(
      Set(buttons(.proposal("14 Alder Lane"))) == [
        "Use 14 Alder Lane for Address", "Leave Address empty", "Others you kept for Address",
      ])
    #expect(buttons(.bare) == ["Leave Address empty"])
    #expect(buttons(.typed("22 Quill", instead: nil)) == ["Next"])
    #expect(Set(buttons(.typed("22 Quill", instead: "14 Alder Lane"))) == ["Next", "Use 14 Alder Lane for Address"])
    #expect(Set(buttons(.question(isTicked: false))) == ["Next", "Leave Address empty"])
    #expect(buttons(.question(isTicked: true)) == ["Next"])
    #expect(buttons(.line).isEmpty)
  }

  @Test("Every cross in the margin has one size and one place, and never lies on words")
  func crosses() throws {
    let notes = [
      MarginNote(id: "a", kind: .offer("Straighten"), title: "This page is crooked", anchor: 120),
      MarginNote(id: "b", kind: .waiting, title: "Who can we call in an emergency", anchor: 180),
      MarginNote(id: "c", kind: .suggestion("Nora Ellis"), title: "Name", anchor: 240),
      MarginNote(id: "d", kind: .marked(quote: "The rent", remark: nil), title: "", anchor: 300),
      MarginNote(id: "e", kind: .marked(quote: nil, remark: "Ask them"), title: "", anchor: 360),
    ]
    let margin = elements(
      of: MarginColumn(
        head: MarginHead(title: "Two left", detail: ""), notes: notes, active: "c", onGo: { _ in }, onUse: { _ in },
        onPutBack: { _ in }
      ).environment(\.controlPose, .hovered), size: CGSize(width: Measure.margin + Measure.arrowReach, height: 520))
    let index = elements(
      of: IndexPanel(
        tab: .constant(.contents), contents: [], marks: [], isBookmarked: false, onGo: { _ in }, onBookmark: {},
        onCopy: {}, onClose: {}
      ).padding(.leading, Measure.arrowReach), size: CGSize(width: Measure.margin + Measure.arrowReach, height: 520))
    let crosses = margin.filter { $0.label.hasPrefix("Not needed") || $0.label == "Delete" }
    #expect(crosses.count == notes.count, "\(crosses.map(\.label))")
    let close = try #require(index.first { $0.role == "AXButton" && $0.label == "Close" })
    for cross in crosses + [close] {
      #expect(cross.frame.width >= Measure.press && cross.frame.height >= Measure.press, "\(cross)")
      #expect(abs(cross.frame.midX - close.frame.midX) < 0.01, "\(cross)")
    }
    // The words of the widest ones end before it.
    for button in margin where button.label == "Straighten" || button.label.hasPrefix("Use Nora Ellis") {
      // A small button answers two points around itself.
      #expect(button.frame.maxX <= close.frame.minX + 2, "\(button)")
    }
  }

  @Test("A page says its number and can be moved without dragging")
  func pages() throws {
    let pages = (1...3).map { PageItem(id: "\($0)", number: $0, image: nil) }
    let strip = PageStrip(
      pages: pages, staying: [StayingPage(id: "4", name: "My notes", aspect: 1.3)], current: "2",
      selection: .constant([]), onGo: { _ in }, onMove: { _, _ in },
      actions: PageActions(onTurn: { _ in }, onHoldBack: { _ in true }, onDelete: { _ in }, onPutBack: { _, _ in })
    ) { _ in EmptyView() }
    let found = elements(of: strip)
    let page = try #require(found.first { $0.label == "Page 2" })
    #expect(page.value.contains("the page you are on"))
    #expect(Set(page.actions) == ["Move up", "Move down", "Turn", "Leave out", "Delete"])
    // It has no number, and says where it is.
    let staying = try #require(found.first { $0.label == "My notes" })
    #expect(staying.value == "left out" && staying.role == "AXButton")
    #expect(Set(staying.actions) == ["Put back", "Delete"])
  }

  @Test("The margin is read from its head down, and each button says what it is for")
  func margin() throws {
    let notes = [
      MarginNote(id: "a", kind: .suggestion("PE4 7LN"), title: "Postcode", anchor: 160),
      MarginNote(id: "b", kind: .heldDetail, title: "Passport", detail: "5550104728", anchor: 220),
      MarginNote(id: "c", kind: .waiting, title: "Your signature", anchor: 2000, place: "page 2"),
    ]
    let found = elements(
      of: MarginColumn(
        head: MarginHead(title: "One thing left", detail: "A detail is blacked out."), notes: notes, active: "a",
        onGo: { _ in }, onUse: { _ in }, onPutBack: { _ in }))
    expectNames(found, atLeast: 5)
    let head = try #require(found.firstIndex { $0.label.hasPrefix("One thing left") })
    let note = try #require(found.firstIndex { $0.label.hasPrefix("Postcode") })
    #expect(head < note)
    #expect(found.contains { $0.label == "Use PE4 7LN for Postcode" })
    #expect(found.contains { $0.label == "Put back Passport" })
    #expect(found.contains { $0.label == "Your signature, On page 2" })
  }

  @Test("A single note out of view says on which page it is, and on the page in view that it is further down")
  func noteFurtherDown() {
    func foot(_ kind: MarginNote.Kind, _ title: String, inView page: String) -> [String] {
      let note = MarginNote(id: "a", kind: kind, title: title, anchor: 2000, place: "page 2")
      return elements(
        of: MarginColumn(
          head: MarginHead(title: "Page 1 of 3", detail: ""), notes: [note], pageInView: page, onGo: { _ in },
          onUse: { _ in }, onPutBack: { _ in })
      ).map(\.label)
    }
    #expect(foot(.waiting, "Date", inView: "page 1").contains("Date, On page 2"))
    #expect(foot(.waiting, "Date", inView: "page 2").contains("Date, Further down"))
    // *This page* is only said of the one in view.
    let crooked = Words.english.pages.isCrooked
    #expect(foot(.offer("Straighten"), crooked, inView: "page 1").contains("Crooked, On page 2"))
    #expect(foot(.offer("Straighten"), crooked, inView: "page 2").contains(crooked + ", Further down"))
  }

  @Test("A note that stays with its page is read in its turn, and is there while the page is scrolled")
  func stayingNote() throws {
    let notes = [
      MarginNote(id: "a", kind: .comment("Above it"), title: "Ada", anchor: 160),
      MarginNote(id: "b", kind: .offer("Straighten"), title: "This page is crooked", anchor: 260, stays: 210...1_100),
      MarginNote(id: "c", kind: .comment("Under it"), title: "Ben", anchor: 330),
      MarginNote(id: "d", kind: .comment("Further down"), title: "Cleo", anchor: 700),
    ]
    func labels(scrolled scroll: CGFloat) -> [String] {
      elements(
        of: MarginColumn(
          head: MarginHead(title: "Page 1 of 3", detail: ""), notes: notes, scroll: scroll, onGo: { _ in },
          onUse: { _ in }, onPutBack: { _ in }
        ).frame(width: 312, height: 600)
      ).map(\.words)
    }
    func order(_ names: [String], _ labels: [String]) -> [Int] {
      names.compactMap { name in labels.firstIndex { $0.contains(name) } }
    }
    let atRest = labels(scrolled: 0)
    let turns = order(["Page 1 of 3", "Above it", "Straighten", "Under it"], atRest)
    #expect(turns.count == 4 && turns == turns.sorted(), "\(atRest)")
    let further = labels(scrolled: 400)
    #expect(further.contains("Straighten"), "\(further)")
    let above = Words.current.margin.above(2)
    #expect(
      further.contains(above) && !further.contains(Words.current.margin.above(3)), "only the two comments: \(further)")
  }

  @Test("The last look reads each line with its answer")
  func look() {
    let rows = [
      LookRow("Pages", "2 of 3"), LookRow("Signed", "Page 2, as Tenant", second: "Not signed: Landlord, Witness"),
      LookRow("Blanks left", "2 on page 1", needsLook: true, step: .fillIn(count: 2)),
    ]
    let found = elements(
      of: LastLook(
        state: .attention(rows, message: "Two blanks are still empty.", steps: [.fillIn(count: 2)]), onSend: { _ in },
        onSave: {},
        onRetry: {}, onClose: {}))
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.words == "Pages, 2 of 3" })
    #expect(found.contains { $0.words == "Signed, Page 2, as Tenant. Not signed: Landlord, Witness." })
    #expect(found.contains { $0.words == "Blanks left, 2 on page 1, needs a look" })
  }

  @Test("The signature pad says whether something is drawn, and kept ones can be deleted")
  func signature() {
    let kept = [KeptSignature(id: "1", strokes: strokes)]
    let found = elements(of: SignaturePad(ink: strokes, kept: kept, onKeep: { _ in }, onClose: {}))
    expectNames(found, atLeast: 3)
    #expect(found.contains { $0.label == "Signature, 1 stroke" && $0.role == "AXImage" })
    #expect(found.contains { $0.label == "Signature 1" && $0.actions.contains("Delete") })
  }

  @Test("Who signs here is asked with its reason, and each signature says where it stands")
  func whoSigns() {
    let choices = [
      SignatureChoice(
        signature: KeptSignature(id: "1", strokes: strokes), places: [.init(name: "Nora Ellis", pages: [2])]),
      SignatureChoice(signature: KeptSignature(id: "2", strokes: strokes)),
      SignatureChoice(
        signature: KeptSignature(id: "3", strokes: strokes),
        places: [.init(name: "Landlord", pages: [1, 3]), .init(name: nil, pages: [4])]),
    ]
    let question = WhoSignsQuestion(
      reason: Words.english.signature.lineSays("Lena Novak"), choices: choices, isSomebodyNew: false,
      onChoose: { _ in }, onDraw: {}, onClose: {})
    let pad = SignaturePad(onKeep: { _ in }, onClose: {})
    let found = elements(of: SignatureSheet(question: question, pad: pad))
    expectNames(found, atLeast: 5)
    let said = found.map(\.words)
    #expect(
      said.contains { $0.contains("Who signs here?") } && said.contains { $0.contains("The line says Lena Novak.") })
    #expect(found.contains { $0.label == "Signature, at Nora Ellis, page 2" })
    #expect(found.contains { $0.label == "Signature, not in this document yet" })
    #expect(found.contains { $0.label == "Signature, at Landlord, pages 1 and 3, on page 4" })
    #expect(found.contains { $0.label == "Draw another" } && found.contains { $0.label == "Cancel" })
    let party = Words.english.signature.lineIsFor("Tenant", "Landlord")
    #expect(party == "This line is for the Tenant. The one you signed last is the Landlord’s.")
  }

  @Test("The empty window names its documents and how they stand")
  func empty() {
    let recents = [RecentDocument(id: "1", name: "Statement", status: "Two areas blacked out", image: nil)]
    let found = elements(
      of: EmptyWindow(
        recents: recents, accepts: [], onOpen: {}, onPractice: {}, onOpenRecent: { _ in }, onDrop: { _ in false }))
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.label == "What needs doing?" })
    #expect(found.contains { $0.label == "Statement" && $0.value == "Two areas blacked out" })
  }

  @Test("Settings and the question before forgetting are all named", arguments: SettingsSection.allCases)
  func settings(section: SettingsSection) {
    let view = SettingsView(
      section: .constant(section), fields: .constant(DetailField.standard(["name": "Nora Ellis"])),
      signatures: [KeptSignature(id: "1", strokes: strokes)],
      documents: [KeptDocument(id: "1", name: "Statement", detail: "Yesterday")], onNewSignature: {},
      onDeleteSignature: { _ in }, onForget: { _ in }, onForgetEverything: {})
    expectNames(elements(of: view), atLeast: 5)
    let question = elements(of: ForgetSheet(request: .document(name: "Statement"), onForget: {}, onCancel: {}))
    expectNames(question, atLeast: 2)
  }

  @Test("While nothing lasts, the settings don't promise that it does")
  func settingsForNow() {
    func says(_ words: String, in section: SettingsSection, lasts: Bool) -> Bool {
      elements(
        of: SettingsView(
          section: .constant(section), fields: .constant([]), signatures: [], documents: [], lastsAfterQuitting: lasts,
          onNewSignature: {}, onDeleteSignature: { _ in }, onForget: { _ in }, onForgetEverything: {})
      ).contains { $0.words.contains(words) }
    }
    #expect(says("for the next time", in: .signatures, lasts: true))
    #expect(!says("for the next time", in: .signatures, lasts: false))
    #expect(says("until you quit", in: .signatures, lasts: false))
    #expect(says("stays on this Mac", in: .details, lasts: true))
    #expect(!says("stays on this Mac", in: .details, lasts: false))
    #expect(says("until you quit", in: .details, lasts: false))
  }

  @Test("Whatever is there can be forgotten, also if it can't be opened", arguments: [false, true])
  func settingsWithWorkThatCannotBeOpened(isClosed: Bool) {
    func found(hasSetAside: Bool, lasts: Bool) -> [Element] {
      elements(
        of: SettingsView(
          section: .constant(.kept), fields: .constant([]), signatures: [], documents: [], hasSetAside: hasSetAside,
          lastsAfterQuitting: lasts, onNewSignature: {}, onDeleteSignature: { _ in }, onForget: { _ in },
          onForgetEverything: {}))
    }
    func canForget(_ elements: [Element]) -> Bool {
      elements.contains { $0.label == "Forget everything…" && $0.isEnabled }
    }
    let nothing = found(hasSetAside: false, lasts: true)
    #expect(!canForget(nothing) && nothing.contains { $0.words.contains("Nothing yet.") })
    let all = found(hasSetAside: !isClosed, lasts: !isClosed)
    #expect(canForget(all) && !all.contains { $0.words.contains("Nothing yet.") })
    #expect(all.contains { $0.label == "Forget work that can’t be opened" && $0.isEnabled } == !isClosed)
  }

  @Test("Every page of the help is named, and its tools and keys are read in words")
  func help() {
    let keys = [HelpKeyGroup("File", [HelpKey("Send a Copy", "⇧⌘S")])]
    func found(_ section: HelpSection) -> [Element] {
      elements(of: HelpView(section: .constant(section), keys: keys, onReport: {}))
    }
    // macOS doesn't name the parts of a scroller, and nobody can press them there.
    for section in HelpSection.allCases { expectNames(found(section).filter(\.isEnabled), atLeast: 5) }
    #expect(found(.tools).contains { $0.label.hasPrefix("Black out. ") && $0.value == "B" })
    let all = found(.keys)
    #expect(all.contains { $0.label == "Send a Copy" && $0.value == "Shift Command S" })
    #expect(all.contains { $0.label == "Previous blank" && $0.value == "Shift Tab" })
    #expect(all.contains { $0.label == "Move by 10 points" && $0.value.hasPrefix("Shift Left Arrow Right Arrow") })
    #expect(HelpKeyGroup.having("shift command", in: keys) == keys && HelpKeyGroup.having("send", in: keys) == keys)
    #expect(HelpKeyGroup.having("print", in: keys).isEmpty)
    let nowhere = elements(of: HelpView(section: .constant(.tools), keys: [], onReport: nil))
    #expect(!nowhere.contains { $0.label == "Report a problem" })
  }

  @Test("About says what it is, and the sheet for a page says which numbers there are")
  func aboutAndPage() {
    let about = AboutView(
      name: "margin.", version: "0.1", day: nil, icon: nil, licence: DisplayFont.licence, onSource: {})
    let found = elements(of: about)
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.words.contains("Version 0.1") })
    #expect(found.contains { $0.words.contains("GNU General Public License") })
    #expect(found.contains { $0.words.contains("SIL Open Font License") })
    #expect(DisplayFont.licence?.contains("SIL OPEN FONT LICENSE Version 1.1") == true)
    #expect(AboutView.reflowed("TITLE\nOne line\nand more.\n\n-----\nNext") == "TITLE\nOne line and more.\n\nNext")
    let page = elements(of: GoToPageSheet(current: 3, count: 12, onGo: { _ in }, onCancel: {}))
    expectNames(page, atLeast: 3)
    #expect(page.contains { $0.label == "Page number" && $0.value == "3" && $0.help.contains("1 to 12") })
  }

  @Test("A message is read with its button")
  func message() {
    let message = MarginMessage(
      kind: .problem, title: "This copy would replace the PDF you opened.", detail: "Choose another name.",
      action: "Choose…")
    let found = elements(of: MessageStrip(message: message, onAnswer: { _ in }, onClose: {}))
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.words.contains("Choose another name.") })
  }
}
