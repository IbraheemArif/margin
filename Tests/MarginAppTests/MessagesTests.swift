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
    #expect(desk.hand.wait { desk.model.message?.title == "The same is written on page 2." })
  }

  @Test("The offer to cover the same goes with its reason, and knows the pages by their numbers")
  func offer() async throws {
    try await Desk.work(.agreement) { desk in
      let pages = desk.pages.map(\.id)
      self.coverTheName(desk)
      #expect(desk.model.message?.detail == "“Nora Ellis” would still be in the copy.")
      // The page is another one now, and turned it looks different.
      desk.model.movePages([pages[2]], to: 0)
      #expect(desk.model.message?.title == "The same is written on page 3.")
      desk.model.turnPages([pages[1]])
      #expect(desk.model.message == nil)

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
      desk.hand.press("Cover it too")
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
      #expect(desk.hand.wait { desk.model.message?.title == "The same is written in 2 more places." })
      #expect(desk.model.message?.action == "Cover them too")
      desk.model.holdBack([desk.pages[1].id])
      #expect(desk.model.message?.title == "The same is written on page 2.")
      #expect(desk.model.message?.action == "Cover it too")
      desk.hand.press("Cover it too")
      #expect(desk.marks(1).count == 2 && desk.model.message == nil)
    }
  }

  @Test("That no copy was made is said until something about the pages is different, or another is")
  func problemOfACopy() async throws {
    try await Desk.work(.agreement) { desk in
      let stopped = Problem.copyFailed
      desk.model.saysNoCopy(stopped)
      #expect(desk.model.message?.title == "No copy was made.")
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.marks().count == 1 && desk.model.message == nil)
      desk.model.saysNoCopy(stopped)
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

  @Test("A short notice doesn't push away an offer, which is seen again after it")
  func offerUnderANotice() async throws {
    try await Desk.work(.agreement) { desk in
      self.coverTheName(desk)
      desk.model.say("Saved as “Copy”.")
      #expect(desk.model.message?.title == "Saved as “Copy”.")
      desk.model.say("Saved as “Another”.")
      #expect(desk.hand.press("Close"))
      #expect(desk.model.message?.title == "The same is written on page 2.")
      desk.hand.settle(0.4)
      desk.hand.press("Cover it too")
      #expect(desk.marks(1).count == 1 && desk.model.message == nil)
    }
  }

  @Test("A double click closes one message, and not the one under it")
  func closingOneMessage() async throws {
    try await Desk.work(.agreement) { desk in
      let state = desk.hand.controller.state
      for name in ["One", "Two", "Three"] { state.say(Notice(Words.Saying(name), id: name)) }
      desk.hand.settle(0.6)
      for left in [["Two", "Three"], ["Three"]] {
        let cross = try #require(desk.hand.frame(of: "Close"))
        desk.doubleClick(CGPoint(x: cross.midX, y: cross.midY))
        #expect(state.notices.map(\.message.title) == left)
        desk.hand.settle(NSEvent.doubleClickInterval)
      }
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
      desk.hand.controller.state.say(Notice(Words.Saying("Something else"), id: "else"))
      desk.hand.click(Desk.small(0))
      desk.hand.press(.escape)
      #expect(desk.hand.controller.state.message == nil)
    }
    try await Desk.work(.nothing) { desk in
      desk.hand.controller.state.say(Notice(Words.Saying("Something"), id: "opening"))
      desk.hand.press(.escape)
      #expect(desk.hand.controller.state.message == nil)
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
}
