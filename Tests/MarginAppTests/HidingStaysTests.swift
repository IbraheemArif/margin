import CoreGraphics
import DeskKit
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// The list of private details stays with its ticks as long as the pages it looked through are as they were.
@MainActor
@Suite("Changes while the list of private details is open", .serialized)
struct HidingStaysTests {
  private static let lines = [
    ["Write to nora.ellis@example.com today"], ["and to olive@example.org as well"], ["The heating was mended"],
  ]

  /// Four pages without the last, looked through, and the first place unticked.
  private func open(_ reader: (any PageReading)? = nil, black: Bool = false) async throws -> (CoverDesk, Page.ID) {
    let data = try HiddenDesk.pdf(Self.lines + [["Nobody sends this page"]])
    let desk = try CoverDesk(data, reader: reader)
    let (model, last) = (desk.model, desk.page(3).id)
    if black { model.blackOut([Cover(area: CGRect(x: 60, y: 600, width: 200, height: 120))], on: last) }
    model.holdBack([last])
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    model.toggleHiding(at: 0)
    #expect(model.hiding?.covered.count == 1)
    return (desk, last)
  }

  private func expectStays(_ model: DocumentModel, _ what: String) {
    #expect(model.hiding?.isCovered(0) == false && model.hiding?.covered.count == 1, "\(what)")
    #expect(model.message?.title != Words.current.hiding.outdated, "\(what)")
  }

  @Test("Deleting a page that is left out of the copy, and undoing that, leaves the list as it is")
  func deletingALeftOutPage() async throws {
    let (desk, last) = try await open()
    desk.model.delete(pages: [last])
    #expect(desk.model.heldPages.isEmpty)
    expectStays(desk.model, "after deleting it")
    desk.model.undo()
    #expect(desk.model.heldPages.map(\.id) == [last])
    expectStays(desk.model, "after Undo")
    await desk.close()
  }

  @Test("What is read under black on a page that is left out leaves the list as it is")
  func readingALeftOutPage() async throws {
    let gate = SlowReader.Gate()
    gate.close(3)
    let (desk, _) = try await open(SlowReader(gate), black: true)
    gate.open()
    try await desk.until("it is read") { desk.model.unread.isEmpty }
    expectStays(desk.model, "after reading it")
    await desk.close()
  }

  @Test("A page that comes into the copy, leaves it or is turned makes the places wrong, and closes the list")
  func changesThatCount() async throws {
    let changes: [(String, @MainActor (DocumentModel, Page.ID) -> Void)] = [
      ("put back", { $0.putBack($1) }),
      ("another one left out", { model, _ in model.holdBack([model.packet.pages[2].id]) }),
      ("deleted", { model, _ in model.delete(pages: [model.packet.pages[2].id]) }),
      ("turned", { model, _ in model.turnPages([model.packet.pages[0].id]) }),
      (
        "one for another",
        { model, last in
          model.change { packet in
            try packet.takeOut([packet.pages[2].id])
            packet.putBack(last, at: 0)
          }
        }
      ),
    ]
    for (what, change) in changes {
      let (desk, last) = try await open()
      change(desk.model, last)
      #expect(desk.model.hiding == nil, "\(what)")
      #expect(desk.model.message?.title == Words.current.hiding.outdated, "\(what)")
      await desk.close()
    }
  }

  @Test("A second look after Black out ticks nothing that was left readable the first time, and opens nothing")
  func secondLook() async throws {
    let lines = [
      "Dear Ms Ottilie Qvarn,", "Account number: 8835 2210 4471",
      "Maple Property Management Inc. sends you this letter.",
      "The rent of $1,250.00 is due on 14 March 2027.", "The heating was mended on 3 May 2026 for $310.50.",
    ]
    let desk = try CoverDesk(CoverDesk.pdf([lines.enumerated().map { ($1, 72, 700 - CGFloat($0) * 40) }]))
    let model = desk.model
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    let staying = try #require(model.hiding?.choice?.chosen.staying)
    #expect(staying.map(\.kind) == [.company, .date, .amount])
    model.hideWhatWasFound()
    try await desk.settle()
    let black = desk.page(0).blackAreas
    model.beginHiding()
    try await desk.until("the second list") { model.hiding?.choice != nil }
    let second = try #require(model.hiding)
    #expect(second.covered.isEmpty && second.open.isEmpty, "\(second.covered.map(\.place.text))")
    #expect(second.choice?.chosen.staying == staying)
    // Return blacks out nothing then.
    model.hideWhatWasFound()
    #expect(desk.page(0).blackAreas == black)
    await desk.close()
  }

  // MARK: What else says it

  @Test(
    "What is stamped on a page or stands beside its number is found and covered like typed words",
    arguments: ["number", "stamp"])
  func stamped(_ kind: String) async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [("Dear Ms Ottilie Qvarn,", 72, 700), ("Ottilie Qvarn lives here.", 72, 660)],
        [("The heating was mended.", 72, 700)],
      ]))
    let (model, words) = (desk.model, "Only for Ottilie Qvarn")
    if kind == "number" {
      _ = model.change { $0.setLabels(PageLabels(numbers: PageNumbers(words: words + ", {n}")), named: "Add") }
    } else {
      model.add(Mark(.stamp(Stamp.usual(words, at: CGPoint(x: 300, y: 300)))), to: desk.page(1).id)
    }
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    let findings = try #require(model.hiding?.choice?.findings)
    // The number of a page is nobody's.
    #expect(findings.details.map(\.text) == ["Ms Ottilie Qvarn"])
    #expect(findings.places(ofPage: desk.page(1).id) == 1)
    model.hideWhatWasFound()
    try await desk.settle()
    #expect(model.packet.pages.map(\.blackoutCount) == (kind == "number" ? [3, 1] : [2, 1]))
    #expect(try await desk.question(only: nil) == nil, "nothing says it any more")
    await desk.close()
  }

  @Test("A name in a watermark isn't covered, and the line over the button says that it stays")
  func watermark() async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [("Dear Ms Ottilie Qvarn,", 72, 700)], [("Ottilie Qvarn lives here.", 72, 700)],
        [("The heating was mended.", 72, 700)],
      ]))
    let model = desk.model
    let labels = PageLabels(watermark: Watermark(words: "Only for Ottilie Qvarn"))
    _ = model.change { $0.setLabels(labels, named: "Add") }
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    let choice = try #require(model.hiding?.choice)
    #expect(choice.findings.places.map { $0.place.mark == nil } == [true, true], "not on the watermark")
    #expect(choice.chosen.inWatermark == [.init(.name, count: 1)])
    #expect(
      Words.current.hiding.stays(choice.chosen.staying, choice.chosen.inWatermark)
        == ["1 name in the watermark stays readable."])
    model.hideWhatWasFound()
    try await desk.settle()
    #expect(model.packet.pages.map(\.blackoutCount) == [1, 1, 0])
    #expect(try await desk.question(only: nil)?.contains("Ottilie") == true, "the last look says it too")
    await desk.close()
  }

  // MARK: Lines that run up

  @Test(
    "Where lines run up or down, the black has its room across them, and leaves the words beside it",
    arguments: [0, 1, 3])
  func linesThatRunUp(turns: Int) async throws {
    let address = "1204 Alder Lane North, Toronto ON M4C 1B5"
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [
          ("This is a letter about a home and what is to be done there.", 72, 400),
          ("The flat at " + address + " was let in the spring.", 72, 360),
          ("The heating was mended, and the garden is for everybody.", 72, 320),
        ]
      ]))
    let model = desk.model
    for _ in 0..<turns { model.turnPages([desk.page(0).id]) }
    let words = try await desk.words()
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    let place = try #require(model.hiding?.covered.first { $0.kind == .address }?.place.areas.first)
    model.hideWhatWasFound()
    try await desk.settle()
    let black = try #require(desk.page(0).marks.compactMap(\.blackout).first { $0.kind == .address }?.area)
    let isUp = turns % 2 == 1
    #expect(isUp == (place.height > place.width))
    let (along, across) =
      isUp
      ? (black.height - place.height, black.width - place.width)
      : (black.width - place.width, black.height - place.height)
    #expect(along < 2.5 && across >= 2, "\(along) along, \(across) across")
    for word in words where ["at", "was"].contains(word.text) {
      #expect(
        black.intersection(word.area).isNull || black.intersection(word.area).size.width < 1.5
          || black.intersection(word.area).size.height < 1.5, "\(word.text)")
    }
    await desk.close()
  }

  // MARK: Pages that weren't there

  @Test("Once a page is put back that nobody has looked through, the head of the margin says so")
  func putBack() async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [("Dear Ms Ottilie Qvarn,", 72, 700)], [("The heating was mended.", 72, 700)],
        [("Name: Peder Zelbrod", 72, 700)],
      ]))
    let (model, last) = (desk.model, desk.page(2).id)
    model.holdBack([last])
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    model.hideWhatWasFound()
    try await desk.settle()
    let said = "1 detail blacked out in 1 place. Some can be missed."
    #expect(model.head.detail == said)
    model.putBack(last)
    #expect(model.head.detail == "Page 3 wasn’t looked through. Read it yourself, or look again.")
    model.undo()
    #expect(model.head.detail == said)
    model.redo()
    // Whoever looks again has looked through all of them.
    model.beginHiding()
    try await desk.until("the second list") { model.hiding?.choice != nil }
    #expect(model.hiding?.choice?.findings.details.map(\.text) == ["Peder Zelbrod"])
    model.hideWhatWasFound()
    try await desk.settle()
    #expect(model.head.detail == "Two areas are black. Some can be missed.")
    await desk.close()
  }
}

extension PrivateFindings {
  fileprivate func places(ofPage id: Page.ID) -> Int { onPage[id]?.count ?? 0 }
}

extension WindowTests {
  @Test("VoiceOver hears of a page that couldn't be read, also if nothing was found on the others")
  func unreadPageIsSaid() async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      let gate = SlowReader.Gate()
      gate.fail(2)
      var engines = Engines.samples()
      engines.pages = SlowReader(gate)
      let hand = Hand(engines: engines, size: Hand.usualSize)
      defer { hand.close() }
      let data = try CoverDesk.pdf([
        [("The heating was mended.", 72, 700)], [("The garden is for everybody.", 72, 700)],
        [("Dear Ms Ottilie Qvarn,", 72, 700)],
      ])
      #expect(hand.open(try files.add(data, named: "Plain.pdf")))
      let model = hand.model
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding == nil || model.hiding?.progress == nil })
      hand.settle(0.3)
      let unread = try #require(Words.current.hiding.unread(model.unreadPages))
      #expect(unread.hasPrefix("Page 3"))
      #expect(hand.desk.accessibility.said.contains(unread), "\(hand.desk.accessibility.said)")
    }
  }
}
