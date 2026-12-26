import CoreGraphics
import Foundation
import MarginUI
import PDFKit
import PrivateStore
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is hidden in a document, at every way out of it. None of this needs a window, so it runs with every change.
@MainActor
@Suite("What is hidden", .serialized)
struct HiddenTests {
  // MARK: The table

  @Test(
    "Before page 2 leaves, somebody hears that it still says what is black on page 1", arguments: HiddenCase.allCases,
    WayOut.allCases)
  func isTold(_ what: HiddenCase, _ way: WayOut) async throws {
    let desk = try HiddenDesk(what)
    let outcome = try await desk.leave(by: way) { try await desk.hide() }
    switch way {
    case .copyNotes, .copyWords:
      // These take words from page 1, where it is covered.
      let text = try #require(outcome.text)
      let covered = what == .partlyCovered ? "0104" : what.secret
      #expect(!text.contains(covered) && !text.contains("Ellis"), "\(text)")
      if way == .copyNotes, what.isInSight { #expect(text.contains("[blacked out]"), "\(text)") }
    case .send, .share, .save, .folder, .print, .somePages, .split, .dragOut, .tryAgain:
      #expect(outcome.asked == (what.told == .stillWritten), "\(outcome)")
      #expect(outcome.saidUnread == isUnreadSaid(what, way), "\(outcome)")
      // Nothing is there before somebody has decided, and nothing stops anybody without a reason.
      #expect(outcome.copies.isEmpty == (what.told == .stillWritten))
      #expect(!outcome.names.isEmpty && !outcome.names.contains { $0.contains("Nora") || $0.contains("Ellis") })
      if what.told == .name { #expect(outcome.names.allSatisfy { $0.hasPrefix("Lease") }, "\(outcome.names)") }
    }
    await desk.close()
  }

  /// A page that is written by itself is only looked through itself, and the one that couldn't be read may be another.
  private func isUnreadSaid(_ what: HiddenCase, _ way: WayOut) -> Bool {
    switch (what, way) {
    case (.unreadPage, .dragOut), (.unreadPage, .somePages), (.unreadPage, .share), (.unreadPage, .tryAgain): false
    default: what.told == .unread
    }
  }

  @Test(
    "Once it is covered there as well it leaves, and nothing in the copy says it",
    arguments: HiddenCase.allCases.filter { $0.told == .stillWritten },
    WayOut.allCases.filter { ![.copyNotes, .copyWords, .tryAgain].contains($0) })
  func isGone(_ what: HiddenCase, _ way: WayOut) async throws {
    let desk = try HiddenDesk(what)
    let outcome = try await desk.leave(by: way) {
      try await desk.hide()
      try await desk.hideEverywhere()
    }
    #expect(!outcome.asked && !outcome.copies.isEmpty && !outcome.says(what.secret), "\(outcome.names)")
    await desk.close()
  }

  // MARK: The value

  @Test("What is typed later, moved under black or changed there is known as it is now")
  func typedUnderBlack() async throws {
    let desk = try HiddenDesk(.typedNumber)
    let model = desk.model
    try await desk.hide()
    func hidden() async throws -> Hidden {
      try await model.engines.pages.hidden(in: model.packet, leaving: [])
    }
    let before = try await hidden()
    #expect(before.texts == [.init("5550104728", isTyped: true)] && before.isStill(in: model.packet))
    // The answer is another one now, and the black area is as it was.
    let typed = try #require(desk.page(0).marks.first { $0.isText })
    _ = model.change { try $0.setText(of: typed.id, to: "Frank Miller") }
    #expect(!before.isStill(in: model.packet))
    #expect(try await hidden().words.map(\.text) == ["Frank Miller"])
    // Nothing is under it any more.
    let gesture = Packet.Gesture()
    model.move([typed.id], by: CGSize(width: 0, height: -300), during: gesture)
    #expect(try await hidden().words.isEmpty)
    // Moved over it again, resized and doubled, the black knows it too.
    let black = try #require(desk.page(0).marks.first { $0.isBlackout })
    model.move([black.id], by: CGSize(width: 0, height: -300), during: Packet.Gesture())
    #expect(try await hidden().texts.map(\.text) == ["Frank Miller"])
    model.resize(
      black.id, .topRight, to: CGPoint(x: black.frame.maxX + 4, y: black.frame.maxY - 296), keepingShape: false,
      during: Packet.Gesture())
    #expect(try await hidden().texts.map(\.text) == ["Frank Miller"])
    model.select(black.id)
    model.duplicateSelected()
    model.delete([black.id])
    let twin = try #require(desk.page(0).marks.first { $0.isBlackout })
    let place = try #require(desk.page(0).marks.first { $0.isText }).frame
    model.move(
      [twin.id], by: CGSize(width: place.minX - twin.frame.minX, height: place.minY - twin.frame.minY),
      during: Packet.Gesture())
    #expect(try await hidden().texts.map(\.text).joined().contains("Frank"))
    await desk.close()
  }

  @Test("Black over a page that couldn't be read is learned once it can be, and is named until then")
  func learnsLater() async throws {
    let desk = try HiddenDesk(.blackOnUnreadPage)
    try await desk.hide()
    let (packet, pages) = (desk.model.packet, desk.model.packet.pages)
    let reader = PDFKitReader()
    let blind = try await desk.model.engines.pages.hidden(in: packet, leaving: pages)
    #expect(blind.unread(in: pages) == [pages[0].id] && blind.words.isEmpty)
    // Also for a copy that the page isn't in: nobody knows what is black there.
    #expect(blind.unread(in: [pages[2]]) == [pages[0].id])
    let seeing = try await reader.hidden(in: packet, leaving: pages)
    #expect(seeing.unread(in: pages).isEmpty && seeing.words.first?.text == "Nora Ellis")
    // Whoever forgets to look gets a warning, and no silence.
    #expect(Hidden(in: packet).unread(in: pages) == [pages[0].id])
    await desk.close()
  }

  @Test("A page that can't be drawn isn't a page without words, and that isn't remembered")
  func unreadIsNotEmpty() async throws {
    let dot = try #require(
      CGContext(
        data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage())
    // A scan so small that there is no picture of it.
    let strange = Page(Sheet(try PagePicture(dot), size: CGSize(width: 0.1, height: 0.1)))
    await #expect(throws: PageNotRead.self) { _ = try await PDFKitReader().words(on: strange) }
    #expect(ScanWords.shared.known(strange) == nil)
    let empty = Packet(try SourceFile(contents: HiddenDesk.pdf([[]]), from: URL(filePath: "/empty.pdf")))
    #expect(try await PDFKitReader().words(on: empty.pages[0]).isEmpty, "this one really has none")
    let texts = PageTexts(HiddenDesk.Reader(fails: 0))
    let page = empty.pages[0]
    _ = await texts.text(of: page)
    #expect(texts.couldNotRead(page) && texts.words(on: page).isEmpty)
    texts.forgetFailure(on: page)
    #expect(texts.text(on: page) == nil && !texts.couldNotRead(page))
  }

  @Test(
    "The watermark, the page number and a stamp are looked through too", arguments: ["watermark", "number", "stamp"])
  func labels(_ where: String) async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    try await desk.hide()
    let (id, words) = (desk.page(2).id, "Only for Nora Ellis")
    switch `where` {
    case "watermark":
      _ = model.change { $0.setLabels(PageLabels(watermark: Watermark(words: words)), named: "Add") }
    case "number":
      _ = model.change { $0.setLabels(PageLabels(numbers: PageNumbers(words: words + " {n}")), named: "Add") }
    default: model.add(Mark(.stamp(Stamp.usual(words, at: CGPoint(x: 300, y: 300)))), to: id)
    }
    let outcome = try await desk.leave(by: .somePages, only: 2) {}
    #expect(outcome.asked && outcome.copies.isEmpty)
    await desk.close()
  }

  @Test("A name that ends on the next line is one name, although each line has black of its own")
  func acrossLines() async throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"], ["x"]]), from: URL(filePath: "/x.pdf")))
    let id = packet.pages[0].id
    // The second line was covered first, and something in the next column in between.
    try packet.add(.blackout(CGRect(x: 72, y: 682, width: 200, height: 14), text: "Wood for a year"), to: id)
    try packet.add(.blackout(CGRect(x: 400, y: 690, width: 90, height: 14), text: "none"), to: id)
    try packet.add(.blackout(CGRect(x: 72, y: 700, width: 300, height: 14), text: "the home is let to Mark"), to: id)
    #expect(Hidden.now(in: packet).words.map(\.text).contains("Mark Wood"))
    // Two lines at different ends of the page have nothing to do with each other.
    var apart = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
    for (y, text) in [(700, "let to Mark"), (300, "Wood for a year")] {
      try apart.add(.blackout(CGRect(x: 72, y: y, width: 300, height: 14), text: text), to: apart.pages[0].id)
    }
    #expect(!Hidden.now(in: apart).words.map(\.text).contains("Mark Wood"))
  }

  @Test("What hangs under the pointer while a page is dragged is black where the page is")
  func pictureUnderThePointer() throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["Nora Ellis"]]), from: URL(filePath: "/x.pdf")))
    try packet.add(.blackout(CGRect(x: 0, y: 396, width: 612, height: 396)), to: packet.pages[0].id)
    // The sheet as the strip has it: only what is printed, here all white.
    let sheet = try #require(
      CGContext(
        data: nil, width: 60, height: 78, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    sheet.setFillColor(gray: 1, alpha: 1)
    sheet.fill(CGRect(x: 0, y: 0, width: 60, height: 78))
    let picture = DocumentStage.picture(
      of: packet.pages[0], on: try #require(sheet.makeImage()), CGSize(width: 60, height: 78))
    let seen = try #require(picture.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    let (upper, lower) = (seen.colorAt(x: 20, y: 10), seen.colorAt(x: 20, y: seen.pixelsHigh - 10))
    #expect((upper?.brightnessComponent ?? 1) < 0.1 && (lower?.brightnessComponent ?? 0) > 0.9)
  }

  @Test("What was typed and lies under black doesn't go to the clipboard with the marks around it")
  func copyingMarks() async throws {
    let desk = try HiddenDesk(.typedNumber)
    let model = desk.model
    model.add(.box(CGRect(x: 60, y: 200, width: 80, height: 40)), to: desk.page(0).id)
    try await desk.hide()
    model.selectedMarks = Set(desk.page(0).marks.map(\.id))
    let copied = model.marksToCopy
    #expect(copied.count == 2 && copied.contains { $0.isBlackout })
    #expect(!String(decoding: try JSONEncoder().encode(copied), as: UTF8.self).contains("5550104728"))
    // With the black taken away it goes along like the others.
    model.delete(desk.page(0).marks.filter { $0.isBlackout }.map(\.id))
    model.selectedMarks = Set(desk.page(0).marks.map(\.id))
    #expect(model.marksToCopy.contains { $0.isText })
    await desk.close()
  }

  // MARK: Names of files

  @Test(
    "A name says nothing that is blacked out, however it is written",
    arguments: [
      ("Nora Ellis passport", "Passport"), ("Ellis, Nora - passport", "Passport"), ("nora_ellis_lease", "lease"),
      ("NoraEllisLease", "Lease"), ("Lease Ellis 2027", "Lease 2027"), ("Lease (Nora Ellis)", "Lease"),
      ("Lease (Nora Ellis, 2027)", "Lease (2027)"), ("Lease - Nora Ellis - signed", "Lease - signed"),
      ("Lease for Nora Ellis", "Lease"), ("Letter to Ellis about rent", "Letter about rent"),
      ("Nora Ellis’s lease", "Lease"), ("NORA ELLIS", "Document"), ("nóra ellis lease", "lease"),
      ("Passport 5550104728", "Passport"), ("Passport 555-010-4728 scan", "Passport scan"),
      ("Rental agreement", "Rental agreement"), ("Honorary lease", "Honorary lease"), ("Address list", "Address list"),
      ("Trellis plan", "Trellis plan"), ("Nora Ellis, pages 2–3", "Pages 2–3"),
    ])
  func names(_ name: String, _ clean: String) throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
    for text in ["Nora Ellis,", "Passport 5550104728", "Address"] {
      try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: text), to: packet.pages[0].id)
    }
    let hidden = Hidden.now(in: packet)
    let found = hidden.cleaned(name, orElse: "Document")
    #expect(found.text == clean && found.says.isEmpty)
    #expect(hidden.name(name).says.isEmpty == (name == clean))
    #expect(hidden.name(name).text == name, "what somebody chose is theirs")
    // The same for whoever can't wait.
    #expect(
      Hidden.cleaned(name, in: packet, orElse: "Document", sorted: Telling.wordsNow).text
        == clean)
  }

  @Test("Short names and names in capitals count in the name of a file too")
  func shortNames() throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
    // The same name twice, the second time not as somebody's whole name.
    for text in ["Amy", "Wu Li", "AMY", "Maria de la Cruz"] {
      try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: text), to: packet.pages[0].id)
    }
    let hidden = Hidden.now(in: packet)
    #expect(hidden.cleaned("T4 Li", orElse: "Document").text == "T4")
    #expect(hidden.cleaned("Amy lease", orElse: "Document").text == "Lease")
    #expect(hidden.cleaned("Bail de la maison li", orElse: "Document").text == "Bail de la maison li")
    #expect(hidden.cleaned("Cruz Lease", orElse: "Document").text == "Lease")
    // An initial beside the family name goes with it.
    #expect(hidden.cleaned("Lease M. Cruz", orElse: "Document").text == "Lease")
    #expect(hidden.cleaned("Cruz, M - lease", orElse: "Document").text == "Lease")
    #expect(hidden.cleaned("Plan B Cruz", orElse: "Document").text == "Plan B")
  }

  @Test("The last look says what the name says, proposes one without it, and takes another")
  func namingACopy() async throws {
    let desk = try HiddenDesk(.fileName)
    let model = desk.model
    try await desk.hide()
    model.send(aim: .send)
    try await desk.until("the last look") { model.copyToSend != nil }
    let copy = try #require(model.copyToSend)
    #expect(
      model.naming.map(LookName.init)
        == LookName(says: ["Nora Ellis"], text: "Lease, blacked out", proposed: "Lease, blacked out", stillSays: [])
    )
    model.nameCopy("Ellis 2027")
    #expect(model.outgoingName(of: copy).text == "Ellis 2027" && model.naming?.now.says == ["Ellis"])
    model.nameCopy("   ")
    #expect(model.outgoingName(of: copy).text == "Lease, blacked out" && model.naming?.now.says == [])
    model.nameCopy("Spring")
    #expect(model.outgoingName(of: copy).text == "Spring")
    model.leaveSheet()
    #expect(model.naming == nil)
    await desk.close()
  }

  // MARK: The other order, and one way of looking

  @Test("The margin calls a number in boxes a number, without the dashes that are printed between")
  func dashesSayNothing() async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    let id = desk.page(1).id
    for (x, digits) in [(80, "987"), (140, "65"), (180, "4321")] {
      model.add(.text(digits, at: CGPoint(x: CGFloat(x), y: 416), on: desk.page(1), size: 12), to: id)
    }
    // What was printed under it, as the drag over the boxes wrote it down.
    let area = CGRect(x: 72, y: 400, width: 200, height: 20)
    _ = model.change { try $0.add(.blackout(area, text: "– –"), to: id) }
    let black = try #require(desk.page(1).marks.compactMap(\.blackout).first)
    #expect(model.text(under: black, on: id) == "987 65 4321" && model.name(of: black, on: id) == "Number")
    #expect(!Hidden.now(in: model.packet).texts.contains { !$0.text.contains(where: \.isNumber) })
    let other = CGRect(x: 72, y: 300, width: 90, height: 20)
    _ = model.change { try $0.add(.blackout(other, text: "Phone – –"), to: id) }
    let label = try #require(desk.page(1).marks.compactMap(\.blackout).last)
    #expect(model.text(under: label, on: id) == "Phone")
    await desk.close()
  }

  /// A document that nobody has opened in a window, with the only line of its first page black.
  private func model(covering text: String, _ others: [[String]]) async throws -> DocumentModel {
    let folder = URL.temporaryDirectory.appending(path: "order-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appending(path: "Lease.pdf")
    try HiddenDesk.pdf([[text]] + others).write(to: file)
    var engines = Engines.real(Keeper(WorkInMemory()))
    engines.pages = PDFKitReader()
    let model = DocumentModel(
      OpenedDocument(file: try ReadFile(file), found: FoundWork()), engines: engines, person: Person(engines.keeper),
      outbox: Outbox(in: folder.appending(path: "Outbox")))
    model.blackOut(
      [Cover(area: CGRect(x: 70, y: 695, width: 300, height: 20), text: text)], on: model.packet.pages[0].id)
    for _ in 0..<100 where model.message == nil { try await Task.sleep(for: .milliseconds(10)) }
    return model
  }

  private func look(_ model: DocumentModel) async throws -> CheckedCopy? {
    model.send(aim: .save)
    for _ in 0..<1_500 where model.sheet == .lastLook(.working) { try await Task.sleep(for: .milliseconds(10)) }
    return model.copyToSend
  }

  @Test(
    "A name is found in the other order too, and called as it was covered",
    arguments: [
      ("Grace Young", "Tenant: Young, Grace"), ("Grace Young", "YOUNG GRACE"),
      ("Young, Grace", "for Grace Young today"), ("Grace Anne Young", "Young, Grace Anne"),
      ("Young, Grace Anne", "for Grace Anne Young"), ("Will Smith", "Smith, Will"),
      ("Grace Young", "write to young.grace@example.com"), ("Nora Ellis", "Ellis, Nora"),
      ("Nora M. Ellis", "Ellis, Nora M."), ("Maria de la Cruz", "de la Cruz, Maria"),
    ])
  func otherOrder(_ covered: String, _ other: String) async throws {
    let model = try await model(covering: covered, [[other]])
    #expect(model.message?.title == "“\(covered)” is on page 2 too.")
    #expect(model.message?.detail == "It would still be in the copy.")
    let copy = try await look(model)
    #expect(copy?.stillSays.contains { $0.text == covered } == true)
    guard case .lastLook(.attention(_, let message, _)) = model.sheet else {
      return #expect(Bool(false), "\(String(describing: model.sheet))")
    }
    #expect(message.contains("“\(covered)” is blacked out, but can still be read on page 2."), "\(message)")
    // Covered there as well it is gone, and nobody asks again.
    model.leaveSheet()
    model.messages.endShown(.action)
    #expect(try await look(model)?.stillSays.isEmpty == true)
    await model.close()
  }

  @Test(
    "A sentence that only has the same words isn't the name in the other order",
    arguments: [
      ("Will Smith", "The smith will mend it"), ("Will Smith", "Will you pay"),
      ("Mark Wood", "the wood marks easily"),
      ("Rose Hill", "Up the hill roses grow"), ("Grace Young", "Young Gracefield"), ("Frank Page", "Page, frankly"),
    ])
  func onlyTheSameWords(_ covered: String, _ other: String) async throws {
    let model = try await model(covering: covered, [[other]])
    #expect(model.message == nil, "\(model.message?.title ?? "")")
    #expect(try await look(model)?.stillSays.isEmpty == true)
    await model.close()
  }

  @Test("The offer finds what the last look finds, each place once, and says the same after going back")
  func oneWayOfLooking() async throws {
    let model = try await model(
      covering: "Tenant: Grace Young’s",
      [["Grace Young’s lease", "grace.young84@example.com", "Young, Grace"], ["Signed: Grace Young"]])
    #expect(model.message?.title.hasSuffix(" in 4 more places.") == true, "\(model.message?.title ?? "nothing")")
    let copy = try await look(model)
    #expect(model.message == nil, "nothing that can't be pressed lies over the last look")
    #expect(Set(copy?.stillSays.map(\.page) ?? []) == [2, 3])
    model.leaveSheet()
    #expect(model.message?.title.hasSuffix(" in 4 more places.") == true, "\(model.message?.title ?? "nothing")")
    model.messages.endShown(.action)
    #expect(model.packet.pages.map { $0.marks.count(where: \.isBlackout) } == [1, 3, 1])
    #expect(try await look(model)?.stillSays.isEmpty == true)
    await model.close()
  }

  // MARK: The settings

  /// What 0.9.1 left in the settings, as it wrote it.
  private static let left = """
    {"kind":"watermark","words":"For Olive Hart's lawyer only, case 4417","numerals":"arabic","edge":"middle",
    "side":"centre","distance":36,"pages":"all","from":1,"countsLeftOut":false,"matchesPage":false,"isBold":true,
    "hasGround":false,"isAcross":false,"strength":"strong","colour":"rust"}
    """

  @Test("The words of a watermark are gone from the settings at the first start, and its look stays")
  func settingsHoldNoWords() throws {
    let before = Settled.store
    let name = "hidden-\(UUID().uuidString)"
    let store = try #require(UserDefaults(suiteName: name))
    Settled.store = store
    defer {
      store.removePersistentDomain(forName: name)
      Settled.store = before
    }
    func said() -> String {
      "\(store.persistentDomain(forName: name) ?? [:])" + kept("LastWatermark") + kept("LastPageNumbers")
    }
    func kept(_ key: String) -> String { store.data(forKey: key).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    store.set(Data(Self.left.utf8), forKey: "LastWatermark")
    store.set(Data("something else".utf8), forKey: "LastPageNumbers")
    Settled.forgetWordsOfLabels()
    #expect(!said().contains("Olive") && !said().contains("4417") && store.data(forKey: "LastPageNumbers") == nil)
    var look = try #require(Settled.labels(.watermark))
    #expect(look.words == LabelChoices(.watermark).words)
    #expect(look.isBold && !look.isAcross && look.strength == .strong && look.colour == .rust)

    // Nor do they get there again.
    look.words = "For Olive Hart only"
    Settled.setLabels(look)
    var numbers = LabelChoices(.numbers)
    (numbers.words, numbers.start, numbers.side) = ("Case 4417, {n}", 4_417, .right)
    Settled.setLabels(numbers)
    #expect(!said().contains("Olive") && !said().contains("4417") && Settled.labels(.numbers)?.side == .right)
  }

  // MARK: What a page that was dragged out says

  @Test("A page that still says something stays here, and Look… opens the last look for it")
  func lookAfterDragging() async throws {
    let desk = try HiddenDesk(.printedName)
    let model = desk.model
    try await desk.hide()
    model.messages.endShown(nil)
    _ = try await desk.leave(by: .dragOut) {}
    let title = "Something you blacked out can still be read on page 2, so no file was made."
    #expect(model.message?.title == title && model.message?.action == "Look…")
    model.messages.endShown(.action)
    #expect(model.aim == .save && model.sendingOnly == [desk.page(1).id])
    try await desk.until("the last look") { model.copyToSend != nil }
    #expect(model.copyToSend?.stillSays.map(\.page) == [2])
    await desk.close()
  }
}

extension HiddenDesk {
  /// Lets page 2 out, or all pages where that is what the way does.
  ///
  /// - Parameters:
  ///   - index: The page that leaves by the ways that are about one page.
  ///   - hide: Called when somebody hides something: before, or in the middle of it for trying again.
  func leave(by way: WayOut, only index: Int = 1, _ hide: () async throws -> Void) async throws -> Outcome {
    if way != .tryAgain { try await hide() }
    let (words, look) = (Words.current, Words.current.look)
    var outcome = Outcome()

    /// Reads the last look, and says which copy may go. Nobody goes on if there is a question.
    func lastLook(_ aim: MarginUI.LastLook.Aim, only: [Page.ID]? = nil, isBegun: Bool = false) async throws
      -> CheckedCopy?
    {
      if !isBegun { model.send(aim: aim, only: only) }
      try await until("the last look") {
        !self.printed.isEmpty || self.model.sheet != nil && self.model.sheet != .lastLook(.working)
      }
      if let printed = printed.first {
        outcome.names.append(printed.name)
        return printed.copy
      }
      guard case .lastLook(let state) = model.sheet else { return nil }
      let copy = try #require(model.copyToSend, "\(state)")
      outcome.names.append(model.outgoingName(of: copy).text)
      outcome.saidName = model.naming?.says.isEmpty == false
      switch state {
      case .attention(let rows, let message, _):
        outcome.asked = message.contains("blacked out") && message.contains("can still be read")
        outcome.saidUnread = rows.contains { $0.label.contains("couldn’t be read") && $0.needsLook }
      case .ready(let rows):
        outcome.saidUnread = rows.contains { $0.label.contains("couldn’t be read") && $0.needsLook }
      default: Issue.record("\(state)")
      }
      return outcome.asked ? nil : copy
    }

    let id = page(index).id
    switch way {
    case .send:
      if let copy = try await lastLook(.send) { outcome.copies.append(copy.data) }
    case .share:
      if let copy = try await lastLook(.send, only: [id]) {
        let file = try model.outbox.file(for: copy, named: model.outgoingName(of: copy))
        outcome.names.append(file.lastPathComponent)
        outcome.copies.append(try Data(contentsOf: file))
      }
    case .save, .somePages:
      if try await lastLook(.save, only: way == .save ? nil : [id]) != nil {
        let file = folder.appending(path: "Out.pdf")
        model.save(to: file)
        try await until("the file") { !self.model.isWriting }
        outcome.copies.append(try Data(contentsOf: file))
      }
    case .folder:
      let place = folder.appending(path: "Finished")
      if try await lastLook(.save) != nil {
        // The settings belong to all tests, and only this moment needs others.
        let before = Settled.store
        let name = "hidden-\(UUID().uuidString)"
        Settled.store = UserDefaults(suiteName: name) ?? .standard
        try Settled.finished.useNow(place)
        model.saveInFolder()
        Settled.store.removePersistentDomain(forName: name)
        Settled.store = before
        try await until("the folder") { !self.model.isWriting }
        for file in try FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil) {
          outcome.names.append(file.lastPathComponent)
          outcome.copies.append(try Data(contentsOf: file))
        }
      }
    case .print:
      if let copy = try await lastLook(.print) {
        let operation = Printing.operation(for: copy, named: copy.hidden.cleaned(model.usualName, orElse: "Document"))
        outcome.names.append(operation?.jobTitle ?? "")
        outcome.copies.append(copy.data)
      }
    case .split:
      let place = folder.appending(path: "Parts")
      let before = model.isSaid("split")
      model.split(.every(1), to: place)
      try await until("the parts") { self.model.splitting == nil }
      #expect(!before)
      let said = model.messages.all.map {
        [$0.message.title, $0.message.detail].compactMap { $0 }.joined(separator: " ")
      }
      outcome.asked = said.contains { $0.contains("can still be read on page") }
      outcome.saidUnread = said.contains { $0.contains("couldn’t be read") }
      let files = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? []
      outcome.names = files.map(\.lastPathComponent) + [model.cleaned(model.name).text]
      outcome.copies = try files.map { try Data(contentsOf: $0) }
    case .dragOut:
      let file = folder.appending(path: "Dragged.pdf")
      let order = model.order(for: page(index))
      outcome.names.append(order.name.text)
      let result = await PagePromise.write(order, to: file)
      model.say(result, of: id)
      if case .stillSays = result { outcome.asked = true }
      if case .unread = result { outcome.saidUnread = true }
      if let data = try? Data(contentsOf: file) { outcome.copies.append(data) }
      #expect(outcome.asked == (model.message?.action == look.lookAtIt))
    case .tryAgain:
      // The copy was fine when it was made, and couldn't be written.
      _ = try await lastLook(.save, only: [id])
      outcome = Outcome()
      let gate = DispatchSemaphore(value: 0)
      model.waitForDisk = { gate.wait() }
      model.save(to: folder.appending(path: "Nowhere/Out.pdf"), as: SaveChoice(size: .smaller))
      model.closeSheet()
      try await hide()
      model.messages.endShown(nil)
      gate.signal()
      // The offer to cover the same elsewhere may stand before it.
      func message() -> Notice? { model.messages.all.first { $0.message.action == look.tryAgain } }
      try await until("the message") { message() != nil }
      model.waitForDisk = {}
      model.messages.end(try #require(message()).id, .action)
      if let copy = try await lastLook(.save, isBegun: true) { outcome.copies.append(copy.data) }
    case .copyNotes:
      let first = page(0)
      let line = CGRect(x: 70, y: 694, width: 460, height: 20)
      model.add(Mark(.highlight(Highlight([line]))), to: first.id)
      if what.isTyped, let typed = page(0).marks.first(where: { $0.isText }) {
        _ = model.change { try $0.setRemark(of: typed.id, to: "mine") }
      }
      model.readMarkedPages()
      try await until("page 1 is read") {
        !self.model.packet.pages.contains { self.model.texts.text(on: $0) == nil && $0.id == first.id }
      }
      outcome.text = model.marksAsText
    case .copyWords:
      let first = model.packet.pages[0]
      let text = await model.texts.text(of: first)
      model.select(
        words: WordSelection(page: first.id, anchor: 0..<0, head: WordPlace(page: first.id, index: text.count)))
      outcome.text = first.id == page(0).id ? model.selectedText : ""
    }
    _ = words
    return outcome
  }
}
