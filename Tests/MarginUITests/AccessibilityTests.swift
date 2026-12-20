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
          && object.value(forKey: "accessibilityEnabled") as? Bool == true))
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
        onZoom: { _ in }, onFindStep: { _ in }, onSend: {}))
    expectNames(found, atLeast: 3)
    #expect(found.contains { $0.label == "Rental agreement" && $0.role == "AXHeading" })
    #expect(found.contains { $0.label == "Zoom" && $0.value == "113%" && !$0.actions.isEmpty })
  }

  @Test("The open find field has names for the field and both arrows")
  func find() {
    let state = FindState(isOpen: true, text: "deposit", result: .found(current: 3, total: 12))
    let found = elements(of: FindField(find: .constant(state)) { _ in })
    expectNames(found, atLeast: 4)
    #expect(found.contains { $0.value == "3 of 12" })
  }

  @Test("Every tool and option has a name, and the tools come first")
  func tray() throws {
    let found = elements(of: Tray(chosen: .draw, options: .constant(ToolOptions())) { _ in }.fixedSize())
    expectNames(found, atLeast: 5 + 5 + 3 + 3)
    let tools = try #require(found.firstIndex { $0.label == "Tools" })
    let options = try #require(found.firstIndex { $0.label == "Options for Draw" })
    #expect(tools < options)
    #expect(found.contains { $0.label == "Draw" && $0.help == "Draw (D)" })
  }

  @Test("The strip for signing says what is in it")
  func signing() throws {
    let stroke = InkStroke(points: [InkPoint(x: 0, y: 0, width: 2), InkPoint(x: 60, y: 20, width: 2)])
    func tray(_ signature: [InkStroke]?) -> some View {
      Tray(chosen: .sign, styled: .sign, options: .constant(ToolOptions()), signature: signature) { _ in }.fixedSize()
    }
    let kept = elements(of: tray([stroke]))
    expectNames(kept, atLeast: 5 + 1)
    #expect(kept.contains { $0.label == "Your signature" } && kept.contains { $0.label == "Another…" })
    #expect(elements(of: tray(nil)).contains { $0.label == "Draw your name…" })
  }

  @Test("A page says its number and can be moved without dragging")
  func pages() throws {
    let pages = (1...3).map { PageItem(id: "\($0)", number: $0, image: nil) }
    let strip = PageStrip(
      pages: pages, current: "2", selection: .constant([]), onGo: { _ in }, onMove: { _, _ in }
    ) { _ in EmptyView() }
    let found = elements(of: strip)
    let page = try #require(found.first { $0.label == "Page 2" })
    #expect(page.value.contains("the page you are on"))
    #expect(Set(page.actions) == ["Move up", "Move down"])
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
        head: MarginHead(title: "One thing left", detail: "A detail is held back."), notes: notes, active: "a",
        onGo: { _ in }, onUse: { _ in }, onPutBack: { _ in }))
    expectNames(found, atLeast: 5)
    let head = try #require(found.firstIndex { $0.label.hasPrefix("One thing left") })
    let note = try #require(found.firstIndex { $0.label.hasPrefix("Postcode") })
    #expect(head < note)
    #expect(found.contains { $0.label == "Use PE4 7LN" })
    #expect(found.contains { $0.label == "Put back Passport" })
    #expect(found.contains { $0.label == "Your signature, Further down, page 2" })
  }

  @Test("The last look reads each line with its answer")
  func look() {
    let rows = [LookRow("Pages", "2 of 3"), LookRow("Blanks left", "2 on page 1", needsLook: true)]
    let found = elements(
      of: LastLook(
        state: .attention(rows, message: "Two blanks are still empty.", canSend: true), onSend: { _ in }, onSave: {},
        onRetry: {}, onClose: {}))
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.words == "Pages, 2 of 3" })
    #expect(found.contains { $0.words == "Blanks left, 2 on page 1, needs a look" })
  }

  @Test("The signature pad says whether something is drawn, and kept ones can be deleted")
  func signature() {
    let kept = [KeptSignature(id: "1", strokes: strokes)]
    let found = elements(of: SignaturePad(strokes: strokes, kept: kept, onKeep: { _ in }, onClose: {}))
    expectNames(found, atLeast: 3)
    #expect(found.contains { $0.label == "Signature, 1 stroke" && $0.role == "AXImage" })
    #expect(found.contains { $0.label == "Signature 1" && $0.actions.contains("Delete") })
  }

  @Test("The empty window names its documents and how they stand")
  func empty() {
    let recents = [RecentDocument(id: "1", name: "Statement", status: "Two details held back", image: nil)]
    let found = elements(
      of: EmptyWindow(recents: recents, accepts: [], onOpen: {}, onOpenRecent: { _ in }, onDrop: { _ in false }))
    expectNames(found, atLeast: 2)
    #expect(found.contains { $0.label == "What needs doing?" })
    #expect(found.contains { $0.label == "Statement" && $0.value == "Two details held back" })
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
    #expect(says("They stay on this Mac", in: .details, lasts: true))
    #expect(!says("They stay on this Mac", in: .details, lasts: false))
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
    #expect(!canForget(nothing) && nothing.contains { $0.words.contains("Nothing is kept") })
    let all = found(hasSetAside: !isClosed, lasts: !isClosed)
    #expect(canForget(all) && !all.contains { $0.words.contains("Nothing is kept") })
    #expect(all.contains { $0.label == "Forget what was set aside" && $0.isEnabled } == !isClosed)
  }

  @Test("Every page of the help is named, and its tools and keys are read in words")
  func help() {
    let keys = [HelpKeyGroup("File", [HelpKey("Send a Copy", "⇧⌘S")])]
    func found(_ section: HelpSection) -> [Element] {
      elements(of: HelpView(section: .constant(section), keys: keys, onReport: {}))
    }
    // The list of keys adds only a scroller, whose parts macOS doesn't name.
    for section in HelpSection.allCases where section != .keys { expectNames(found(section), atLeast: 5) }
    #expect(found(.tools).contains { $0.label.hasPrefix("Black out. ") && $0.value == "B" })
    let all = found(.keys)
    #expect(all.contains { $0.label == "Send a Copy" && $0.value == "Shift Command S" })
    #expect(all.contains { $0.label == "Previous blank" && $0.value == "Shift Tab" })
    #expect(all.contains { $0.label == "Move by 10 points" && $0.value.hasPrefix("Shift Left Arrow Right Arrow") })
    let nowhere = elements(of: HelpView(section: .constant(.tools), keys: [], onReport: nil))
    #expect(!nowhere.contains { $0.label == "Report a problem" })
  }

  @Test("About says what it is, and the sheet for a page says which numbers there are")
  func aboutAndPage() {
    let about = AboutView(name: "margin.", version: "0.1", icon: nil, licence: DisplayFont.licence, onSource: {})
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
