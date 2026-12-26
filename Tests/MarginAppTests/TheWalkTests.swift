import AppKit
import DeskKit
import FormReading
import Foundation
import MarginCore
import MarginUI
import Testing
import os

@testable import MarginApp

/// A form whose pages are found one after another, as on a scan: each only once somebody says so.
private struct LateForm: FormReading {
  let form: GivenForm
  let found: Found

  /// The pages that may be found by now.
  final class Found: Sendable {
    private let pages: OSAllocatedUnfairLock<Set<Int>>
    init(_ pages: Set<Int>) { self.pages = OSAllocatedUnfairLock(initialState: pages) }
    func find(_ page: Int) { pages.withLock { _ = $0.insert(page) } }
    func has(_ page: Int) -> Bool { pages.withLock { $0.contains(page) } }
  }

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    while let (_, index) = page.source, !found.has(index) { try await Task.sleep(for: .milliseconds(5)) }
    return try await form.read(page, isAsked: isAsked)
  }

  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

/// Going through every blank that waits, one after another, up to the line to sign.
extension WindowTests {
  // MARK: The papers

  private static func line(_ row: Int, _ name: String, _ kind: DetailKind? = nil) -> FormBlank {
    let line = Papers.longFormLine(row)
    return FormBlank(
      id: name, kind: .line, area: CGRect(x: line.minX, y: 792 - line.maxY, width: line.width, height: 22), name: name,
      detail: kind)
  }

  private static func signature(_ row: Int, _ name: String = "Your signature") -> FormBlank {
    var blank = line(row, name)
    blank.kind = .signature
    return blank
  }

  private static func boxes(_ row: Int, _ question: String, _ names: [String]) -> [FormBlank] {
    let line = Papers.longFormLine(row)
    let choice = FormBlank.Choice(id: question, name: question)
    return names.enumerated().map { index, name in
      FormBlank(
        id: name, kind: .tick, area: CGRect(x: 80 + CGFloat(index) * 60, y: 792 - line.maxY, width: 12, height: 12),
        name: name, choice: choice)
    }
  }

  /// Twelve blanks on two pages, five of them with a proposal, and a line to sign.
  private static let twelve = [
    [
      line(0, "Your name", .name), line(1, "Occupation"), line(2, "Phone", .phone), line(3, "Employer"),
      line(4, "Address", .address), line(5, "Income"), line(6, "City", .city), line(7, "Postcode", .postcode),
    ],
    [line(0, "Pets"), line(1, "Vehicles"), line(2, "Reference"), line(3, "Remarks"), signature(5)],
  ]

  private func walk(
    _ pages: [[FormBlank]], hasSignature: Bool = true, details: [DetailKind: String] = Engines.nora,
    size: CGSize = Hand.usualSize, movement: Movement = .moves, late: LateForm.Found? = nil,
    _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop(movement) {
      let keeper = Keeper(WorkInMemory(details: details, signatures: hasSignature ? [Writing.signature] : []))
      var engines = Engines.standIns(keeper)
      let form = GivenForm(pages: pages)
      engines.forms = late.map { LateForm(form: form, found: $0) } ?? form
      let file = FileManager.default.temporaryDirectory.appending(path: "walk-\(UUID().uuidString).pdf")
      try Papers.longForm(pages.count).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: engines, size: size)
      defer { hand.close() }
      try #require(hand.open(file))
      hand.model.choose(.fill)
      let count = pages.indices.count { late?.has($0) != false }
      try #require(hand.wait(20) { hand.model.packet.pages.count { hand.model.blanks[$0.id] != nil } >= count })
      hand.settle(0.3)
      try work(hand)
    }
  }

  private func inHand(_ hand: Hand) -> String? {
    hand.model.activeBlank.flatMap { hand.model.blank(at: $0)?.name }
  }

  private func value(_ name: String, _ hand: Hand) -> String? {
    hand.model.packet.pages.flatMap(\.marks).first { $0.answer?.blank == name }?.answer?.value
  }

  private func note(_ hand: Hand) -> MarginNote.Kind? {
    hand.desk.margin.notes.first { $0.id == hand.desk.margin.active }?.kind
  }

  // MARK: From one end to the other

  @Test("Twelve blanks are done with the keyboard alone up to the signature, and that with one click")
  func withTheKeyboard() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      #expect(model.head.title == "13 left to fill" && model.head.next?.title == "Go through 13 blanks")
      hand.press(.enter)
      for index in 1...12 {
        #expect(model.head.title == "\(index) of 13" && model.head.next == nil, "\(index)")
        #expect(model.head.offers.first?.id == .stop, "always in the same place")
        if let proposed = model.proposalInHand {
          #expect(model.head.detail == "Return uses it. Tab goes on without it.")
          #expect(self.note(hand) == .stop(.proposal(proposed.value)))
        } else {
          #expect(model.head.detail == "Type, then press Return." && self.note(hand) == .stop(.bare))
          hand.type("Olive")
          #expect(model.head.detail == "Return goes on." && self.note(hand) == .stop(.typed("Olive", instead: nil)))
        }
        // Only as long as two more have a proposal is there a rest to use.
        let rest = model.fillable.count { $0.place != model.activeBlank }
        #expect(model.head.offers.contains { $0.id == .useTheRest } == (rest > 1), "\(index)")
        hand.press(.enter)
      }
      #expect(model.packet.pages.map(\.marks.count) == [8, 4])
      #expect(self.value("Address", hand) == Engines.nora[.address] && self.value("Pets", hand) == "Olive")

      #expect(model.isAtLastStop && self.inHand(hand) == "Your signature")
      #expect(model.head.title == "Only your signature is left" && model.head.detail == "")
      #expect(model.head.next?.title == "Sign")
      #expect(
        hand.desk.accessibility.said
          == "Only your signature is left. Your signature, page 2, 13 of 13. Space signs.")
      // Nobody signs by drumming Return through a form, and Delete doesn't take the line away.
      for key in [Hand.Key.enter, .enter, .delete] { hand.press(key) }
      #expect(model.isAtLastStop && model.packet.pages[1].marks.count == 4)

      #expect(hand.pressInMargin("Sign"))
      #expect(model.packet.pages[1].marks.count(where: \.isSignature) == 1 && model.goingThrough == nil)
      #expect(model.head.title == "Ready to send" && model.head.detail == "Filled in and signed." && model.head.isDone)
      #expect(model.head.next?.id == .send && model.head.next?.title == "Send a copy")
      model.undo()
      #expect(model.waitingCount == 1 && model.head.next?.title == "Sign", "the signature is one step")
    }
  }

  @Test("Tab leaves a blank waiting, Delete says that it isn't needed, and Undo goes back to each of them")
  func tabDeleteAndUndo() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.press(.tab)
      #expect(self.inHand(hand) == "Occupation" && model.waitingCount == 13, "the name still waits")
      hand.press(.delete)
      #expect(self.inHand(hand) == "Phone" && model.waitingCount == 12, "and this one isn't needed")
      #expect(model.head.title == "3 of 13", "the number is that of the stops")
      hand.press(.enter)
      hand.type("Foundry Lane")
      hand.press(.enter)
      #expect(self.inHand(hand) == "Address" && model.head.title == "5 of 13")

      // Back, one after another: what was typed, what was used, what was left empty.
      hand.command("z")
      #expect(self.inHand(hand) == "Employer" && model.head.title == "4 of 13")
      while self.value("Employer", hand) != nil { hand.command("z") }
      #expect(self.inHand(hand) == "Employer" && self.note(hand) == .stop(.bare))
      hand.command("z")
      #expect(
        self.inHand(hand) == "Phone" && model.proposalInHand?.value == "555-0104" && self.value("Phone", hand) == nil)
      hand.command("z")
      #expect(self.inHand(hand) == "Occupation" && model.waitingCount == 13 && model.head.title == "2 of 13")
      // And forward again.
      hand.command("z", .shift)
      #expect(self.inHand(hand) == "Phone" && model.waitingCount == 12, "it isn't needed again, so the next one comes")
      hand.command("z", .shift)
      #expect(self.inHand(hand) == "Phone" && self.value("Phone", hand) == "555-0104")
      #expect(
        self.note(hand) == .stop(.typed("555-0104", instead: nil))
          || self.note(hand) == .stop(.typed("555-0104", instead: "555-0104")))
      // Shift-Tab goes back from stop to stop, past what isn't there any more.
      hand.press(.backTab)
      #expect(self.inHand(hand) == "Your name" && model.head.title == "1 of 13")
      hand.press(.backTab)
      #expect(self.inHand(hand) == "Your name", "nothing is before it")

      // With Tab over the rest it ends at the last blank: nobody signs a form that is still empty.
      for _ in 0..<12 where model.goingThrough != nil { hand.press(.tab) }
      #expect(
        model.goingThrough == nil && model.activeBlank == nil
          && !model.packet.pages[1].marks.contains(where: \.isSignature))
      #expect(model.head.title == "11 left to fill" && model.head.next?.title == "Go through 11 blanks")
      #expect(hand.desk.accessibility.said.hasPrefix("11 left to fill."))
    }
  }

  @Test("It begins at the first blank in view, comes round to those above, and numbers them in that order")
  func beginsWhereOneIs() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      let second = model.packet.pages[1]
      hand.desk.reveal(second.id, CGRect(x: 0, y: 0, width: 612, height: 60), isGentle: false)
      hand.settle(0.3)
      let first = second.id
      #expect(hand.desk.isAboveView(model.packet.pages[0].id, Self.line(0, "").area))
      model.take(.fillIn)
      #expect(model.activeBlank?.page == first && model.head.title == "1 of 13")
      let start = try #require(self.inHand(hand))
      var seen: [String] = []
      while let name = self.inHand(hand), !model.isAtLastStop, seen.count < 20 {
        seen.append(name)
        #expect(model.head.title == "\(seen.count) of 13")
        if model.proposalInHand == nil { hand.type("x") }
        hand.press(.enter)
      }
      let order = Self.twelve.joined().filter { $0.kind != .signature }.map(\.name)
      let from = try #require(order.firstIndex(of: start))
      #expect(from >= 8 && seen == Array(order[from...]) + Array(order[..<from]), "\(seen)")
      #expect(model.isAtLastStop && model.head.title == "Only your signature is left")
    }
  }

  @Test("A form without a line to sign ends with Send a copy, which opens the last look", arguments: Movement.allCases)
  func withoutSignature(_ movement: Movement) async throws {
    let form = [[Self.line(0, "Your name", .name), Self.line(1, "Pets")]]
    try await walk(form, movement: movement) { hand in
      let model = hand.model
      #expect(model.head.next?.title == "Go through 2 blanks")
      hand.press(.enter)
      hand.press(.enter)
      hand.press(.delete)
      #expect(model.goingThrough == nil && model.head.title == "Ready to send")
      #expect(model.head.detail == "Filled in, one left empty.")
      #expect(hand.desk.accessibility.said == "Ready to send. Filled in, one left empty.")
      hand.press(.enter)
      #expect(model.sheet == nil, "Return sends nothing")
      model.undo()
      hand.press(.tab)
      hand.type("Two cats")
      hand.press(.escape)
      #expect(model.head.detail == "Everything is filled in.")
      #expect(hand.pressInMargin("Send a copy"))
      #expect(model.sheet?.isLook == true)
      #expect(hand.wait(20) { if case .lastLook(.working) = model.sheet { false } else { true } })
      guard case .lastLook(.ready) = model.sheet else {
        return #expect(Bool(false), "\(String(describing: model.sheet))")
      }
    }
  }

  // MARK: Questions

  @Test("A question is one stop: the arrows go from box to box, Space or a click ticks, and Return goes on")
  func question() async throws {
    let form = [
      [Self.line(0, "Your name", .name)] + Self.boxes(1, "Do you smoke?", ["Yes", "No"])
        + [Self.line(2, "Pets"), Self.signature(4)]
    ]
    try await walk(form) { hand in
      let model = hand.model
      #expect(model.head.next?.title == "Go through 4 blanks" && model.waitingCount == 4)
      hand.press(.enter)
      hand.press(.enter)
      #expect(model.head.title == "2 of 4" && model.head.detail == "Space ticks, Return goes on.")
      #expect(self.note(hand) == .stop(.question(isTicked: false)))
      #expect(
        hand.desk.accessibility.said
          == "Do you smoke?, page 1, 2 of 4, Yes, box 1 of 2, not ticked. Space ticks, Return goes on. "
          + "Delete leaves it empty.")
      hand.press(.right)
      #expect(self.inHand(hand) == "No" && hand.desk.accessibility.said == "No, box 2 of 2, not ticked")
      hand.press(.down)
      #expect(
        self.inHand(hand) == "No" && model.packet.pages[0].marks.count == 1, "it stops at the end and ticks nothing")
      hand.key(" ", code: 49)
      #expect(self.value("No", hand) == "✓" && model.goingThrough != nil && model.head.title == "2 of 4")
      #expect(hand.desk.accessibility.said == "No, box 2 of 2, ticked")
      #expect(self.note(hand) == .stop(.question(isTicked: true)))
      // A click on the other one, which can only have the one tick between them.
      let yes = try #require(Self.boxes(1, "", ["Yes"]).first).area
      hand.wait { !hand.desk.isMoving }
      hand.click(hand.onPage(0, yes.midX, 792 - yes.midY))
      #expect(self.value("Yes", hand) == "✓" && self.value("No", hand) == nil && self.inHand(hand) == "Yes")
      #expect(model.goingThrough != nil && model.head.title == "2 of 4")
      hand.press(.enter)
      #expect(self.inHand(hand) == "Pets" && model.head.title == "3 of 4")
      model.undo()
      #expect(model.head.title == "2 of 4" && self.value("No", hand) == "✓", "a tick is a step like any other")
      // Without one, Delete says that nobody has to answer.
      model.undo()
      #expect(self.note(hand) == .stop(.question(isTicked: false)))
      hand.press(.delete)
      #expect(self.inHand(hand) == "Pets" && model.waitingCount == 2)
      model.undo()
      #expect(model.waitingCount == 3 && model.head.title == "2 of 4")
      // Return without a tick leaves it waiting.
      hand.press(.enter)
      #expect(self.inHand(hand) == "Pets" && model.waitingCount == 3)
    }
  }

  @Test("At a question the space between two words ticks nothing, and one right after coming there does")
  func lettersAtAQuestion() async throws {
    let form = [
      [Self.line(0, "Your name", .name)] + Self.boxes(1, "Do you smoke?", ["Yes", "No"]) + [Self.line(2, "Pets")]
    ]
    try await walk(form) { hand in
      hand.press(.enter)
      hand.press(.enter)
      #expect(self.inHand(hand) == "Yes")
      hand.type("Flat 2, High Street")
      #expect(self.value("Yes", hand) == nil && self.inHand(hand) == "Yes")
      // Another box is another beginning.
      hand.press(.right)
      hand.key(" ", code: 49)
      #expect(self.value("No", hand) == "✓")
      hand.model.undo()
      hand.press(.enter)
      hand.press(.backTab)
      let here = try #require(self.inHand(hand))
      hand.key(" ", code: 49)
      #expect(self.value(here, hand) == "✓", "right after somebody has come there")
    }
  }

  @Test("A single box is no stop. A click ticks it and leaves the hand where it is")
  func singleBox() async throws {
    var news = try #require(Self.boxes(1, "", ["Send me news"]).first)
    (news.choice, news.isOptional) = (nil, true)
    let form = [[Self.line(0, "Occupation"), news, Self.line(2, "Pets")]]
    try await walk(form) { hand in
      let model = hand.model
      #expect(model.stopCount == 2)
      model.take(.fillIn)
      hand.type("Baker")
      hand.wait { !hand.desk.isMoving }
      hand.click(hand.onPage(0, news.area.midX, 792 - news.area.midY))
      hand.settle(0.2)
      #expect(self.value("Send me news", hand) == "✓")
      #expect(self.inHand(hand) == "Occupation" && model.goingThrough != nil)
      hand.type("s")
      #expect(self.value("Occupation", hand) == "Bakers", "the letters still go there")
    }
  }

  // MARK: What comes in between

  @Test("Blanks that are found on the way join in at their place, and the number grows without a word")
  func foundOnTheWay() async throws {
    let found = LateForm.Found([1])
    let pages = [
      [Self.line(0, "Your name", .name), Self.line(1, "Occupation")], [Self.line(0, "Pets"), Self.line(1, "Vehicles")],
      [Self.line(0, "Remarks"), Self.signature(3)],
    ]
    try await Desk.onRunLoop {
      var engines = Engines.standIns(Keeper(WorkInMemory(details: Engines.nora, signatures: [Writing.signature])))
      engines.forms = LateForm(form: GivenForm(pages: pages), found: found)
      let file = FileManager.default.temporaryDirectory.appending(path: "walk-\(UUID().uuidString).pdf")
      try Papers.longForm(3).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: engines)
      defer { hand.close() }
      try #require(hand.open(file))
      let model = hand.model
      let ids = model.packet.pages.map(\.id)
      // The second page is the one in view, and is found first.
      found.find(0)
      try #require(hand.wait(20) { model.blanks[ids[0]] != nil && model.blanks[ids[1]] != nil })
      model.choose(.fill)
      hand.settle(0.2)
      #expect(model.stopCount == 4 && model.blanks[ids[2]] == nil)
      model.take(.fillIn)
      hand.press(.enter)
      #expect(self.inHand(hand) == "Occupation" && model.head.title == "2 of 4")
      hand.type("Bak")
      let said = hand.desk.accessibility.said
      found.find(2)
      #expect(hand.wait(20) { model.blanks[ids[2]] != nil })
      #expect(hand.wait { model.head.title == "2 of 6" }, "\(model.head.title)")
      #expect(self.value("Occupation", hand) == "Bak" && self.inHand(hand) == "Occupation")
      #expect(hand.desk.accessibility.said == said && hand.desk.margin.head.title == "2 of 6")
      hand.type("er")
      for _ in 0..<4 {
        hand.press(.enter)
        if !model.isAtLastStop { hand.type("x") }
      }
      #expect(self.value("Occupation", hand) == "Baker" && model.isAtLastStop && model.packet.pages[2].marks.count == 1)
    }
  }

  @Test("What is answered in another way meanwhile is passed over, and the numbers stay")
  func answeredMeanwhile() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      model.take(.fillIn)
      let page = model.packet.pages[0].id
      model.write("Baker", in: BlankPlace(page: page, blank: "Occupation"))
      #expect(model.head.title == "1 of 13")
      hand.press(.enter)
      #expect(self.inHand(hand) == "Phone" && model.head.title == "3 of 13")
      // The small cross on another note leaves the hand where it is as well.
      model.ignore(BlankPlace(page: page, blank: "Employer"))
      #expect(self.inHand(hand) == "Phone" && model.goingThrough != nil)
      // And so does one of the things in Yours, which goes where the hand is.
      let name = try #require(model.savedThings.first { $0.value == "Nora Ellis" })
      model.takeSaved(name.id)
      #expect(
        self.value("Phone", hand) == "Nora Ellis" && self.inHand(hand) == "Address" && model.head.title == "5 of 13")
    }
  }

  @Test("A key that is held down goes on once, and never empties or fills in what comes next")
  func heldOnTheWay() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      @MainActor func hold(_ key: Hand.Key) {
        let event = key.event
        @MainActor func send(_ type: NSEvent.EventType, isHeld: Bool = false) {
          let event = NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: event.flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: hand.window.windowNumber, context: nil,
            characters: event.letters, charactersIgnoringModifiers: event.letters, isARepeat: isHeld,
            keyCode: event.code)
          if let event { hand.window.sendEvent(event) }
          hand.settle(0.01)
        }
        send(.keyDown)
        for _ in 0..<8 { send(.keyDown, isHeld: true) }
        send(.keyUp)
      }
      // The Return that begins it is still down.
      hold(.enter)
      #expect(self.inHand(hand) == "Your name" && model.packet.pages[0].marks.isEmpty)
      hold(.enter)
      #expect(self.inHand(hand) == "Occupation" && model.packet.pages[0].marks.count == 1)
      hold(.tab)
      #expect(self.inHand(hand) == "Phone" && model.head.title == "3 of 13")
      hold(.delete)
      #expect(self.inHand(hand) == "Employer" && model.waitingCount == 11, "one isn't needed, and not nine")
      // Letters go one after another, and it stops where there are none left.
      hand.type("Bak")
      hold(.delete)
      #expect(self.inHand(hand) == "Employer" && self.value("Employer", hand) == nil && model.waitingCount == 11)
      hand.settle(1.1)
      hand.press(.delete)
      #expect(self.inHand(hand) == "Address" && model.waitingCount == 10)
    }
  }

  @Test("Use puts the proposal in the place of what was typed, with the button and with Command-Return")
  func useAfterTyping() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.type("No")
      #expect(self.note(hand) == .stop(.typed("No", instead: "Nora Ellis")) && model.head.detail == "Return goes on.")
      #expect(hand.press("Use Nora Ellis for Your name"))
      #expect(self.value("Your name", hand) == "Nora Ellis" && self.inHand(hand) == "Occupation")
      model.undo()
      #expect(self.value("Your name", hand) == "No" && self.inHand(hand) == "Your name", "one step back")
      #expect(self.note(hand) == .stop(.typed("No", instead: "Nora Ellis")))
      hand.command("\r")
      #expect(self.value("Your name", hand) == "Nora Ellis" && self.inHand(hand) == "Occupation")
      // Something else that is typed stays, with Return and with Next.
      hand.press(.tab)
      hand.type("555-0177")
      #expect(hand.press("Next"))
      #expect(self.value("Phone", hand) == "555-0177" && self.inHand(hand) == "Employer")
    }
  }

  private static func block(_ row: Int, _ name: String, _ kind: DetailKind? = nil) -> FormBlank {
    var blank = line(row, name, kind)
    blank.kind = .block
    blank.area = blank.area.insetBy(dx: 0, dy: -18)
    return blank
  }

  @Test("In a large blank Return begins a line once something is typed, and Tab, Next and Command-Return go on")
  func largeBlank() async throws {
    let form = [
      [
        Self.block(0, "Address", .address), Self.block(2, "Remarks"), Self.block(4, "Reasons"), Self.block(6, "Wishes"),
        Self.line(8, "Pets"),
      ]
    ]
    try await walk(form) { hand in
      let model = hand.model
      model.take(.fillIn)
      #expect(model.head.detail == "Return uses it. Tab goes on without it.")
      hand.type("1")
      hand.command("\r")
      #expect(self.value("Address", hand) == "1" && self.inHand(hand) == "Remarks", "what was typed stays")
      hand.press(.backTab)
      #expect(hand.press("Use " + (Engines.nora[.address] ?? "") + " for Address"))
      #expect(self.value("Address", hand) == Engines.nora[.address] && self.inHand(hand) == "Remarks")
      model.undo()
      model.undo()
      #expect(self.inHand(hand) == "Address" && model.proposalInHand != nil)
      hand.press(.enter)
      #expect(self.value("Address", hand) == Engines.nora[.address] && self.inHand(hand) == "Remarks")
      #expect(model.head.detail == "Type, then press Tab.")
      hand.type("Ring")
      #expect(model.head.detail == "Tab goes on.")
      hand.press(.enter)
      hand.type("twice")
      #expect(self.value("Remarks", hand) == "Ring\ntwice" && self.inHand(hand) == "Remarks")
      hand.press(.tab)
      #expect(self.value("Remarks", hand) == "Ring\ntwice" && self.inHand(hand) == "Reasons")
      hand.type("Work")
      #expect(hand.press("Next"))
      #expect(self.inHand(hand) == "Wishes")
      hand.type("None")
      hand.command("\r")
      #expect(self.value("Wishes", hand) == "None" && self.inHand(hand) == "Pets")
      // An empty one is left like any other.
      hand.press(.backTab)
      hand.press(.backTab)
      hand.command("a")
      hand.press(.delete)
      #expect(self.value("Reasons", hand) == nil)
      hand.press(.enter)
      #expect(self.inHand(hand) == "Pets" && self.value("Reasons", hand) == nil, "past the one that is done")
    }
  }

  @Test(
    "The second line of an address in the last blank stays there, and nothing that is typed at the line to sign signs it",
    arguments: ["12 High Street", "high street", "flat 2, high street"])
  func addressBeforeTheSignature(_ second: String) async throws {
    try await walk([[Self.block(1, "Address of the landlord"), Self.signature(5)]]) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.type("Flat 2")
      hand.press(.enter)
      hand.type(second)
      #expect(self.value("Address of the landlord", hand) == "Flat 2\n" + second)
      hand.press(.tab)
      #expect(model.isAtLastStop)
      // Somebody types on without looking, and pauses.
      hand.settle(0.8)
      hand.type(second)
      #expect(hand.desk.accessibility.said == "This is the line to sign.")
      hand.settle(0.8)
      hand.key(" ", code: 49)
      #expect(!model.packet.pages[0].marks.contains(where: \.isSignature) && model.isAtLastStop)
    }
  }

  @Test("Space signs at the line as a key of its own, and not in the moment somebody comes there")
  func spaceSigns() async throws {
    try await walk([[Self.line(1, "Pets"), Self.signature(5)]]) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.type("Cat")
      hand.press(.enter)
      hand.key(" ", code: 49)
      #expect(model.isAtLastStop && model.packet.pages[0].marks.count == 1, "it still belongs to what was typed")
      hand.settle(0.7)
      hand.key(" ", code: 49)
      #expect(model.packet.pages[0].marks.contains(where: \.isSignature) && model.goingThrough == nil)
    }
  }

  @Test("Today isn't written where nobody was shown it: at the date of something else, with all the rest or by its key")
  func datesOfSomethingElse() async throws {
    var accident = Self.line(0, "Date of accident")
    accident.date = DateAsked(label: "Date of accident", printed: "")
    let form = [
      [accident, Self.line(1, "Your name", .name), Self.line(2, "Phone", .phone), Self.line(3, "City", .city)]
    ]
    try await walk(form) { hand in
      let model = hand.model
      model.take(.fillIn)
      #expect(self.inHand(hand) == "Date of accident" && model.proposalInHand == nil)
      hand.command("\r")
      #expect(self.value("Date of accident", hand) == nil && self.inHand(hand) == "Your name", "it only goes on")
      hand.press(.backTab)
      #expect(self.inHand(hand) == "Date of accident" && hand.pressInMargin("Use all the rest"))
      #expect(hand.wait(30) { !model.isWalking })
      #expect(self.value("Your name", hand) != nil && self.value("City", hand) != nil)
      #expect(self.value("Date of accident", hand) == nil && model.waitingCount == 1)
    }
  }

  @Test("Whoever takes back a word with a few presses too many leaves no blank by it")
  func tooManyDeletes() async throws {
    let form = [
      [
        Self.line(0, "Occupation"), Self.line(1, "Your name", .name), Self.line(2, "Phone", .phone),
        Self.line(3, "Pets"),
      ]
    ]
    try await walk(form) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.type("Vett")
      for _ in 0..<9 { hand.press(.delete) }
      #expect(self.value("Occupation", hand) == nil && self.inHand(hand) == "Occupation" && model.waitingCount == 4)
      // After a pause it says what it always says, and once.
      hand.settle(1.1)
      hand.press(.delete)
      hand.press(.delete)
      #expect(self.inHand(hand) == "Your name" && model.waitingCount == 3)
      // And at once if something else was pressed since.
      hand.press(.tab)
      hand.press(.delete)
      #expect(self.inHand(hand) == "Pets" && model.waitingCount == 2)
    }
  }

  @Test("Escape and Stop end it in the middle, and what is left is offered again")
  func endsInTheMiddle() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.press(.enter)
      hand.press(.escape)
      #expect(model.goingThrough == nil && model.activeBlank == nil && self.value("Your name", hand) != nil)
      #expect(model.head.title == "12 left to fill" && model.head.next?.title == "Go through 12 blanks")
      hand.press(.enter)
      #expect(self.inHand(hand) == "Occupation" && model.head.title == "1 of 12")
      #expect(hand.pressInMargin("Stop"))
      #expect(model.goingThrough == nil && model.head.next?.title == "Go through 12 blanks")
      // The ordinary Tab goes on from there as ever, and never begins it.
      hand.press(.tab)
      #expect(self.inHand(hand) == "Occupation" && model.goingThrough == nil)
      hand.press(.tab)
      #expect(self.inHand(hand) == "Phone" && model.goingThrough == nil)
    }
  }

  enum Between: CaseIterable, Sendable { case delete, undoPage, turn, contents, tool, resize, grid, crop }

  @Test("Whatever else is done in the middle leaves nobody at a blank that is gone", arguments: Between.allCases)
  func somethingElse(_ what: Between) async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      let ids = model.packet.pages.map(\.id)
      if what == .undoPage {
        // The second page comes back, and goes again under the hand.
        model.delete(pages: [ids[1]])
        model.undo()
        hand.desk.reveal(ids[0], nil, isGentle: false)
        hand.settle(0.3)
      }
      model.take(.fillIn)
      for _ in 0..<8 { hand.press(.tab) }
      #expect(self.inHand(hand) == "Pets" && model.activeBlank?.page == ids[1])
      switch what {
      case .delete: model.delete(pages: [ids[1]])
      case .undoPage: model.redo()
      case .turn: model.turnPages([ids[1]])
      case .contents: model.openIndex(.contents)
      case .tool: model.choose(.draw)
      case .resize: hand.window.setContentSize(CGSize(width: 900, height: 600))
      case .grid: model.toggleGrid()
      case .crop: model.beginCropping()
      }
      hand.settle(0.4)
      let stays = what == .resize
      #expect((model.goingThrough != nil) == stays && (model.activeBlank != nil) == stays)
      #expect(model.goingThrough == nil || model.activeBlank.flatMap(model.blank(at:)) != nil)
      if what == .crop { #expect(model.head.offers.isEmpty, "only the bar of the crop has a filled button") }
      if stays {
        #expect(model.head.title == "9 of 13")
        hand.type("Cat")
        hand.wait { !hand.desk.isMoving }
        #expect(hand.desk.typedCaret.map(hand.desk.visible.contains) == true, "the caret is in view")
        #expect(self.value("Pets", hand) == "Cat")
      } else {
        #expect(!model.head.title.contains(" of 13"))
      }
    }
  }

  // MARK: Close

  private func isSeen(_ area: CGRect, on page: Page.ID, _ hand: Hand) -> Bool {
    guard let sheet = hand.desk.sheet(of: page) else { return false }
    let beside = hand.desk.viewport.width - (hand.desk.place.marginStands ? 0 : hand.desk.place.marginWidth)
    let seen = CGRect(origin: hand.desk.origin, size: CGSize(width: beside, height: hand.desk.viewport.height))
    return seen.contains(sheet.onDesk(area))
  }

  @Test(
    "The paper comes close to every stop, a question as a whole and the line to sign, and goes back at the end",
    arguments: Movement.allCases)
  func comesClose(_ movement: Movement) async throws {
    let form = [
      [Self.line(0, "Your name", .name)] + Self.boxes(1, "Do you smoke?", ["Yes", "No"]) + [Self.line(6, "Pets")],
      [Self.line(0, "Remarks"), Self.signature(3)],
    ]
    try await walk(form, movement: movement) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let (far, home) = (desk.place.zoom, desk.origin)
      @MainActor func rest() {
        hand.wait { !desk.isMoving }
        hand.settle(0.1)
      }
      model.take(.fillIn)
      rest()
      let close = desk.place.zoom
      #expect(close > far * 1.3)
      hand.press(.tab)
      rest()
      let boxes = Self.boxes(1, "", ["Yes", "No"]).map(\.area)
      #expect(desk.place.zoom == close && isSeen(boxes[0].union(boxes[1]), on: model.packet.pages[0].id, hand))
      hand.press(.right)
      rest()
      #expect(desk.place.zoom == close && self.inHand(hand) == "No")
      // Escape leads back to where one was.
      hand.press(.escape)
      rest()
      #expect(abs(desk.place.zoom - far) < 0.001 && abs(desk.origin.y - home.y) < 1)

      model.take(.fillIn)
      while !model.isAtLastStop, model.goingThrough != nil {
        if self.inHand(hand) == "Yes" { hand.key(" ", code: 49) } else if model.proposalInHand == nil { hand.type("x") }
        hand.press(.enter)
      }
      rest()
      let line = Self.signature(3).area
      #expect(model.isAtLastStop && desk.place.zoom == close)
      #expect(self.isSeen(line.insetBy(dx: line.width * 0.3, dy: 0), on: model.packet.pages[1].id, hand))
      #expect(hand.pressInMargin("Sign"))
      rest()
      #expect(model.goingThrough == nil && desk.closeSize == nil && abs(desk.place.zoom - far) < 0.001)
      #expect(self.isSeen(line, on: model.packet.pages[1].id, hand), "the last one stays in view")
    }
  }

  @Test("After the last blank that isn't needed the paper takes back its size with the place of it in view")
  func keepsTheLastInView() async throws {
    try await walk([[Self.line(0, "Your name", .name)], [Self.line(4, "Pets")]]) { hand in
      let (model, desk) = (hand.model, hand.desk)
      let far = desk.place.zoom
      model.take(.fillIn)
      hand.press(.enter)
      hand.press(.delete)
      hand.wait { !desk.isMoving }
      hand.settle(0.2)
      #expect(model.goingThrough == nil && abs(desk.place.zoom - far) < 0.001)
      #expect(self.isSeen(Self.line(4, "").area, on: model.packet.pages[1].id, hand))
    }
  }

  // MARK: Several who sign

  @Test("In a lease with three parties the walk leads to the first line, and the person says which one is theirs")
  func threeParties() async throws {
    try await Desk.onRunLoop {
      let hand = Hand(
        engines: .real(Keeper(WorkInMemory(details: [.name: "Nora Ellis"], signatures: [Writing.signature]))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "lease-\(UUID().uuidString).pdf")
      try Papers.lease().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      try #require(hand.open(file))
      let model = hand.model
      model.askForBlanks()
      try #require(hand.wait(20) { model.lookedThrough.isEmpty && !model.signers.waiting.isEmpty })
      #expect(
        model.stopsLeft == 0 && model.stopCount == 1, "the dates come after the signature that says whose they are")
      let lines = model.signers.waiting
      model.sign(.blank(lines[0]))
      hand.press(.escape)
      // Now the lines of the landlord and the witness are nobody's stops, and nor are their dates.
      #expect(model.signers.own == [lines[1], lines[2]])
      let dates = model.known.totals.asked - model.stopsLeft
      #expect(dates == 2 && model.stopsLeft == 3 && model.stopCount == 4)
      model.goThrough()
      for number in 1...3 {
        #expect(model.head.title == "\(number) of 4" && model.proposalInHand != nil)
        hand.press(.enter)
      }
      #expect(model.isAtLastStop && model.activeBlank == lines[1] && model.head.detail == "")
      model.take(.signHere)
      #expect(model.signature(on: lines[1]) != nil && model.goingThrough == nil)
      #expect(
        model.head.next?.title.hasPrefix("Sign") == true && model.waitingCount == 1, "the last of them is offered")
      model.take(.sign)
      model.hurry()
      #expect(model.waitingCount == 0 && model.head.title == "Ready to send" && model.head.next?.id == .send)
      #expect(model.head.note?.replacingOccurrences(of: "\u{a0}", with: " ") == "Landlord and Witness stay empty.")
      #expect(
        !model.allBlanks.contains {
          $0.blank.kind == .signature && $0.blank.signer?.party != "Tenant" && !model.isEmpty($0.blank, at: $0.place)
        })
    }
  }

  // MARK: The margin

  @Test("The margin stays at the end to say so, also in the smallest window", arguments: [false, true])
  func marginStays(_ isSmall: Bool) async throws {
    try await walk(
      [[Self.line(0, "Your name", .name), Self.line(1, "City", .city)]],
      size: isSmall ? Measure.smallestWindow : Hand.usualSize
    ) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.press(.enter)
      hand.press(.enter)
      hand.settle(0.5)
      #expect(model.marginIsOpen && hand.desk.margin.head.isDone)
      #expect(hand.frame(of: "Contents and notes") != nil)
    }
  }

  @Test(
    "Lines with printed words that aren't counted are spoken of once the rest is done, and only until somebody was there"
  )
  func linesThatMayNeedNothing() async throws {
    func form() -> [[FormBlank]] {
      var spare = Self.line(1, "Second name")
      spare.isOptional = true
      return [[Self.line(0, "Your name", .name), spare]]
    }
    try await walk(form()) { hand in
      let model = hand.model
      let page = model.packet.pages[0].id
      #expect(model.waitingCount == 1 && model.head.next?.title == "Go to it")
      #expect(hand.desk.litBlanks(on: page).map(\.isQuiet) == [false, true])
      model.take(.fillIn)
      hand.press(.enter)
      #expect(model.head.title == "One line still empty" && model.head.detail == "It may not need anything.")
      #expect(model.head.offers.map(\.title) == ["Go to it", "Not needed"] && !model.head.isDone)
      model.take(.goToSpare)
      #expect(self.inHand(hand) == "Second name" && model.goingThrough == nil)
      hand.press(.escape)
      #expect(model.head.title == "Ready to send" && model.head.detail == "Everything is filled in.")
    }
    try await walk(form()) { hand in
      let model = hand.model
      model.take(.fillIn)
      hand.press(.enter)
      model.take(.leaveSpare)
      #expect(model.head.title == "Ready to send" && model.head.detail == "Everything is filled in.")
      model.undo()
      #expect(model.head.title == "One line still empty")
    }
  }

  @Test("While earlier work is asked about there is no filled button, and it comes a moment after the answer")
  func waitsForTheAnswer() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      model.letOffersWait()
      #expect(model.head.offers.isEmpty && model.head.title == "13 left to fill")
      #expect(hand.wait { model.head.next?.id == .fillIn && hand.desk.margin.head.next?.id == .fillIn })
    }
  }

  @Test("A press on the words of the head goes to what waits next, and only the sign opens the contents")
  func wordsOfTheHead() async throws {
    try await walk(Self.twelve) { hand in
      let model = hand.model
      #expect(model.head.words == .toNext)
      #expect(hand.press("13 left to fill, " + model.head.detail))
      #expect(self.inHand(hand) == "Your name" && model.indexTab == nil)
      hand.press(.escape)
      #expect(hand.press("Contents and notes"))
      #expect(model.indexTab == .contents)
    }
  }
}
