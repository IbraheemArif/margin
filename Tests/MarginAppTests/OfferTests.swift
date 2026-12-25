import CoreGraphics
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// *“Nora Ellis” is in 9 more places. Black out all.* It means every place that is there when it is pressed, whatever
/// was done to the pages since it was said.
@MainActor
@Suite("Covering the same elsewhere, after the pages have changed", .serialized)
struct OfferTests {
  private static let line = "Client: Karin Holm, Port Ellery"

  /// Three pages with the same line, the first one with the name covered, and the offer for the other two.
  private func offered(_ pages: Int = 3, reader: (any PageReading)? = nil) async throws -> CoverDesk {
    let desk = try CoverDesk(
      CoverDesk.pdf(Array(repeating: [(Self.line, 72, 700), ("The roof is sound.", 72, 600)], count: pages)),
      reader: reader)
    try await desk.drag(from: CGPoint(x: 120, y: 704), to: CGPoint(x: 172, y: 705))
    #expect(desk.black == ["Karin Holm,"])
    try await desk.until("the offer") { desk.model.isSaid(SameElsewhere.id) && desk.model.offerLook == nil }
    #expect(title(desk) == Words.current.elsewhere.inPlaces(["Karin Holm"], pages - 1))
    return desk
  }

  private func title(_ desk: CoverDesk) -> String? {
    desk.model.messages.all.first { $0.message.id == SameElsewhere.id }?.message.title
  }

  private func press(_ desk: CoverDesk) throws {
    desk.model.messages.end(
      try #require(desk.model.messages.all.first { $0.message.id == SameElsewhere.id }).id, .action)
  }

  /// The pages on which the name can still be read.
  private func open(_ desk: CoverDesk) async throws -> [Int] {
    var open: [Int] = []
    for index in desk.model.packet.pages.indices {
      let page = desk.model.packet.pages[index]
      let words = page.words(among: try await PDFKitReader().words(on: page))
      let isOpen = words.contains { word in
        ["Karin", "Holm,", "Holm"].contains(word.text) && !page.blackAreas.hide(word.area)
      }
      if isOpen { open.append(index + 1) }
    }
    return open
  }

  enum Change: CaseIterable, Sendable {
    case turned, turnedTwice, cropped, moved, added, leftOutAndBack, typed, turnedAll
  }

  @Test(
    "All of them are covered, also on pages that look different by then", arguments: Change.allCases, [true, false])
  func coversWhatIsThere(_ change: Change, atOnce: Bool) async throws {
    let desk = try await offered()
    let model = desk.model
    let pages = model.packet.pages.map(\.id)
    var typed = 0
    switch change {
    case .turned: model.turnPages([pages[2]])
    case .turnedTwice:
      model.turnPages([pages[2]])
      model.turnPages([pages[2]])
    case .turnedAll: model.turnPages(pages)
    case .cropped:
      model.cropping = CropFrame(page: pages[1], box: .box(CGRect(x: 30, y: 100, width: 500, height: 640)))
      model.crop(isEverywhere: false)
    case .moved: model.movePages([pages[2]], to: 0)
    case .added:
      let other = try CoverDesk.pdf([[("Karin Holm called again.", 72, 500)]])
      try other.write(to: desk.folder.appending(path: "Note.pdf"))
      await model.insert([desk.folder.appending(path: "Note.pdf")], at: 1).value
      #expect(model.packet.pages.count == 4)
    case .leftOutAndBack:
      model.holdBack([pages[1]])
      #expect(title(desk) == Words.current.elsewhere.onPage(["Karin Holm"], 2), "without the page")
      model.undo()
    case .typed:
      model.add(.text("Karin Holm", at: CGPoint(x: 72, y: 300), on: desk.page(1), size: 12), to: pages[1])
      typed = 1
    }
    if !atOnce { try await desk.until("it was looked at again") { model.offerLook == nil } }
    // Never fewer than there are, also while a page is still being looked at.
    #expect(title(desk) == Words.current.elsewhere.inPlaces(["Karin Holm"], change == .added && !atOnce ? 3 : 2))
    try press(desk)
    try await desk.until("what was pressed for") { model.offerPressed == nil }
    #expect(try await open(desk).isEmpty)
    #expect(model.heldDetailCount == 3 + (change == .added ? 1 : 0) + typed && title(desk) == nil)
    #expect(model.packet.pages.flatMap(\.marks).filter { $0.answer == nil && $0.isTyped }.count == typed)
    // One step, which Undo takes back.
    model.undo()
    #expect(model.heldDetailCount == 1)
    await desk.close()
  }

  @Test("If it would be fewer than it said, it says how many there are and covers them when it is pressed again")
  func saysIfThereAreFewer() async throws {
    let desk = try await offered()
    let model = desk.model
    // The name was typed on the second page as well, was offered, and is something else when the button is pressed.
    let mark = Mark.text("Karin Holm", at: CGPoint(x: 72, y: 300), on: desk.page(1), size: 12)
    model.add(mark, to: desk.page(1).id)
    model.turnPages([desk.page(2).id])
    model.undo()
    try await desk.until("it was looked at again") { model.offerLook == nil }
    model.blackOut([Cover(area: CGRect(x: 60, y: 590, width: 30, height: 20), text: nil)], on: desk.page(0).id)
    let index = try #require(model.offers.firstIndex { !$0.places.isEmpty })
    let extra = try #require(model.offers[index].places.first)
    let elsewhere = SameElsewhere.Place(
      place: FoundPlace(
        page: extra.place.page, areas: [CGRect(x: 72, y: 100, width: 60, height: 12)], text: "Karin Holm"),
      text: extra.text, part: nil, look: extra.look)
    // Something was there when it was said that nobody finds any more.
    model.offers[index] = SameElsewhere(
      text: model.offers[index].text, marks: model.offers[index].marks, places: model.offers[index].places + [elsewhere]
    )
    model.offerSeen[extra.place.page] = nil
    model.updateOffer()
    model.offerLook?.cancel()
    let said = try #require(title(desk))
    try press(desk)
    try await desk.until("what was pressed for") { model.offerPressed == nil }
    #expect(title(desk) != nil && title(desk) != said && model.heldDetailCount == 2, "nothing more is black yet")
    try press(desk)
    try await desk.until("what was pressed for") { model.offerPressed == nil }
    #expect(try await open(desk).isEmpty && title(desk) == nil)
    await desk.close()
  }

  @Test("A copy that is asked for right after it waits until all of them are black")
  func copyRightAfterIt() async throws {
    let desk = try await offered()
    let model = desk.model
    model.turnPages([desk.page(2).id])
    try press(desk)
    #expect(model.offerPressed != nil)
    model.send(aim: .save)
    try await desk.until("the last look") { model.copyToSend != nil }
    #expect(model.copyToSend?.report.blackAreas == 3 && model.copyToSend?.stillSays.isEmpty == true)
    await desk.close()
  }

  @Test("Whoever closes the window while a copy waits for that isn't held up")
  func closedWhileItIsLookedAt() async throws {
    let gate = SlowReader.Gate()
    let desk = try await offered(reader: SlowReader(gate))
    let model = desk.model
    gate.close(2)
    model.turnPages([desk.page(2).id])
    try press(desk)
    model.send(aim: .save)
    await Task.yield()
    #expect(model.offerPressed != nil && model.offerLook != nil)
    // It went round and round on the main thread, and there nobody could say so.
    let patience = DispatchWorkItem { fatalError("Closing the window was held up for a minute.") }
    DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: patience)
    defer { patience.cancel() }
    await desk.close()
    try await Task.sleep(for: .milliseconds(100))
    #expect(model.sheet == nil && model.offerLook == nil)
  }

  @Test("A message that was closed is closed, also for pages that are turned after that")
  func closedIsClosed() async throws {
    let desk = try await offered()
    let model = desk.model
    model.messages.end(try #require(model.messages.all.first { $0.message.id == SameElsewhere.id }).id, nil)
    model.turnPages([desk.page(2).id])
    try await Task.sleep(for: .milliseconds(300))
    #expect(title(desk) == nil && model.offerLook == nil)
    await desk.close()
  }
}
