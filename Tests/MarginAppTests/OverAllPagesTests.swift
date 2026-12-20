import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// What is done while all pages at a glance lie over the paper.
extension WindowTests {
  @MainActor private func openAll(_ desk: Desk) {
    if !desk.model.gridIsOpen { desk.hand.command("3", .option) }
    desk.hand.settle(0.4)
    #expect(desk.model.gridIsOpen)
  }

  @Test("What is said about pages is seen over all of them, and its button can be pressed")
  func messagesOverAllPages() async throws {
    try await Desk.report(6) { desk in
      let (hand, model) = (desk.hand, desk.model)
      let pages = desk.pages.map(\.id)
      self.openAll(desk)
      hand.press(.right)
      hand.press(.delete, flags: [.command, .option])
      hand.settle(0.5)
      #expect(desk.pages.count == 5 && model.gridIsOpen)
      let button = try #require(hand.frame(of: "Undo"))
      hand.click(CGPoint(x: button.midX, y: button.midY))
      #expect(desk.pages.map(\.id) == pages && model.gridIsOpen)
      // Beside the message the pages still take a press.
      hand.command("a")
      hand.press(.delete)
      hand.settle(0.5)
      #expect(desk.pages.count == 6 && model.message?.kind == .problem)
      #expect(hand.press("Close") && model.message == nil)
      // Escape lets go of the chosen ones first.
      hand.command("a")
      #expect(model.selectedPages.count == 6)
      hand.press(.escape)
      #expect(model.selectedPages.isEmpty && model.gridIsOpen)
      hand.press(.escape)
      #expect(!model.gridIsOpen)
    }
  }

  @Test("Whatever is for the paper puts all the pages away, and is about the page that the keys are at")
  func commandsUnderAllPages() async throws {
    try await Desk.report(6) { desk in
      let (hand, model) = (desk.hand, desk.model)
      self.openAll(desk)
      hand.press(.right)
      hand.press(.right)
      hand.command("k")
      #expect(!model.gridIsOpen && model.cropping?.page == desk.pages[2].id)
      hand.press(.escape)
      for (name, isThere) in [
        ("Page Numbers…", { model.labels != nil }), ("Black out", { model.tool == .blackOut }),
        ("Contents", { model.indexTab == .contents }), ("Magnifier", { desk.desk.lensIsOpen }),
      ] as [(String, () -> Bool)] {
        self.openAll(desk)
        #expect(hand.choose(name), "\(name)")
        #expect(!model.gridIsOpen && isThere(), "\(name)")
        while model.labels != nil || model.tool != nil || model.indexTab != nil || desk.desk.lensIsOpen {
          hand.press(.escape)
        }
      }
      self.openAll(desk)
      model.goToPage(number: 5)
      #expect(!model.gridIsOpen && model.currentPage == desk.pages[4].id)
      self.openAll(desk)
      hand.command("f")
      hand.settle(0.3)
      hand.type("Part 3")
      #expect(hand.wait { !model.gridIsOpen }, "what was found is on the paper")
      #expect(desk.isInField, "and more can be typed")
    }
  }

  @Test("A comparison ends when a page is turned, and a file that can't be compared is named")
  func endOfComparing() async throws {
    try await Desk.work(.agreement) { desk in
      let (hand, model) = (desk.hand, desk.model)
      self.openAll(desk)
      model.compare(with: desk.files.statement)
      #expect(hand.wait(20) { !model.differences.isEmpty } && !model.gridIsOpen)
      model.add(.blackout(CGRect(x: 20, y: 20, width: 30, height: 10)), to: desk.pages[0].id)
      #expect(!model.differences.isEmpty)
      model.turnPages([desk.pages[1].id])
      #expect(model.differences.isEmpty && !model.isSaid("comparison"))
      let bad = try desk.files.add(Data("no".utf8), named: "Broken.pdf")
      model.compare(with: bad)
      #expect(hand.wait(20) { model.message?.title == "It can’t be compared with “Broken”." })
    }
  }
}
