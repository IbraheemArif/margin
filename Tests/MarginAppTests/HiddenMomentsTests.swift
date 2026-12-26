import CoreGraphics
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is blacked out, moved or read while something else is being made.
extension HiddenTests {
  private static let lease = [
    ["Let to Nora Ellis from May", "Passport 5550104728 was shown"],
    ["The passport 5550104728 is known", "On the first of the month"], ["Nothing else is written here"],
  ]

  private func cover(_ text: String, on index: Int = 0, of desk: CoverDesk) async throws {
    let words = try await desk.words(index)
    let parts = text.split(separator: " ").map(String.init)
    let area = words.filter { parts.contains($0.text) }.reduce(CGRect.null) { $0.union($1.area) }
    #expect(!area.isNull)
    desk.model.blackOut([Cover(area: area.insetBy(dx: -1, dy: -1))], on: desk.page(index).id)
  }

  private func files(in place: URL) throws -> [Data] {
    try ((try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [])
      .map { try Data(contentsOf: $0) }
  }

  @Test(
    "What is blacked out or taken out while a document is being split is in none of the files",
    arguments: [true, false])
  func changedWhileSplitting(_ isBlack: Bool) async throws {
    let desk = try CoverDesk(
      HiddenDesk.pdf((1...30).map { $0 == 25 ? ["Let to Nora Ellis from May"] : ["Page \($0) says nothing"] }))
    let (model, place) = (desk.model, desk.folder.appending(path: "Parts"))
    model.split(.every(1), to: place)
    try await desk.until("the third file") { model.message?.title.contains("file 3 of") == true }
    if isBlack { try await cover("Nora Ellis", on: 24, of: desk) } else { model.holdBack([desk.page(24).id]) }
    try await desk.until("the files") { model.splitting == nil }
    let files = try files(in: place)
    #expect(files.count == (isBlack ? 30 : 29), "\(model.message?.title ?? "")")
    #expect(!files.contains { Outcome(copies: [$0]).says("Nora Ellis") })
    await desk.close()
  }

  // MARK: A page that is read late

  /// A lease, and a gate that page 1 waits behind.
  private func waiting(named name: String = "Lease") throws -> (desk: CoverDesk, gate: SlowReader.Gate) {
    let gate = SlowReader.Gate()
    gate.close(0)
    return (try CoverDesk(HiddenDesk.pdf(Self.lease), name: name, reader: SlowReader(gate)), gate)
  }

  @Test("*Save* works in a last look although the words under the black were only read while it was made")
  func readWhileMaking() async throws {
    let (desk, gate) = try waiting()
    try await cover("Nora Ellis", of: desk)
    desk.model.send(aim: .save)
    try await Task.sleep(for: .milliseconds(200))
    gate.open()
    try await desk.until("the last look") { desk.model.copyToSend != nil }
    let file = desk.folder.appending(path: "Out.pdf")
    desk.model.save(to: file)
    try await desk.until("the file") { !desk.model.isWriting }
    #expect(FileManager.default.fileExists(atPath: file.path))
    await desk.close()
    // The question about a split has its button as well.
    let (other, late) = try waiting()
    try await cover("5550104728", of: other)
    other.model.split(.every(1), to: other.folder.appending(path: "Parts"))
    try await Task.sleep(for: .milliseconds(200))
    late.open()
    try await other.until("the question") { other.model.splitting == nil }
    #expect(other.model.messages.all.contains { $0.id == "split" && $0.message.otherAction == "Split anyway" })
    await other.close()
  }

  @Test("What is blacked out while a print is being made isn't printed")
  func changedWhilePrinting() async throws {
    let desk = try CoverDesk(HiddenDesk.pdf((1...20).map { ["Page \($0) is let to Nora Ellis from May"] }))
    var printed: [Data] = []
    desk.model.onPrint = { copy, _ in printed.append(copy.data) }
    desk.model.send(aim: .print)
    #expect(desk.model.sheet == nil, "nothing lies over the pages yet")
    try await cover("Nora Ellis", of: desk)
    try await desk.until("a print or a question") {
      !printed.isEmpty || desk.model.sheet != nil && desk.model.sheet != .lastLook(.working)
    }
    #expect(printed.isEmpty && desk.model.copyToSend?.stillSays.isEmpty == false)
    await desk.close()
  }

  // MARK: Black that lies on something else now

  @Test(
    "Black that was changed knows what lies under it now, also if nobody has read the page yet",
    arguments: ["resize", "move", "duplicate", "to page 2"])
  func changedBlack(_ how: String) async throws {
    let gate = SlowReader.Gate()
    let desk = try CoverDesk(HiddenDesk.pdf(Self.lease), reader: SlowReader(gate))
    let model = desk.model
    let words = try await desk.words()
    let name = words.filter { ["Nora", "Ellis"].contains($0.text) }.reduce(CGRect.null) { $0.union($1.area) }
    let number = try #require(words.first { $0.text == "5550104728" }).area
    model.add(.blackout(name.insetBy(dx: -1, dy: -1), text: "Nora Ellis"), to: desk.page(0).id)
    let black = try #require(desk.page(0).marks.first).id
    gate.close(0)
    gate.close(1)
    let way = CGSize(width: number.midX - name.midX, height: number.midY - name.midY)
    let gesture = Packet.Gesture()
    switch how {
    case "resize":
      let corner = CGPoint(x: number.maxX + 2, y: number.minY - 2)
      model.resize(black, .bottomRight, to: corner, keepingShape: false, during: gesture)
    case "move": model.move([black], by: way, during: gesture)
    case "duplicate":
      model.select(black)
      model.duplicateSelected()
      let twin = try #require(desk.page(0).marks.last).id
      model.move([twin], by: CGSize(width: way.width - 12, height: way.height + 12), during: gesture)
    default: model.move([black], by: way, to: desk.page(1).id, during: gesture)
    }
    let all = model.packet.pages.flatMap(\.marks).compactMap(\.blackout)
    #expect(all.last?.text == nil, "it says what it covered before: \(all.last?.text ?? "")")
    // What is kept if the app ends now says nothing wrong either.
    model.add(.box(CGRect(x: 60, y: 200, width: 80, height: 40)), to: desk.page(2).id)
    gate.open()
    try await desk.settle()
    // Taking back something else afterwards doesn't bring the old words with it.
    model.undo()
    let hidden = try await PDFKitReader().hidden(in: model.packet, leaving: [])
    let wanted = how == "to page 2" ? "month" : "5550104728"
    #expect(hidden.texts.contains { $0.text.contains(wanted) }, "\(hidden.texts)")
    await desk.close()
  }

  @Test("Black over two lines is known as a whole, also if one of them was cropped off before anybody read them")
  func croppedBeforeRead() async throws {
    let (desk, gate) = try waiting()
    let id = desk.page(0).id
    try await cover("Nora Ellis 5550104728", of: desk)
    desk.model.change { try $0.crop([id: CGRect(x: 0, y: 670, width: 612, height: 122)]) }
    gate.open()
    _ = await desk.model.texts.text(of: desk.page(0))
    try await desk.settle()
    let hidden = try await PDFKitReader().hidden(in: desk.model.packet, leaving: [])
    #expect(hidden.words.map(\.text).contains("5550104728"), "\(hidden.texts)")
    await desk.close()
  }

  /// Two lines of a scan that leans, *Nora Ellis* and *5550104728*, under one black area. The upper one or both are
  /// cropped off, and then the page is laid straight.
  @Test(
    "What was blacked out and cropped off is still known once the page was laid straight", arguments: [true, false],
    [true, false])
  func croppedAndLaidStraight(_ isCutThrough: Bool, isRead: Bool) async throws {
    let lines =
      ["Let to Nora Ellis from May", "Passport 5550104728", "", ""]
      + [
        "The rent is due on the first day of each month", "The home and the garden are kept in good repair",
        "The keys were handed over on the first of the month", "The garden is watered by whoever lives there",
        "Nobody keeps animals in the home without asking first", "The heating is paid by whoever lives in the rooms",
      ]
    let desk = try CoverDesk(Scans.file([lines, ["Signed for Nora Ellis in spring"]], leaning: [1, 0]))
    let id = desk.page(0).id
    let covered = try await desk.words().filter { ["Nora", "Ellis", "5550104728"].contains($0.text) }.map(\.area)
    let number = try #require(covered.last)
    #expect(covered.count == 3)
    let area = covered.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -1, dy: -1)
    // Nobody has read it if it was drawn just now, or by 0.9.1.
    desk.model.add(.blackout(area, text: isRead ? "Nora Ellis\n5550104728" : nil), to: id)
    let top = isCutThrough ? number.maxY + 3 : area.minY - 4
    desk.model.change { try $0.crop([id: CGRect(x: 0, y: 0, width: 612, height: top)]) }
    #expect(desk.page(0).marks.count == (isCutThrough ? 1 : 0))
    desk.model.straighten([id])
    try await desk.until("it is straight") { desk.page(0).hasOriginal }
    let hidden = try await PDFKitReader().hidden(in: desk.model.packet, leaving: [desk.page(1)])
    #expect(hidden.places(on: [desk.page(1)]).contains { $0.text == "Nora Ellis" }, "\(hidden.texts)")
    await desk.close()
  }

  // MARK: What only a copy has read

  enum Before: String, CaseIterable { case rowOfATable, fromLabelToLabel, twoNumbers }

  /// The bytes of its work, with the words as it wrote them down.
  @Test("What 0.9.1 covered is looked for as if it was covered now", arguments: Before.allCases)
  func coveredBefore(_ what: Before) async throws {
    let (row, right, text, other): ([CoverDesk.Print], CGFloat, String, String) =
      switch what {
      case .rowOfATable:
        (
          [("4417 1234 5678", 72, 700), ("2310.50", 260, 700)], 320, "4417 1234 5678 2310.50",
          "Paid from 4417 1234 5678"
        )
      // The answer stands after both labels in the file.
      case .fromLabelToLabel:
        (
          [("Tenant:", 72, 700), ("Date:", 260, 700), ("The home is let", 72, 640), ("Nora Ellis", 122, 700)], 300,
          "Tenant: Date:", "Signed for Nora Ellis in spring"
        )
      case .twoNumbers:
        ([("10482", 72, 700), ("4417 1234 5678", 160, 700)], 260, "10482 4417 1234 5678", "Paid from 4417 1234 5678")
      }
    let file = try SourceFile(contents: CoverDesk.pdf([row, [(other, 72, 700)]]), from: URL(filePath: "/old.pdf"))
    var packet = Packet(file)
    try packet.add(
      .blackout(CGRect(x: 70, y: 696, width: right - 70, height: 16), text: text), to: packet.pages[0].id)
    var kept = try #require(JSONSerialization.jsonObject(with: packet.savedWork.data()) as? [String: Any])
    kept["reader"] = nil
    let work = try SavedWork(reading: JSONSerialization.data(withJSONObject: kept))
    let pages = try Packet(restoring: work, files: [file])
    let hidden = try await PDFKitReader().hidden(in: pages, leaving: pages.pages)
    #expect(!hidden.places(on: [pages.pages[1]]).isEmpty, "looked for \(hidden.texts)")
  }

  @Test("A date that goes on in the next line is known whole, also if nobody has read its page before the copy")
  func overTwoLines() async throws {
    let desk = try CoverDesk(
      CoverDesk.pdf([
        [("The tenant was born on 9 June", 72, 700), ("1994 in the house of his parents", 72, 684)],
        [("Date of birth: 9 June 1994", 72, 700)],
      ]))
    for y in [684, 700] {
      let line = CGRect(x: 70, y: CGFloat(y) - 3, width: 200, height: 14)
      desk.model.add(.blackout(line), to: desk.page(0).id)
    }
    let hidden = try await PDFKitReader().hidden(in: desk.model.packet, leaving: [desk.page(1)])
    #expect(hidden.places(on: [desk.page(1)]).contains { $0.text.contains("9 June 1994") }, "\(hidden.texts)")
    await desk.close()
  }

  // MARK: Words that are read by themselves

  @Test(
    "Black says what it covers as soon as its page was read, however it came there, and no file is called by it",
    arguments: ["brought to a new version", "undone and done again", "only read for a copy"])
  func learnsOnceRead(_ how: String) async throws {
    let (desk, gate) = try waiting(named: "Nora Ellis lease")
    let (model, id) = (desk.model, desk.page(0).id)
    try await cover("Nora Ellis", of: desk)
    switch how {
    case "undone and done again":
      model.undo()
      gate.open()
      _ = await model.texts.text(of: desk.page(0))
      model.redo()
    case "only read for a copy":
      // It is out of sight, so nobody reads it for the window.
      model.change { try $0.crop([id: CGRect(x: 0, y: 0, width: 612, height: 660)]) }
      #expect(model.order(for: desk.page(2)).name.text == "Document")
      gate.open()
      model.send(aim: .save)
      try await desk.until("the last look") { model.copyToSend != nil }
    default:
      let new = try SourceFile(contents: HiddenDesk.pdf(Self.lease + [["Nor here"]]), from: URL(filePath: "/new.pdf"))
      let old = model.packet.savedWork
      let work = try old.fitted(to: Packet(new), insteadOf: old.sources[0].digest).work
      let brought = try Packet(restoring: work, files: [new])
      model.change { $0 = brought }
      #expect(model.order(for: desk.page(2)).name.text == "Document")
      gate.open()
      _ = await model.texts.text(of: desk.page(0))
    }
    try await desk.settle()
    let black = try #require((desk.page(0).marks + desk.page(0).cutOff).last?.blackout)
    #expect(model.text(under: black, on: id) == "Nora Ellis", "the margin says it")
    #expect(model.order(for: desk.page(2)).name.text == "Lease, page 3")
    #expect(Hidden(in: model.packet).pagesToRead.isEmpty, "every copy reads it again")
    await desk.close()
  }

  @Test("Whatever is held stays in the hand when a page is read, and Escape brings it back", arguments: [true, false])
  func readWhileHeld(_ isBlack: Bool) async throws {
    let (desk, gate) = try waiting()
    let model = desk.model
    let box = Mark.box(CGRect(x: 60, y: 200, width: 80, height: 40))
    model.add(box, to: desk.page(2).id)
    try await cover("5550104728", of: desk)
    let held = isBlack ? try #require(desk.page(0).marks.last) : box
    try await cover("Nora Ellis", of: desk)
    func way() throws -> CGFloat {
      try #require(model.packet.page(with: held.id)?[held.id]).frame.minX - held.frame.minX
    }
    let gesture = Packet.Gesture()
    for step in 1...20 { model.move([held.id], by: CGSize(width: step, height: 0), during: gesture) }
    gate.open()
    try await desk.settle()
    #expect(try way() == 20)
    for step in 21...30 { model.move([held.id], by: CGSize(width: step, height: 0), during: gesture) }
    #expect(try abs(way() - 30) < 0.01)
    model.cancel(gesture)
    #expect(try way() == 0)
    #expect(desk.black.contains("Nora Ellis") && desk.black.contains("5550104728"), "\(desk.black)")
    await desk.close()
  }

  @Test("Words that are read by themselves are nothing that somebody did")
  func readingIsNoChange() async throws {
    let (desk, gate) = try waiting()
    let model = desk.model
    try await cover("Nora Ellis", of: desk)
    model.add(.box(CGRect(x: 60, y: 200, width: 80, height: 40)), to: desk.page(2).id)
    model.undo()
    model.sentAt = .now
    try await model.saver.settle()
    let (before, changed, saved) = (model.packet, model.changedAt, model.saver.savedAt)
    // One that was made meanwhile has read the page itself.
    let hidden = try await PDFKitReader().hidden(in: before, leaving: [])
    gate.open()
    try await desk.settle()
    #expect(
      desk.page(0).marks.last?.blackout?.text == "Nora Ellis" && before.pages[0].marks.last?.blackout?.text == nil)
    #expect(model.packet.undoName == "Black Out" && model.packet.redoName == "Draw Box")
    #expect(model.sentAt != nil && model.changedAt == changed)
    #expect(model.saver.isSettled && model.saver.savedAt == saved, "it is saved again")
    #expect(
      hidden.isStill(in: model.packet) && model.packet.pages.showTheSame(as: before.pages), "a copy is made again")
    model.redo()
    #expect(desk.page(2).marks.count == 1)
    // Black that is moved is something else.
    model.move([try #require(desk.page(0).marks.last).id], by: CGSize(width: 9, height: 0), during: Packet.Gesture())
    #expect(!hidden.isStill(in: model.packet) && !model.packet.pages.showTheSame(as: before.pages))
    await desk.close()
  }

  // MARK: Names of files that nobody sees

  @Test(
    "While nobody has read what is black, a page that is dragged out and the files of a split are called *Document*")
  func neutralNames() async throws {
    let (desk, gate) = try waiting(named: "Nora Ellis lease")
    try await cover("Nora Ellis", of: desk)
    #expect(desk.model.order(for: desk.page(2)).name.text == "Document")
    gate.open()
    try await desk.settle()
    #expect(desk.model.order(for: desk.page(2)).name.text == "Lease, page 3")
    // Nothing is printed under this one. That is known, and stays known when the page is long out of sight.
    desk.model.blackOut([Cover(area: CGRect(x: 300, y: 100, width: 60, height: 30))], on: desk.page(1).id)
    try await desk.settle()
    #expect(desk.page(1).marks.last?.blackout?.text == "")
    #expect(Hidden(in: desk.model.packet).pagesToRead.isEmpty)
    await desk.close()
    // It never can be read.
    let never = SlowReader.Gate()
    never.fail(0)
    let other = try CoverDesk(HiddenDesk.pdf(Self.lease), name: "Nora Ellis lease", reader: SlowReader(never))
    try await cover("Nora Ellis", of: other)
    let place = other.folder.appending(path: "Parts")
    other.model.split(.every(1), to: place)
    try await other.until("the files") { other.model.splitting == nil }
    let names = try FileManager.default.contentsOfDirectory(atPath: place.path)
    #expect(names.count == 3 && names.allSatisfy { $0.hasPrefix("Document") }, "\(names)")
    await other.close()
  }

  // MARK: What nobody could read is said

  @Test("That nobody could read a page is said, whatever else is open, and for each page", arguments: [true, false])
  func unreadIsSaid(_ isDragged: Bool) async throws {
    let gate = SlowReader.Gate()
    gate.fail(2)
    let desk = try CoverDesk(HiddenDesk.pdf(Self.lease + [["Nor here"]]), reader: SlowReader(gate))
    let model = desk.model
    try await cover("5550104728", of: desk)
    try await desk.until("the offer") { model.isSaid("elsewhere") }
    func said() -> [String] { model.messages.all.map(\.message.title) }
    if isDragged {
      gate.fail(3)
      for index in [2, 1, 3] {
        let file = desk.folder.appending(path: "\(index).pdf")
        model.say(await PagePromise.write(model.order(for: desk.page(index)), to: file), of: desk.page(index).id)
      }
      #expect(said().contains { $0.hasPrefix("Pages 3 and 4 couldn’t be read") }, "\(said())")
      #expect(said().contains { $0.contains("no file was made") }, "\(said())")
    } else {
      model.split(.every(1), to: desk.folder.appending(path: "Parts"))
      try await desk.until("the question") { model.isSaid("split") && model.splitting == nil }
      model.messages.end("split", .otherAction)
      try await desk.until("the files") { model.splitting == nil }
      #expect(said().contains { $0.hasPrefix("Page 3 couldn’t be read") }, "\(said())")
    }
    #expect(model.isSaid("elsewhere"), "the offer is still there")
    await desk.close()
  }

  // MARK: What is no mistake

  @Test("A copy isn't stopped because the lines of a cell are read in another order, or because of small letters")
  func isNoMistake() async throws {
    let table: [CoverDesk.Print] = [
      ("Grace", 72, 700), ("Rent for the month", 180, 700), ("Young", 72, 686), ("of May and heating", 180, 686),
      ("4417 1234", 72, 640), ("Paid", 180, 640), ("5678 9113", 72, 626), ("in cash", 180, 626),
      ("Signed for Grace Young, 4417 1234 5678 9113, in Ottawa", 72, 400),
    ]
    let desk = try CoverDesk(CoverDesk.pdf([table]))
    for area in [CGRect(x: 68, y: 680, width: 60, height: 34), CGRect(x: 68, y: 620, width: 70, height: 34)] {
      desk.model.blackOut([Cover(area: area)], on: desk.page(0).id)
    }
    desk.model.add(.text("ottawa", at: CGPoint(x: 300, y: 520), on: desk.page(0), size: 12), to: desk.page(0).id)
    let typed = try #require(desk.page(0).typed.first?.words.first).area
    desk.model.blackOut([Cover(area: typed)], on: desk.page(0).id)
    try await desk.settle()
    let question = try await desk.question(only: nil)
    #expect(question?.contains("Some things are blacked out") == true, "\(question ?? "nothing"), \(desk.black)")
    await desk.close()
  }
}
