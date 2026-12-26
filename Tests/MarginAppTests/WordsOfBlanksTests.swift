import AppKit
import DeskKit
import FormReading
import Foundation
import MarginCore
import MarginUI
import Testing
import os

@testable import MarginApp

/// A paper with a question of single boxes, lines with their words at the left, two lines that share their words, and
/// lines to sign for two people.
private enum Clinic {
  static let boxes = ["Allergies", "Asthma"]

  private static func area(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x: x, y: 792 - top - height, width: width, height: height)
  }

  static func box(_ index: Int) -> CGRect { area(72, 150 + CGFloat(index) * 30, 12, 12) }

  static let blanks: [FormBlank] = {
    var blanks = boxes.enumerated().map { index, name in
      FormBlank(id: name, kind: .tick, area: box(index), name: name, isOptional: true)
    }
    blanks += [
      FormBlank(id: "name", kind: .line, area: area(200, 240, 300, 20), name: "Full name"),
      FormBlank(id: "home", kind: .line, area: area(200, 290, 120, 20), name: "Phone"),
      FormBlank(id: "work", kind: .line, area: area(340, 290, 120, 20), name: "Phone"),
      FormBlank(id: "sign", kind: .signature, area: area(200, 340, 300, 24), name: "Signature"),
    ]
    return blanks
  }()

  static func paper() -> Data {
    let data = NSMutableData()
    var page = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &page, nil)
    else { return Data() }
    context.beginPDFPage(nil)
    func write(_ text: String, _ x: CGFloat, _ top: CGFloat) {
      let words = NSAttributedString(string: text, attributes: [.font: NSFont(name: "Helvetica", size: 11) as Any])
      context.textPosition = CGPoint(x: x, y: 792 - top)
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    write("Registration of a patient at the clinic", 72, 90)
    for (index, name) in boxes.enumerated() { write(name, 92, 161 + CGFloat(index) * 30) }
    for (name, top) in [("Full name", 256.0), ("Phone", 306), ("Signature", 360)] { write(name, 72, top) }
    write("Nothing of this leaves the clinic.", 72, 420)
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }
}

/// Blanks that are only found once somebody lets them be, as on a scan.
private struct SlowForm: FormReading {
  final class Gate: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)
    var isOpen: Bool { state.withLock { $0 } }
    func open() { state.withLock { $0 = true } }
  }
  let blanks: [FormBlank]
  let gate: Gate

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    while !gate.isOpen { try await Task.sleep(for: .milliseconds(5)) }
    return FormPage(blanks)
  }
  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

private struct KnownForm: FormReading {
  let blanks: [FormBlank]
  func read(_ page: Page, isAsked: Bool) async throws -> FormPage { FormPage(blanks, isClearlyForm: true) }
  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

/// The printed words of a blank, answers over one another, and typing before anything is found.
extension WindowTests {
  private func clinic(
    _ forms: any FormReading = KnownForm(blanks: Clinic.blanks), waits: Bool = true,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      var engines = Engines.standIns(Keeper(WorkInMemory(signatures: [Writing.signature])))
      engines.forms = forms
      let file = FileManager.default.temporaryDirectory.appending(path: "clinic-\(UUID().uuidString).pdf")
      try Clinic.paper().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: engines)
      defer { hand.close() }
      try #require(hand.open(file))
      hand.model.choose(.fill)
      let page = hand.model.packet.pages[0]
      if waits { try #require(hand.wait(20) { hand.model.blanks[page.id] != nil }) }
      try #require(hand.wait(20) { hand.model.texts.isRead(page) })
      hand.settle(0.3)
      try work(hand)
    }
  }

  private func written(_ blank: String, _ hand: Hand) -> String? {
    hand.model.packet.pages[0].marks.first { $0.answer?.blank == blank }?.answer?.value
  }
  /// In the middle of the printed words, on the page as one reads it.
  private var allergies: (x: CGFloat, y: CGFloat) { (110, 157) }
  private var fullName: (x: CGFloat, y: CGFloat) { (90, 252) }

  // MARK: The printed words

  @Test("With Fill in in hand a click on the words of a box ticks it, and one on those of a line puts the caret there")
  func wordsOfABlank() async throws {
    try await clinic { hand in
      let model = hand.model
      hand.click(hand.onPage(0, allergies.x, allergies.y))
      #expect(written("Allergies", hand) == "✓" && written("Asthma", hand) == nil)
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, allergies.x, allergies.y))
      #expect(written("Allergies", hand) == nil, "and another one takes it away")
      hand.click(hand.onPage(0, fullName.x, fullName.y))
      #expect(model.activeBlank?.blank == "name")
      hand.type("Ada")
      hand.press(.escape)
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, fullName.x, fullName.y))
      hand.type("m")
      #expect(written("name", hand) == "Adam", "the caret comes after what is there")
    }
  }

  @Test("The pointer says so: a hand over the words of a box, a text cursor over those of a line, and the blank is lit")
  func pointerOverWords() async throws {
    try await clinic { hand in
      let id = hand.model.packet.pages[0].id
      @MainActor func lit(_ blank: String) -> BlankLayer.Look.State? {
        hand.desk.litBlanks(on: id).first { $0.blank.id == blank }?.state
      }
      #expect(lit("Allergies") == nil && lit("name") == .waiting)
      hand.mouse(.mouseMoved, hand.onPage(0, allergies.x, allergies.y))
      #expect(hand.desk.pointer == .pointingHand && lit("Allergies") == .pointed)
      hand.mouse(.mouseMoved, hand.onPage(0, fullName.x, fullName.y))
      #expect(hand.desk.pointer == .iBeam)
      #expect(lit("Allergies") == nil)
      #expect(lit("name") == .pointed)
      hand.mouse(.mouseMoved, hand.onPage(0, 300, 600))
      #expect(lit("name") == .waiting)
    }
  }

  @Test("A drag over the words still selects them, a double click takes the word and leaves no tick")
  func wordsAreStillWords() async throws {
    try await clinic { hand in
      let model = hand.model
      hand.drag(from: hand.onPage(0, 74, fullName.y), to: hand.onPage(0, 118, fullName.y))
      #expect(model.hasSelectedWords && model.activeBlank == nil)
      hand.click(hand.onPage(0, 300, 600))
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, allergies.x, allergies.y), clicks: 2)
      #expect(model.selectedText == "Allergies" && written("Allergies", hand) == nil)
      #expect(model.packet.pages[0].marks.isEmpty)
    }
  }

  @Test("With Select in hand a click on the words does nothing, as before")
  func wordsWithSelect() async throws {
    try await clinic { hand in
      hand.model.choose(nil)
      for place in [allergies, fullName] {
        hand.click(hand.onPage(0, place.x, place.y))
        hand.settle(NSEvent.doubleClickInterval)
      }
      #expect(hand.model.packet.pages[0].marks.isEmpty && hand.model.activeBlank == nil)
    }
  }

  @Test("Words that could be meant for two blanks, other words, and those of a line to sign do nothing")
  func wordsOfNoBlank() async throws {
    try await clinic { hand in
      // *Phone* stands before two lines, *Signature* before one to sign, and the last sentence before none.
      for y in [302.0, 356, 416] {
        hand.click(hand.onPage(0, 85, y))
        #expect(hand.model.activeBlank == nil && hand.model.packet.pages[0].marks.isEmpty && hand.model.sheet == nil)
        hand.settle(NSEvent.doubleClickInterval)
      }
    }
  }

  @Test("The words of a date beside somebody else's line lead nowhere")
  func wordsOfSomebodyElse() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory(signatures: [Writing.signature]))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "lease-\(UUID().uuidString).pdf")
      try Papers.lease().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      try #require(hand.open(file))
      let model = hand.model
      model.askForBlanks()
      try #require(hand.wait(20) { model.lookedThrough.isEmpty && model.signers.waiting.count == 5 })
      model.sign(.blank(model.signers.waiting[0]))
      model.choose(.fill)
      let page = model.packet.pages[4]
      model.texts.read(page)
      try #require(hand.wait(20) { model.texts.isRead(page) })
      var (own, others) = (0, 0)
      for word in model.texts.words(on: page) where word.text == "Date" {
        let found = model.blank(labelledAt: CGPoint(x: word.area.midX, y: word.area.midY), on: page)
        if let found {
          own += 1
          #expect(!model.isSomebodyElses(found, at: BlankPlace(page: page.id, blank: found.id)))
        } else {
          others += 1
        }
      }
      #expect(own == 1 && others == 2, "\(own) and \(others)")
    }
  }

  // MARK: Taking away

  /// Somebody has written on the line, and before that made a blank of their own over it and written there as well.
  private func twoOverEachOther(_ hand: Hand) -> (found: BlankPlace, own: BlankPlace) {
    let model = hand.model
    let page = model.packet.pages[0]
    let line = Clinic.blanks.first { $0.id == "name" }?.area ?? .zero
    let own = FormBlank(
      id: "added 1", kind: .line, area: line.insetBy(dx: 4, dy: 0), name: "Added by you", isOptional: true)
    let places = (BlankPlace(page: page.id, blank: "name"), BlankPlace(page: page.id, blank: own.id))
    model.write("Ada Moss", in: places.0)
    model.blankChanges.added[page.id] = [own]
    model.write("Curtis", in: places.1)
    return places
  }

  @Test("A click takes the answer that lies on top, and the cross takes it away with its blank, as one step")
  func answerOnTop() async throws {
    try await clinic { hand in
      let model = hand.model
      let places = twoOverEachOther(hand)
      for tool in [HandTool.fill, nil] {
        model.choose(tool)
        hand.click(hand.onPage(0, 230, 252))
        #expect(model.activeBlank == places.own && model.typedText == "Curtis", "\(String(describing: tool))")
        hand.press(.escape)
        hand.settle(NSEvent.doubleClickInterval)
      }
      hand.click(hand.onPage(0, 230, 252))
      hand.settle(0.3)
      #expect(hand.press("Not needed, Added by you"))
      #expect(
        written("added 1", hand) == nil && written("name", hand) == "Ada Moss" && model.blank(at: places.own) == nil)
      model.undo()
      #expect(written("added 1", hand) == "Curtis" && model.blank(at: places.own) != nil, "one step brings both back")
      model.redo()
      #expect(written("added 1", hand) == nil && model.blank(at: places.own) == nil)
      // Now the one below is on top.
      hand.settle(NSEvent.doubleClickInterval)
      hand.click(hand.onPage(0, 230, 252))
      #expect(model.activeBlank == places.found)
    }
  }

  @Test("The cross never takes a signature away, and several chosen at once keep what is written in them")
  func crossLeavesTheRest() async throws {
    try await clinic { hand in
      let model = hand.model
      let page = model.packet.pages[0].id
      let line = BlankPlace(page: page, blank: "sign")
      model.sign(.blank(line))
      model.ignore(line)
      #expect(model.signature(on: line) != nil)
      model.write("Ada Moss", in: BlankPlace(page: page, blank: "name"))
      model.ignore([BlankPlace(page: page, blank: "name"), BlankPlace(page: page, blank: "home")])
      #expect(written("name", hand) == "Ada Moss")
    }
  }

  // MARK: Too early

  private func early(
    _ blanks: [FormBlank] = Clinic.blanks, _ work: @escaping @MainActor (Hand, SlowForm.Gate) throws -> Void
  ) async throws {
    let gate = SlowForm.Gate()
    try await clinic(SlowForm(blanks: blanks, gate: gate), waits: false) { hand in
      #expect(hand.model.tool == .fill && !hand.model.hasBlanks)
      hand.desk.takeKeyboard()
      try work(hand, gate)
    }
  }

  private func isFound(_ hand: Hand) -> Bool {
    hand.wait(20) { hand.model.lookedThrough.isEmpty && !hand.model.looksForBlanks }
  }

  @Test("Tab and what is typed before the blanks are found go into the first one as soon as it is known")
  func typedBeforeFound() async throws {
    try await early { hand, gate in
      let model = hand.model
      hand.press(.tab)
      // Letters of tools are among them: Draw, Black out, Note.
      hand.type("Bdn")
      hand.press(.delete)
      hand.type("a Moss")
      #expect(model.tool == .fill && model.packet.pages[0].marks.isEmpty)
      gate.open()
      #expect(isFound(hand) && model.activeBlank?.blank == "name")
      #expect(written("name", hand) == "Bda Moss")
      hand.type("er")
      #expect(written("name", hand) == "Bda Mosser", "and it goes on there")
    }
  }

  @Test("If no blank comes nothing is written, the margin says so, and no letter takes up a tool")
  func tooEarlyForNothing() async throws {
    try await early([]) { hand, gate in
      let model = hand.model
      hand.press(.tab)
      hand.type("Ada")
      gate.open()
      #expect(isFound(hand))
      hand.type("d")
      #expect(model.tool == .fill && model.typing == nil && model.packet.pages[0].marks.isEmpty)
      #expect(hand.wait { model.head.title == "No blanks found" })
      // After a pause a letter is one of the tools again.
      hand.settle(1.2)
      hand.type("d")
      #expect(model.tool == .draw)
    }
  }

  enum Meanwhile: CaseIterable, Sendable { case click, tab, enter, escape, arrow, command, tool }

  @Test("Nothing of it is written if anything else was pressed or clicked meanwhile", arguments: Meanwhile.allCases)
  func tooEarlyAndSomethingElse(_ what: Meanwhile) async throws {
    try await early { hand, gate in
      let model = hand.model
      hand.press(.tab)
      hand.type("Ada")
      switch what {
      case .click: hand.click(hand.onPage(0, 300, 600))
      case .tab: hand.press(.tab)
      case .enter: hand.press(.enter)
      case .escape: hand.press(.escape)
      case .arrow: hand.press(.down)
      case .command: hand.command("0")
      case .tool: model.choose(.text)
      }
      if what == .tab || what == .enter {
        hand.type("bd")
        #expect(model.tool == .fill, "and these are no tools either")
      }
      gate.open()
      #expect(isFound(hand))
      hand.settle(0.2)
      #expect(model.packet.pages[0].marks.isEmpty && model.typing == nil)
    }
  }

  @Test("Nobody waits longer than ten seconds: what was typed before is written nowhere")
  func tooEarlyForTooLong() async throws {
    try await early { hand, gate in
      hand.press(.tab)
      hand.type("Ada")
      #expect(hand.wait(15) { hand.model.early == nil })
      gate.open()
      #expect(isFound(hand))
      hand.settle(0.2)
      #expect(hand.model.packet.pages[0].marks.isEmpty && hand.model.typing == nil)
    }
  }

  @Test("It never goes into a line to sign or a box: only a blank that is written in takes letters")
  func tooEarlyForALineToSign() async throws {
    try await early(Clinic.blanks.filter { $0.kind == .tick || $0.kind == .signature }) { hand, gate in
      hand.press(.tab)
      hand.type("Ada")
      gate.open()
      #expect(isFound(hand))
      hand.settle(0.2)
      #expect(hand.model.packet.pages[0].marks.isEmpty && hand.model.sheet == nil && hand.model.typing == nil)
    }
  }
}
