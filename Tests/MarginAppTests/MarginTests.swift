import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

@Suite("When the margin is there")
struct MarginRuleTests {
  @Test("It opens by itself for everything that lies in it, and for nothing else")
  func reasons() {
    let rule = MarginRule()
    #expect(!rule.isOpen(for: []), "beside a letter that is only read")
    for reason in MarginRule.Reason.allCases { #expect(rule.isOpen(for: [reason]), "\(reason)") }
  }

  @Test("It stays after the last blank where it has its room, and goes where it hasn't")
  func afterTheLastBlank() {
    var rule = MarginRule()
    rule.follow([.noBlanks], hasRoom: true)
    #expect(!rule.isOpen(for: []), "nothing was ever to be filled in")
    rule.follow([.form], hasRoom: false)
    #expect(rule.isOpen(for: []), "until it is followed")
    rule.follow([], hasRoom: true)
    #expect(rule.isOpen(for: []))
    rule.follow([], hasRoom: false)
    #expect(!rule.isOpen(for: []))
    rule.follow([], hasRoom: true)
    #expect(!rule.isOpen(for: []), "it doesn't come back for nothing")
  }

  @Test(
    "What the person chose counts until they ask for something in it",
    arguments: [
      // What was chosen, whether something was asked for since, what lies in it, and whether it is open.
      (nil, false, [], false), (nil, true, [], false), (nil, true, [.finding], true),
      (true, false, [], true), (true, true, [], true), (true, false, [.form], true),
      (false, false, [.form], false), (false, false, [.form, .notes], false), (false, true, [.form, .writing], true),
      (false, true, [], false),
    ] as [(Bool?, Bool, Set<MarginRule.Reason>, Bool)])
  func choices(choice: Bool?, hasAsked: Bool, reasons: Set<MarginRule.Reason>, isOpen: Bool) {
    var rule = MarginRule()
    if let choice { rule.choose(choice) }
    if hasAsked { rule.ask() }
    #expect(rule.isOpen(for: reasons) == isOpen)
  }
}

// The margin beside the paper: when it comes, what it takes, and the list of private details in it.
extension WindowTests {
  private func stage(_ hand: Hand) throws -> DocumentStage {
    try #require(hand.desk.scrollView.superview as? DocumentStage)
  }

  private func marginView(_ hand: Hand) throws -> NSView {
    let stage = try stage(hand)
    return try #require(hand.desk.scrollView.subviews.first { $0 is OverlayHost<MarginPart> }, "\(stage)")
  }

  /// How far the paper is from both sides of what is left to it.
  private func isCentred(_ desk: DeskController, with margin: CGFloat) -> Bool {
    let (frame, room) = (desk.layout.sheets[0].frame, desk.scrollView.frame.width)
    return abs(frame.minX - (room - frame.maxX - margin)) <= 1
  }

  @Test(
    "Beside a letter it is closed and the paper has its room. Opened, the paper goes aside and keeps its size",
    arguments: Movement.allCases)
  func marginOfALetter(_ movement: Movement) async throws {
    try await Desk.work(.statement, movement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let view = try marginView(hand)
      let paper = try #require(desk.desk.scrollView.layer)
      hand.settle(0.5)
      #expect(!model.marginIsOpen && view.isHidden && isCentred(desk.desk, with: 0))
      let (zoom, still) = (desk.desk.layout.zoom, paper.animationKeys()?.count ?? 0)
      @MainActor func slides() -> Int { (paper.animationKeys()?.count ?? 0) - still }

      model.switchMargin()
      #expect(hand.wait { !view.isHidden } && isCentred(desk.desk, with: Measure.margin), "its place is there at once")
      #expect(desk.desk.layout.zoom == zoom && view.alphaValue == 1)
      #expect((slides() > 0) == (movement == .moves))
      // Turned round halfway, and back once more.
      model.switchMargin()
      #expect(hand.wait { isCentred(desk.desk, with: 0) } && !view.isHidden, "it is still seen going")
      model.switchMargin()
      #expect(hand.wait { isCentred(desk.desk, with: Measure.margin) } && hand.wait { slides() == 0 })
      #expect(!view.isHidden && view.alphaValue == 1)
      model.switchMargin()
      #expect(hand.wait { view.isHidden && slides() == 0 } && desk.desk.layout.zoom == zoom)
    }
  }

  @Test("Looking for a word and writing a note open it, and it goes again with them. Highlighting moves nothing")
  func marginWhenAsked() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let page = desk.pages[0].id
      desk.readWords()
      hand.settle(0.3)
      model.change {
        try $0.add(Mark(.highlight(Highlight([CGRect(x: 80, y: 600, width: 100, height: 12)]))), to: page)
      }
      #expect(!model.marginIsOpen)
      model.openFind()
      #expect(!model.marginIsOpen, "nothing was looked for yet")
      model.setFind(FindState(isOpen: true, text: "Jan"))
      #expect(model.marginIsOpen && hand.wait { model.shownIndex == .found })
      // The cross of the list leaves only the arrows in the bar.
      model.openIndex(nil)
      #expect(!model.marginIsOpen && model.find.isOpen)
      model.closeFind()

      model.beginRemark(beside: 400, on: page)
      #expect(model.marginIsOpen && hand.wait { hand.window.firstResponder is NSTextView })
      model.switchMargin()
      #expect(!model.marginIsOpen && model.remark == nil)
      #expect(hand.wait { (try? marginView(hand))?.isHidden == true })
      #expect(hand.window.firstResponder === desk.desk.view, "the keys are not left in something that nobody sees")
      model.beginRemark(beside: 400, on: page)
      model.typeRemark("Ask them")
      model.endRemark()
      #expect(model.marginIsOpen, "there is a note beside the page now")
      model.switchMargin()
      model.openIndex(.marks)
      #expect(model.marginIsOpen)
    }
  }

  @Test(
    "It is open beside a form, and what can be done at once is offered with the reason for it",
    arguments: Movement.allCases)
  func marginOfAForm(_ movement: Movement) async throws {
    try await Desk.work(.form, movement, hasSignature: true) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(model.marginIsOpen)
      let known = try #require(model.head.offers.first)
      #expect(known.id == .fillIn && model.head.detail.hasPrefix("Your details fit"))
      let words = Words.current.margin
      #expect(model.whyNext(.sign, model.linesToSign.count) == words.signatureIsMissing(model.linesToSign.count))
      #expect(model.whyNext(.sign, 99) == nil)
      // Closed by hand it stays closed, also while everything is filled in at once.
      model.switchMargin()
      #expect(hand.wait { (try? marginView(hand))?.isHidden == true })
      model.useTheRest()
      #expect(hand.wait(5) { movement == .still ? !desk.marks().isEmpty : desk.desk.closeUp != nil })
      #expect(hand.wait(20) { !model.isWalking && desk.desk.closeUp == nil })
      #expect(desk.marks().count > 2 && !model.marginIsOpen && isCentred(desk.desk, with: 0))
      #expect(try marginView(hand).isHidden)
    }
  }

  @Test("Signing is what comes next once nothing else is left, and waits quietly until then")
  func signingComesLast() async throws {
    try await Desk.work(.agreement, hasSignature: true) { desk in
      #expect(desk.model.head.offers.map(\.id) == [.sign] && desk.model.head.next?.id == .sign)
    }
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "card-\(UUID().uuidString).pdf")
      try PracticePage.pdf(Words.current.practice).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file) && hand.wait(20) { hand.desk.margin.notes.count > 5 })
      let model = hand.model
      let head = model.head
      #expect(head.offers.map(\.id) == [.sign] && head.next == nil && head.others.count == 1, "a form is still empty")
      let last = Set(model.linesToSign + model.datesToSign.map(\.place))
      for page in model.packet.pages {
        for blank in model.blanks(on: page.id) {
          let place = BlankPlace(page: page.id, blank: blank.id)
          if !last.contains(place) { model.ignore(place) }
        }
      }
      #expect(model.head.next?.id == .sign && model.waitingCount == last.count)
    }
  }

  @Test(
    "Picking up Note opens it at once, so that the paper doesn't move under the hand, also if it was closed before",
    arguments: Movement.allCases)
  func marginWithNote(_ movement: Movement) async throws {
    try await Desk.work(.statement, movement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      #expect(!model.marginIsOpen)
      desk.take("n")
      #expect(model.marginIsOpen && hand.wait { (try? marginView(hand))?.isHidden == false })
      let before = desk.desk.layout.sheets[0].frame
      hand.click(hand.onPage(0, 300, 420))
      #expect(model.remark != nil && desk.desk.layout.sheets[0].frame == before)
      #expect(hand.wait { hand.window.firstResponder is NSTextView })
      hand.press(.escape)
      #expect(model.remark == nil && model.tool == .note && desk.isOnPaper, "the keys don't go with the field")
      hand.press(.escape)
      #expect(model.tool == nil && hand.wait { (try? marginView(hand))?.isHidden == true })
      model.switchMargin()
      model.switchMargin()
      #expect(!model.marginIsOpen)
      desk.take("n")
      #expect(model.marginIsOpen, "it is asked for again")
    }
  }

  @Test("Private details are switched in the margin, and in the toolbar only while that is closed")
  func privateDetailsInOnePlace() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding.map { $0.progress == nil && !$0.found.isEmpty } == true })
      hand.settle(0.4)
      let button = Words.current.hiding.hide(model.hiding?.covered.areaCount ?? 0)
      #expect(model.marginIsOpen && hand.frame(of: button).map { $0.minY > hand.underBar } == true)
      model.switchMargin()
      hand.settle(0.5)
      #expect(!model.marginIsOpen && hand.frame(of: button).map { $0.maxY < hand.underBar } == true)
    }
  }

  @Test("Nothing opens it while a button is held on the paper. It comes when that is let go of")
  func marginWaitsForTheHand() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      desk.take("d")
      hand.settle(0.3)
      let start = hand.onPage(0, 200, 400)
      hand.mouse(.leftMouseDown, start)
      hand.mouse(.leftMouseDragged, CGPoint(x: start.x + 40, y: start.y))
      let before = desk.desk.layout.sheets[0].frame
      model.openIndex(.marks)
      hand.settle(0.2)
      #expect(model.marginIsOpen && desk.desk.isHeld && desk.desk.layout.sheets[0].frame == before)
      hand.mouse(.leftMouseDragged, CGPoint(x: start.x + 80, y: start.y))
      hand.mouse(.leftMouseUp, CGPoint(x: start.x + 80, y: start.y))
      #expect(hand.wait { isCentred(desk.desk, with: Measure.margin) })
      #expect(desk.marks().last.map { abs($0.frame.midX - 200) < 60 } == true, "the line is where it was drawn")
    }
  }

  @Test("In a large window it is wide, and in a small one the pages get smaller for it and larger again")
  func marginSizes() async throws {
    try await Desk.work(.statement, size: CGSize(width: 2505, height: 1303)) { desk in
      desk.model.switchMargin()
      #expect(desk.hand.wait { isCentred(desk.desk, with: 400) })
      let view = try marginView(desk.hand)
      #expect(view.frame.width == 400 + Measure.arrowReach)
    }
    try await Desk.work(.statement, size: Measure.smallestWindow) { desk in
      let (hand, model, desk) = (desk.hand, desk.model, desk.desk)
      hand.settle(0.3)
      let zoom = desk.layout.zoom
      model.switchMargin()
      #expect(hand.wait { desk.layout.zoom < zoom } && isCentred(desk, with: Measure.margin))
      #expect(desk.layout.sheets[0].frame.minX >= 0)
      // With the column of saved things they are smaller still, and whichever goes first, they get all of it back.
      let beside = desk.layout.zoom
      model.switchYours()
      #expect(hand.wait { desk.layout.zoom < beside })
      model.switchMargin()
      #expect(hand.wait { desk.layout.zoom > beside - 0.2 } && !model.marginIsOpen)
      model.switchYours()
      #expect(hand.wait { abs(desk.layout.zoom - zoom) < 0.001 })
    }
  }

  @Test("Paper that is wider than the window stays where it is, and what is seen of it ends where the margin begins")
  func marginBesideWidePaper() async throws {
    try await Desk.work(.statement) { desk in
      let (hand, model, desk) = (desk.hand, desk.model, desk.desk)
      desk.setZoom(3)
      hand.settle(0.4)
      let left = desk.layout.sheets[0].frame.minX - desk.origin.x
      model.switchMargin()
      let view = try marginView(hand)
      #expect(hand.wait { !view.isHidden })
      #expect(abs(desk.layout.sheets[0].frame.minX - desk.origin.x - left) <= 1)
      #expect(view.frame.maxX == desk.scrollView.bounds.width)
      #expect(view.frame.minX + Measure.arrowReach == desk.viewport.width)
    }
  }

  @Test("What was found to be private stands in the margin: each kind can be switched, each place ticked and shown")
  func privateList() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.switchMargin()
      #expect(!model.marginIsOpen)
      model.beginHiding()
      #expect(model.marginIsOpen && hand.wait(20) { model.hiding?.progress == nil })
      let hiding = try #require(model.hiding)
      let count = hiding.covered.areaCount
      #expect(hand.wait { hand.frame(of: Words.current.hiding.hide(count)) != nil })
      // A press on a place shows it on its page, also a second time.
      let last = try #require(hiding.found.indices.last { hiding.kinds.contains(hiding.found[$0].kind) })
      let place = hiding.found[last].place
      let number = try #require(model.packet.index(of: place.page)) + 1
      #expect(number > 1)
      for _ in 1...2 {
        hand.scroll(-5_000)
        hand.settle(0.2)
        #expect(!desk.desk.sees(place.page))
        model.goToPrivatePlace(last)
        #expect(hand.wait { desk.desk.sees(place.page) } && model.hiding?.inHand == last)
      }
      let name = try #require(hiding.found.first { $0.kind == .name }).place.text
      // Its box stands before its words, and only decides about it.
      let line = try #require(hand.frame(of: "Show \(name) on page 1"))
      hand.click(CGPoint(x: line.minX + Measure.noteLeading + 8, y: line.midY))
      #expect(model.hiding?.covered.areaCount == count - 1)
      #expect(hand.wait { hand.frame(of: Words.current.hiding.hide(count - 1)) != nil })
      #expect(hand.press("Show \(name) on page 1") && hand.wait { model.hiding?.inHand == 0 })
      let names = hiding.found.filter { $0.kind == .name }.areaCount
      #expect(hand.press("Names, \(names)") && model.hiding?.kinds.contains(.name) == false)
      #expect(hand.wait { hand.frame(of: "Show \(name) on page 1") == nil })
      #expect(hand.press("Cancel") && model.hiding == nil)
    }
  }

  @Test("The keys go from line to line of the list, show each place, and switch it")
  func privateListByKeyboard() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      hand.settle(0.5)
      let hiding = try #require(model.hiding)
      let list = try #require(try marginView(hand).keyPlaces.first)
      #expect(hand.window.makeFirstResponder(list))
      hand.press(.down)
      // The first line is a kind, and the next ones are its places.
      let names = hiding.found.indices.filter { hiding.found[$0].kind == .name }
      #expect(hand.wait { model.hiding?.inHand == names[0] })
      hand.press(.down)
      #expect(hand.wait { model.hiding?.inHand == names[1] })
      hand.key(" ", code: 49)
      #expect(hand.wait { model.hiding?.isCovered(names[1]) == false } && model.hiding?.isCovered(names[0]) == true)
      hand.press(.up)
      hand.press(.up)
      hand.key(" ", code: 49)
      #expect(hand.wait { model.hiding?.kinds.contains(.name) == false })
      hand.press(.escape)
      #expect(model.hiding == nil)
    }
  }
}
