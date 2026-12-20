import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  @Test("Start Speaking reads what is selected, or else the page in front, without what is black")
  func speaking() async throws {
    try await Desk.work(.agreement) { desk in
      let voice = desk.hand.voice
      desk.readWords()
      #expect(!desk.hand.choose("Stop Speaking"))
      #expect(desk.hand.choose("Start Speaking"))
      #expect(desk.hand.wait { voice.isSpeaking })
      let page = try #require(voice.text)
      #expect(page.contains("5550104728") && page.contains("to pay for."))
      // Something over the document is no reason to go on reading.
      desk.model.askForPage()
      desk.hand.settle(0.3)
      #expect(desk.hand.controller.validateMenuItem(try item("Stop Speaking", desk)))
      desk.hand.press(.escape)
      #expect(desk.hand.choose("Stop Speaking") && !voice.isSpeaking)

      desk.scroll(0, 675, to: 500)
      let word = desk.hand.onPage(0, 170, 675)
      desk.hand.click(word, clicks: 2)
      #expect(desk.hand.wait { desk.model.selectedText == "5550104728" }, "\(desk.model.selectedText ?? "")")
      #expect(desk.hand.choose("Start Speaking") && voice.text == "5550104728")
      desk.hand.command("5")
      #expect(desk.hand.wait { !desk.marks().isEmpty })
      #expect(desk.hand.choose("Start Speaking"))
      #expect(desk.hand.wait { voice.text?.contains("Passport") == true })
      #expect(voice.text?.contains("5550104728") == false)
    }
  }

  private func item(_ title: String, _ desk: Desk) throws -> NSMenuItem {
    try #require(desk.hand.menuItems.first { $0.title == title })
  }

  @Test("A page without words can't be read aloud, and closing the window ends the reading")
  func silence() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.insertBlankPage(after: desk.pages.last?.id)
      desk.hand.settle(0.6)
      desk.readWords()
      #expect(desk.model.currentPage == desk.pages.last?.id)
      #expect(!desk.hand.choose("Start Speaking"))
      desk.hand.press(.home)
      desk.hand.settle(0.5)
      #expect(desk.hand.choose("Start Speaking"))
      #expect(desk.hand.wait { desk.hand.voice.isSpeaking })
      desk.hand.window.close()
      #expect(!desk.hand.voice.isSpeaking)
    }
  }
}
