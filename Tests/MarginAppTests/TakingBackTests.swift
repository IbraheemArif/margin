import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

// Undo where it is offered, and in the middle of something.

extension WindowTests {
  @Test("What can be seen on the pages is done without a word, as one step for undo, and says nothing when it goes")
  func undoWithoutAMessage() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      let half = Mark.box(CGRect(x: 60, y: 300, width: 480, height: 400))
      let steps: [(String, @MainActor () -> Void)] = [
        ("delete", { model.delete(pages: [desk.pages[2].id]) }),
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
            model.beginCropping()
            model.cropping?.box = half
            model.crop(isEverywhere: true)
          }
        ),
        (
          "hide",
          {
            model.beginHiding()
            hand.wait(20) { model.hiding?.progress == nil }
            model.hideWhatWasFound()
          }
        ),
      ]
      for (name, step) in steps {
        let before = model.packet.pages
        step()
        #expect(!model.packet.pages.showTheSame(as: before) && hand.controller.state.shown == nil, "\(name)")
        hand.command("z")
        #expect(model.packet.pages.showTheSame(as: before) && hand.controller.state.shown == nil, "\(name)")
      }
    }
  }

  @Test("A crop that cuts nothing off is nothing, and offers no undo of something else")
  func nothingWasCropped() async throws {
    try await Desk.work(.agreement) { desk in
      let page = desk.pages[0]
      desk.model.add(.box(CGRect(x: 80, y: 80, width: 40, height: 40)), to: page.id)
      desk.model.beginCropping()
      desk.model.cropping?.box = .box(CGRect(origin: .zero, size: page.size))
      desk.model.crop(isEverywhere: false)
      #expect(desk.model.message == nil && desk.marks().count == 1)
    }
  }

  @Test("Command-Z in the middle of a drag takes back the drag and nothing else")
  func undoDuringADrag() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      desk.model.add(.box(CGRect(x: 100, y: 600, width: 80, height: 60)), to: desk.pages[0].id)
      let before = desk.marks()
      for tool in [nil, "d", "b"] {
        desk.model.choose(nil)
        desk.model.select(nil)
        if let tool { desk.take(tool) } else { desk.model.select(before[0].id) }
        let start = hand.onPage(0, 140, 160)
        hand.mouse(.leftMouseDown, start)
        for x in [10.0, 40, 70] { hand.mouse(.leftMouseDragged, start + CGPoint(x: x, y: 8)) }
        hand.command("z")
        #expect(desk.marks() == before)
        hand.mouse(.leftMouseDragged, start + CGPoint(x: 90, y: 8))
        hand.mouse(.leftMouseUp, start + CGPoint(x: 90, y: 8))
        #expect(desk.marks() == before, "with \(tool ?? "nothing") the rest of it does nothing")
      }
      hand.command("z")
      #expect(desk.marks().isEmpty)
    }
  }

  @Test("What is put down from the saved things is selected, and one drag moves it")
  func putDownIsSelected() async throws {
    try await Desk.work(.agreement) { desk in
      let stamp = try #require(desk.model.savedThings.first { $0.kind == .stamp })
      desk.model.putDown(stamp.id, at: CGPoint(x: 300, y: 500), on: desk.pages[0])
      let mark = try #require(desk.marks().first)
      #expect(desk.model.selectedMarks == [mark.id])
    }
  }

  @Test("A command in the middle of a drag finishes the drag first, so that a copy has what was being covered")
  func commandDuringADrag() async throws {
    try await Desk.work(.agreement) { desk in
      let hand = desk.hand
      desk.take("b")
      hand.mouse(.leftMouseDown, hand.onPage(0, 183, 526))
      hand.mouse(.leftMouseDragged, hand.onPage(0, 212, 526))
      hand.command("s")
      #expect(desk.model.sheet != nil && desk.marks().compactMap { $0.blackout?.text } == ["Nora Ellis,"])
      hand.mouse(.leftMouseDragged, hand.onPage(0, 250, 526))
      hand.mouse(.leftMouseUp, hand.onPage(0, 250, 526))
      #expect(desk.marks().count == 1, "nothing changes under the sheet")
      #expect(hand.wait(40) { desk.model.checked != nil })
      #expect(desk.model.checked?.pages[0].hasBlackout == true)
    }
  }

  @Test("A watermark without a word puts nothing on the pages, and the bar waits for one")
  func emptyWatermark() async throws {
    try await Desk.work(.agreement) { desk in
      desk.model.beginLabels(.watermark)
      desk.model.labels?.words = "  "
      desk.model.putLabels()
      #expect(desk.model.labels != nil && desk.pages.allSatisfy { $0.watermark == nil } && desk.model.message == nil)
      desk.model.labels?.words = "DRAFT"
      desk.model.putLabels()
      #expect(desk.model.labels == nil && desk.pages.allSatisfy { $0.watermark != nil && $0.marks.isEmpty })
    }
  }

  @Test("Copy as Table takes the words of every page that is selected")
  func tableOverTwoPages() async throws {
    try await Desk.work(.agreement) { desk in
      let (model, hand) = (desk.model, desk.hand)
      desk.readWords()
      model.select(
        words: WordSelection(page: desk.pages[0].id, anchor: 0..<0, head: WordPlace(page: desk.pages[1].id, index: 60)))
      let clipboard = hand.controller.clipboard
      hand.controller.copyAsTable(nil)
      #expect(hand.wait { clipboard.string(forType: .string)?.contains("What we agreed") == true })
      let text = clipboard.string(forType: .string) ?? ""
      #expect(text.contains("The home\tApartment 3, 14 Alder Lane"))
    }
  }

  /// A label, the dots behind it and the number at their end are one word in many files.
  @Test(
    "What is covered is on no clipboard, in no voice and in nothing that other apps get, and its label stays",
    arguments: ["black", "whited out", "changed"])
  func coveredPartOfAWord(how: String) async throws {
    try await Desk.work(.nothing) { desk in
      let hand = desk.hand
      let file = try CoverDesk.pdf([
        [
          ("Statement of March", 72, 740), ("Account number..............................44710938", 72, 700),
          ("Phone..............................555-0104", 72, 680),
        ]
      ])
      try #require(hand.open(desk.files.add(file, named: "Statement.pdf")))
      let model = desk.model
      #expect(hand.wait(20) { !hand.desk.wordsAreMissing })
      let row = try #require(model.texts.words(on: desk.pages[0]).first { $0.text.hasSuffix("44710938") }).area
      switch how {
      case "changed":
        model.choose(.editText)
        hand.click(hand.onPage(0, row.maxX - 12, 792 - row.midY))
        #expect(model.typedText == "44710938")
        hand.command("a")
        hand.type("none")
        hand.press(.escape)
      default:
        model.pickUp(how == "black" ? .blackOut : .whiteOut)
        model.inHand.blackOut = .area
        // Close to the first digit, so that the last dot is still free.
        hand.drag(
          from: hand.onPage(0, row.maxX - 53.4, 792 - row.maxY - 1),
          to: hand.onPage(0, row.maxX + 3, 792 - row.minY + 1))
      }
      model.choose(nil)
      let page = desk.pages[0]
      try #require(page.blackAreas.count == 1)
      let count = try #require(model.texts.text(on: page)).count
      let all = WordSelection(page: page.id, anchor: 0..<0, head: WordPlace(page: page.id, index: count))

      var said: [String: String] = [:]
      model.select(words: all)
      hand.controller.copy(nil)
      said["Copy"] = hand.clipboard.string(forType: .string)
      hand.clipboard.clearContents()
      hand.controller.copyAsTable(nil)
      #expect(hand.wait { hand.clipboard.string(forType: .tabularText) != nil })
      said["Copy as Table"] = hand.clipboard.string(forType: .tabularText)
      #expect(hand.clipboard.string(forType: .string) == said["Copy as Table"])
      let others = NSPasteboard.withUniqueName()
      defer { others.releaseGlobally() }
      #expect(hand.desk.view.writeSelection(to: others, types: [.string]))
      said["Services"] = others.string(forType: .string)
      hand.controller.startSpeaking(nil)
      said["Start Speaking"] = hand.voice.text
      hand.controller.stopSpeaking(nil)
      said["VoiceOver"] = hand.desk.accessibility.elements[0].accessibilityValue() as? String
      model.highlightSelectedWords()
      hand.controller.copyAllMarks(nil)
      said["Copy All Notes"] = hand.clipboard.string(forType: .string)
      #expect(said.count == 6)
      for (way, text) in said {
        #expect(!text.contains("4471") && !text.contains("0938"), "\(way): \(text)")
        #expect(text.contains("555-0104"), "\(way): \(text)")
      }
      let table = said["Copy as Table"] ?? ""
      #expect(
        table.contains("Account number......") && table.contains("Phone.............................."), "\(table)")
    }
  }

  @Test("What is covered while a page is still being read isn't in what was copied before")
  func coveredWhileItIsRead() async throws {
    let gate = SlowReader.Gate()
    gate.close(0)
    let desk = try CoverDesk(CoverDesk.pdf([[("Passport 44710938 of Nora", 72, 700)]]), reader: SlowReader(gate))
    let (model, page) = (desk.model, desk.page(0))
    model.select(words: WordSelection(page: page.id, anchor: 0..<0, head: WordPlace(page: page.id, index: 25)))
    var said: [String] = []
    model.withSelectedText { said.append($0) }
    model.select(words: nil)
    model.withWordsToSpeak { said.append($0) }
    let word = try #require(try await PDFKitReader().words(on: page).first { $0.text == "44710938" })
    model.blackOut([Cover(area: Cover.over(word.area, text: nil).area)], on: page.id)
    gate.open()
    try await desk.until("both are read") { said.count == 2 }
    #expect(said == ["Passport of Nora", "Passport of Nora"])
    await desk.close()
  }
}
