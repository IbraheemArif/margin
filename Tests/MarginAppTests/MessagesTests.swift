import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// What the window says, and when it is gone again.

extension WindowTests {
  /// Covers her name on page 1, which is written on page 2 as well.
  @MainActor
  private func coverTheName(_ desk: Desk) {
    desk.desk.reveal(desk.pages[0].id, nil, isGentle: false)
    desk.hand.settle(0.5)
    desk.take("b")
    desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
    #expect(desk.hand.wait { desk.model.message?.title == "“Nora Ellis” is on page 2 too." })
  }

  @Test("The offer to cover the same goes with its reason, and knows the pages by their numbers")
  func offer() async throws {
    try await Desk.work(.agreement) { desk in
      let pages = desk.pages.map(\.id)
      self.coverTheName(desk)
      #expect(desk.model.message?.detail == "It would still be in the copy.")
      // The page is another one now, and turned it looks different.
      desk.model.movePages([pages[2]], to: 0)
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 3 too.")
      // The name is still written there, only somewhere else on the paper.
      desk.model.turnPages([pages[1]])
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 3 too.")
      #expect(desk.hand.wait { desk.model.offerLook == nil })
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 3 too.")

      desk.hand.command("z")
      desk.hand.command("z")
      desk.hand.command("z")
      #expect(desk.marks().isEmpty && desk.model.message == nil)
      self.coverTheName(desk)
      desk.hand.command("z")
      #expect(desk.model.message == nil, "nothing is black any more")

      self.coverTheName(desk)
      desk.model.holdBack([pages[1]])
      #expect(desk.model.message == nil, "that page doesn't go")
      desk.model.putBack(pages[1])

      desk.hand.command("z")
      desk.hand.command("z")
      desk.hand.command("z")
      self.coverTheName(desk)
      desk.hand.press("Black out there too")
      #expect(desk.marks(1).compactMap { $0.blackout?.text } == ["Nora Ellis"])
      #expect(desk.model.message == nil)
    }
  }

  @Test("The button of the offer says what it does after pages were held back")
  func buttonOfTheOffer() async throws {
    try await Desk.report(3) { desk in
      // Each page was signed with the same number.
      for page in desk.pages { desk.model.add(.text("4417 9901", at: CGPoint(x: 400, y: 700), on: page), to: page.id) }
      desk.model.blackOut(
        [Cover(area: CGRect(x: 390, y: 680, width: 120, height: 30), text: "4417 9901")], on: desk.pages[0].id)
      #expect(desk.hand.wait { desk.model.message?.title == "“4417 9901” is in 2 more places." })
      #expect(desk.model.message?.action == "Black out all")
      desk.model.holdBack([desk.pages[1].id])
      #expect(desk.model.message?.title == "“4417 9901” is on page 2 too.")
      #expect(desk.model.message?.action == "Black out there too")
      desk.hand.press("Black out there too")
      #expect(desk.marks(1).count == 2 && desk.model.message == nil)
    }
  }

  @Test("That no copy was made is said until something about the pages is different, or another is")
  func problemOfACopy() async throws {
    try await Desk.work(.agreement) { desk in
      let stopped = Problem.copyFailed
      desk.model.say(.failed(stopped), of: desk.pages[0].id)
      #expect(desk.model.message?.title == "No copy was made.")
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.marks().count == 1 && desk.model.message == nil)
      desk.model.say(.failed(stopped), of: desk.pages[0].id)
      desk.hand.command("s")
      #expect(desk.hand.wait(40) { desk.model.copyToSend != nil })
      desk.hand.press(.escape)
      #expect(desk.model.sheet == nil && desk.model.message == nil)
    }
  }

  @Test("An offer that is still on its way when the black is taken back is never made")
  func lateOffer() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.mouse(.leftMouseDown, desk.hand.onPage(0, 183, 526))
      for x in [190.0, 200, 212] {
        desk.hand.mouse(.leftMouseDragged, desk.hand.onPage(0, x, 526))
      }
      desk.hand.mouse(.leftMouseUp, desk.hand.onPage(0, 212, 526))
      #expect(desk.marks().count == 1)
      desk.model.undo()
      desk.hand.settle(0.8)
      #expect(desk.model.message == nil && desk.model.offers.isEmpty)
    }
  }

  @Test("What only tells something isn't said while an offer is open, and not afterwards either")
  func offerAndANotice() async throws {
    try await Desk.work(.agreement) { desk in
      self.coverTheName(desk)
      desk.model.say("Saved as “Copy”.")
      #expect(desk.model.message?.title == "“Nora Ellis” is on page 2 too.")
      #expect(desk.hand.press("Close") && desk.hand.controller.state.shown == nil)
      desk.model.say("Saved as “Another”.")
      desk.hand.settle(0.4)
      #expect(desk.model.message?.title == "Saved as “Another”.")
    }
  }

  @Test("A double click closes one message, and not the one under it")
  func closingOneMessage() async throws {
    try await Desk.work(.agreement) { desk in
      let state = desk.hand.controller.state
      for name in ["One", "Two"] { state.messages.say(Notice(Words.Saying(name), id: name)) }
      desk.hand.settle(0.6)
      for left in [["One"], []] {
        let cross = try #require(desk.hand.frame(of: "Close"))
        desk.doubleClick(CGPoint(x: cross.midX, y: cross.midY))
        #expect(state.messages.all.map(\.id) == left)
        desk.hand.settle(NSEvent.doubleClickInterval)
      }
    }
  }

  @Test("What only tells something goes after five seconds, with a button after eight, and not under the pointer")
  func goesByItself() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model, state) = (desk.hand, desk.model, desk.hand.controller.state)
      @MainActor func seconds(_ button: String?) -> Double {
        model.say("Saved as “Copy”.", button: button)
        let start = Date()
        hand.wait(12) { state.shown == nil }
        return Date().timeIntervalSince(start)
      }
      #expect((4.8...6).contains(seconds(nil)))
      #expect((7.8...9).contains(seconds("Show")))
      // With the next thing that is done it goes at once.
      model.say("Saved as “Copy”.")
      hand.command("r")
      #expect(state.shown == nil)
      model.say("Saved as “Copy”.")
      hand.settle(0.5)
      let cross = try #require(hand.frame(of: "Close"))
      hand.point(at: CGPoint(x: cross.midX - 60, y: cross.midY))
      hand.settle(6)
      #expect(state.shown != nil, "somebody is reading it")
      hand.point(at: CGPoint(x: 400, y: 700))
      #expect(hand.wait(6) { state.shown == nil })
    }
  }

  @Test("A question about earlier work waits behind what puts a copy in danger, and goes with its document")
  func questionAndDanger() async throws {
    try await Desk.work(.agreement) { desk in
      let state = desk.hand.controller.state
      self.coverTheName(desk)
      state.messages.say(Notice(Words.Saying("Something else"), id: "else"))
      #expect(state.messages.all.map(\.id) == [SameElsewhere.id, "else"])
      state.model = nil
      #expect(state.messages.all.map(\.id) == ["else"], "it isn't about the document")
    }
  }

  @Test("Escape closes a message once nothing is in hand any more")
  func escapeForMessages() async throws {
    try await Desk.work(.agreement) { desk in
      self.coverTheName(desk)
      desk.hand.press(.escape)
      #expect(desk.model.tool == nil && desk.model.message != nil)
      desk.hand.press(.escape)
      #expect(desk.model.message == nil)
      // Also what isn't about the document, and from the small pages.
      desk.hand.controller.state.messages.say(Notice(Words.Saying("Something else"), id: "else"))
      desk.hand.click(Desk.small(0))
      desk.hand.press(.escape)
      #expect(desk.hand.controller.state.shown == nil)
    }
    try await Desk.work(.nothing) { desk in
      desk.hand.controller.state.messages.say(Notice(Words.Saying("Something"), id: "opening"))
      desk.hand.press(.escape)
      #expect(desk.hand.controller.state.shown == nil)
    }
  }

  @Test("That something couldn't be done is of no interest once something else was")
  func problemOfAChange() async throws {
    try await Desk.report(3) { desk in
      desk.hand.click(Desk.small(0))
      desk.hand.command("a")
      desk.hand.press(.delete)
      #expect(desk.model.message?.title.hasPrefix("One page has to stay") == true)
      desk.hand.command("r")
      #expect(desk.pages.allSatisfy { $0.turn.count == 1 } && desk.model.message == nil)
    }
  }

  @Test("That no copy can be made with something black on so many pages can be read, also when more is offered")
  func whyThereIsNoCopy() async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      try #require(hand.open(desk.files.add(StrangeFiles.text(302), named: "Book.pdf")))
      let line = CGRect(x: 126, y: 47, width: 60, height: 12)
      desk.model.blackOut([Cover(area: line, text: "Nora Ellis")], on: desk.pages[3].id)
      let why = Words.current.look.cannotBeMade
      #expect(desk.model.message?.title == why)
      #expect(hand.wait(60) { desk.model.isSaid(SameElsewhere.id) })
      #expect(desk.model.message?.title == why, "nobody has read it yet")
      desk.model.messages.endShown(nil)
      #expect(desk.model.message?.id == SameElsewhere.id)
      hand.command("z")
      #expect(desk.model.message == nil)
    }
  }

  @Test("Thirty things done quickly say at most one thing at a time, and six seconds later nothing is said")
  func thirtyThings() async throws {
    try await Desk.work(.form, hasSignature: true) { desk in
      let (model, hand, state) = (desk.model, desk.hand, desk.hand.controller.state)
      let first = desk.pages[0].id
      @MainActor func last() -> Page.ID { desk.pages.last?.id ?? first }
      @MainActor func waiting() -> BlankPlace? {
        model.noteFacts.lazy.compactMap { if case .blank(let place) = $0.target { place } else { nil } }.first
      }
      let things: [(String, @MainActor () -> Void)] = [
        ("add", { model.insertBlankPage(after: first) }), ("turn", { hand.command("r") }),
        ("add", { model.insertBlankPage(after: first) }), ("add", { model.insertBlankPage(after: first) }),
        ("leave out", { model.holdBack([last()]) }),
        ("put back", { if let id = model.lastHeldBack { model.putBack(id) } }),
        ("delete", { model.delete(pages: [last()]) }), ("undo", { hand.command("z") }),
        ("delete", { model.delete(pages: [last()]) }),
        (
          "black out",
          { model.blackOut([Cover(area: CGRect(x: 60, y: 60, width: 80, height: 20), text: nil)], on: last()) }
        ), ("not needed", { waiting().map { model.ignore($0) } }),
        ("not needed", { waiting().map { model.ignore($0) } }),
        ("not needed", { waiting().map { model.ignore($0) } }), ("not needed", { waiting().map { model.ignore($0) } }),
        (
          "stamp",
          {
            if let stamp = model.savedThings.first(where: { $0.kind == .stamp }), let page = desk.pages.last {
              model.putDown(stamp.id, at: CGPoint(x: 300, y: 500), on: page)
            }
          }
        ), ("turn", { model.turnPages([last()]) }), ("fill in all", { model.useTheRest() }),
        ("hurry", { model.hurry() }),
        ("sign", { model.take(.sign) }), ("hurry", { model.hurry() }), ("undo", { hand.command("z") }),
        (
          "watermark",
          {
            model.beginLabels(.watermark)
            model.labels?.words = "DRAFT"
            model.putLabels()
          }
        ),
        (
          "numbers",
          {
            model.beginLabels(.numbers)
            model.putLabels()
          }
        ),
        (
          "crop",
          {
            model.go(to: last())
            model.beginCropping()
            model.cropping?.box = .box(CGRect(x: 60, y: 300, width: 400, height: 400))
            model.crop(isEverywhere: false)
          }
        ), ("not needed", { waiting().map { model.ignore($0) } }),
        ("not needed", { waiting().map { model.ignore($0) } }),
        ("highlight", { model.add(.box(CGRect(x: 80, y: 80, width: 40, height: 40)), to: last()) }),
        ("move", { model.movePages([last()], to: 0) }), ("turn", { model.turnPages([first]) }),
        ("delete", { model.delete(pages: [last()]) }),
      ]
      #expect(things.count == 30)
      var seen: [String] = []
      @MainActor func look() {
        if let title = state.shown?.title, seen.last != title { seen.append(title) }
      }
      for (_, work) in things {
        work()
        look()
        hand.settle(0.05)
        look()
      }
      let end = Date()
      #expect(
        hand.wait(40) {
          look()
          return state.shown == nil
        })
      let seconds = Date().timeIntervalSince(end)
      #expect(seconds < 6, "the last one was gone after \(seconds) seconds, and these were seen: \(seen)")
      #expect(seen.isEmpty, "all of it can be seen on the pages: \(seen)")
    }
  }
}

@MainActor
@Suite("What is said, and what is left out")
struct SayingTests {
  private func notice(_ id: String, _ kind: MarginMessage.Kind = .problem, isDanger: Bool = false) -> Notice {
    Notice(Words.Saying(id), kind, id: id, isDanger: isDanger)
  }

  private func said(_ notices: [Notice]) -> [String] {
    let messages = Messages()
    for notice in notices { messages.say(notice) }
    return messages.all.map(\.id)
  }

  @Test("Of what only tells something there is only the last one, and none beside what is open")
  func telling() {
    #expect(said([notice("a", .notice), notice("b", .notice)]) == ["b"])
    #expect(said([notice("a", .notice), notice("b")]) == ["b"])
    #expect(said([notice("a"), notice("b", .notice)]) == ["a"])
    #expect(said([notice("a", .question), notice("b", .notice)]) == ["a"])
  }

  @Test("Two things are open at most, the more important one first, and no danger is ever left out")
  func open() {
    #expect(said([notice("a"), notice("b"), notice("c")]) == ["c", "b"])
    #expect(said([notice("danger", isDanger: true), notice("a"), notice("b")]) == ["danger", "b"])
    #expect(said([notice("a"), notice("b", .question), notice("danger", isDanger: true)]) == ["danger", "b"])
    let dangers = ["1", "2", "3"].map { notice($0, isDanger: true) }
    #expect(said([notice("a")] + dangers) == ["3", "2", "1"])
    #expect(said(dangers + [notice("a")]) == ["3", "2", "1"])
    var own = notice("own", isDanger: true)
    own.isOfDocument = true
    #expect(
      said([own, notice("danger", isDanger: true), notice("a")]) == ["own", "danger"], "the document comes first")
    own.isDanger = false
    #expect(said([notice("a"), own, notice("b")]) == ["own", "b"], "what is new is seen at least once")
  }

  @Test("Why something can't be done stays in front of what is offered afterwards, until it was closed")
  func whyNotStays() {
    let offer = Notice(Words.Saying("offer"), .problem, id: "offer", button: "Black out all", isDanger: true)
    #expect(said([notice("why", isDanger: true), offer]) == ["why", "offer"])
    #expect(said([offer, notice("why", isDanger: true)]) == ["why", "offer"])
    #expect(
      said([notice("why", isDanger: true), offer, notice("other", isDanger: true)]) == ["other", "why", "offer"])
    #expect(said([notice("why"), offer]) == ["offer", "why"], "what is in danger still comes first")
    let messages = Messages()
    for notice in [notice("why", isDanger: true), offer] { messages.say(notice) }
    messages.endShown(nil)
    #expect(messages.shown?.id == "offer")
  }

  @Test("What is still going on is seen when there is nothing else, and stays until it is over")
  func lasting() {
    let messages = Messages()
    messages.say(notice("adding", .lasting))
    messages.say(notice("told", .notice))
    #expect(messages.shown?.id == "told")
    messages.goOn()
    #expect(messages.shown?.id == "adding")
    messages.say(notice("a"))
    messages.say(notice("b"))
    #expect(messages.all.map(\.id) == ["b", "a", "adding"])
    for _ in 1...2 { messages.endShown(nil) }
    #expect(messages.shown?.id == "adding" && messages.resay("adding", "Page 2 of 3", nil, button: nil))
    messages.unsay("adding")
    #expect(messages.shown == nil)
  }

  @Test("The same said again stays in its place, and for as long as before")
  func again() {
    let messages = Messages()
    for id in ["a", "b", "a"] { messages.say(notice(id)) }
    #expect(messages.all.map(\.id) == ["b", "a"] && messages.all[1].message.times == 1)
    let told = Messages()
    for _ in 1...3 { told.say(notice("a", .notice)) }
    #expect(told.all.map(\.message.times) == [2])
  }
}

extension WindowTests {
  @Test(
    "In a message the main button is the last one before the cross, and in the smallest window the margin stays free")
  func messageInASmallWindow() async throws {
    try await Desk.work(.agreement, size: Measure.smallestWindow) { desk in
      let (hand, model) = (desk.hand, desk.model)
      model.marginRule.choose(true)
      hand.settle(0.6)
      let words = Words.Saying("“Nora Ellis” can still be read on page 2.", "No file was made yet.")
      model.show(Notice(words, id: "asked", button: "Black out all", other: "Split anyway"))
      hand.settle(0.6)
      let (main, other) = (
        try #require(hand.frame(of: "Black out all")), try #require(hand.frame(of: "Split anyway"))
      )
      let cross = try #require(hand.frame(of: "Close"))
      #expect(other.maxX < main.minX && main.maxX < cross.minX && main.midY == cross.midY)
      let place = hand.desk.place
      let paper = place.left + 12...place.left + place.marginLeft - 12
      #expect(paper.contains(cross.maxX) && paper.contains(other.minX), "\(cross) \(other) \(paper)")
      model.unsay("asked")

      // What is going on has one button, which stops it, and nothing else to press.
      var isStopped = false
      model.show(.working("Making file 2 of 12", id: "going", progress: 0.1) { isStopped = true })
      hand.settle(0.6)
      #expect(hand.frame(of: "Close") == nil)
      #expect(hand.press("Cancel") && isStopped && !model.isSaid("going"))
    }
  }
}
