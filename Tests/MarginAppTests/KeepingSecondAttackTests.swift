import AppKit
import CoreText
import DeskKit
import Foundation
import MarginUI
import PDFKit
import Testing
import os

@testable import MarginApp
@testable import MarginCore
@testable import PrivateStore

// Each of these says how it should be.

/// A copy of the store's folder for every moment in which the app could be stopped.
private final class Moments: Sendable {
  private let state = OSAllocatedUnfairLock(initialState: (isOn: false, folders: [URL]()))
  let folder: URL
  let store: URL

  init(of store: URL, in folder: URL) { (self.store, self.folder) = (store, folder) }

  var all: [URL] { state.withLock { $0.folders } }
  func watch(_ isOn: Bool) { state.withLock { $0.isOn = isOn } }

  func take() {
    state.withLock { state in
      guard state.isOn else { return }
      let place = folder.appending(path: "moment \(state.folders.count)")
      try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
      try? FileManager.default.copyItem(at: store, to: place.appending(path: "Private"))
      state.folders.append(place)
    }
  }
}

extension Shelf {
  fileprivate func moments() -> Moments {
    let moments = Moments(of: place.folder, in: files.folder)
    let step = place.options.step
    place.options.step = { kind, now in
      try step(kind, now)
      moments.take()
    }
    return moments
  }

  /// What the app would find for a file if it had been stopped at that moment.
  fileprivate func found(
    for file: URL, at moment: URL
  ) throws -> (shown: [MarginCore.Mark], held: Int, asked: [WorkGlance], documents: Int) {
    var answer: Result<(shown: [MarginCore.Mark], held: Int, asked: [WorkGlance], documents: Int), any Error>?
    let keys = place.keys
    Task {
      do {
        let store = WorkInStore(
          try await PrivateStore.open(at: moment.appending(path: "Private"), keys: keys, options: .init()))
        let count = try await store.documents().count
        let found = try await store.look(for: try ReadFile(file))
        answer = .success(
          (
            found.work?.packet.pages.flatMap(\.marks) ?? [], found.work?.packet.heldBack.count ?? 0,
            found.question?.works.compactMap(\.glance) ?? [], count
          ))
        await found.work?.work.abandon()
      } catch { answer = .failure(error) }
    }
    while answer == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return try #require(answer).get()
  }
}

/// Pages as a scanner makes them: pictures, and with a line of words under each if its app writes one.
private func scanned(_ pages: [(pdf: Data, page: Int)], line: String? = nil) throws -> Data {
  let data = NSMutableData()
  var box = CGRect(x: 0, y: 0, width: 612, height: 792)
  let consumer = try #require(CGDataConsumer(data: data))
  let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
  for (pdf, number) in pages {
    let provider = try #require(CGDataProvider(data: pdf as CFData))
    let page = try #require(CGPDFDocument(provider)?.page(at: number + 1))
    let scale = 150.0 / 72
    let picture = try #require(
      CGContext(
        data: nil, width: Int(612 * scale), height: Int(792 * scale), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    picture.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    picture.fill(CGRect(x: 0, y: 0, width: 612 * scale, height: 792 * scale))
    picture.scaleBy(x: scale, y: scale)
    picture.drawPDFPage(page)
    context.beginPDFPage(nil)
    context.draw(try #require(picture.makeImage()), in: box)
    if let line { write(line, at: CGPoint(x: 240, y: 12), in: context) }
    context.endPDFPage()
  }
  context.closePDF()
  return data as Data
}

private func write(_ text: String, at place: CGPoint, in context: CGContext) {
  let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
  let words = CTLineCreateWithAttributedString(
    NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
  context.textPosition = place
  CTLineDraw(words, context)
}

/// Pages with one line each.
private func pagesSaying(_ pages: [String]) throws -> Data {
  let data = NSMutableData()
  var box = CGRect(x: 0, y: 0, width: 612, height: 792)
  let consumer = try #require(CGDataConsumer(data: data))
  let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
  for text in pages {
    context.beginPDFPage(nil)
    write(text, at: CGPoint(x: 72, y: 700), in: context)
    context.endPDFPage()
  }
  context.closePDF()
  return data as Data
}

/// The state as the app wrote and read it before these changes, word for word.
private struct EarlierState: Codable, Sendable {
  var version = 1
  var document: ContentDigest
  var work: SavedWork
  var added: [WorkState.Added]
  var originals: [String]
  var blanks: WorkState.Blanks
  var glance: Glance

  struct Glance: Codable, Sendable {
    var hasWork: Bool
    var waiting: Int
    var heldDetails: Int
    var heldPages: Int
    var sentAt: Date?
    var cover: Data?
    var aspect: Double
    var continues: DocumentID?
  }

  init(_ state: WorkState) {
    (document, work, added, blanks) = (state.document, state.work, state.added, state.blanks)
    originals = state.originals.map(\.url.path)
    let now = state.glance
    glance = Glance(
      hasWork: now.hasWork, waiting: now.waiting, heldDetails: now.heldDetails, heldPages: now.heldPages,
      sentAt: now.sentAt, cover: now.cover, aspect: now.aspect, continues: now.continues)
  }

  init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    guard version <= 1 else { throw MarginCore.Problem.savedByNewerVersion }
    document = try values.decode(ContentDigest.self, forKey: .document)
    work = try values.decode(SavedWork.self, forKey: .work)
    added = try values.decode([WorkState.Added].self, forKey: .added)
    originals = try values.decodeIfPresent([String].self, forKey: .originals) ?? []
    blanks = try values.decode(WorkState.Blanks.self, forKey: .blanks)
    glance = try values.decode(Glance.self, forKey: .glance)
  }
}

extension WindowTests {
  private static let black = CGRect(x: 60, y: 100, width: 90, height: 20)

  @MainActor
  private func wholeMessage(_ sitting: Sitting) -> String {
    [sitting.model.message?.title, sitting.model.message?.detail].compactMap { $0 }.joined(separator: " ")
  }

  // MARK: Pages that are known again

  enum Scan: CaseIterable, Sendable {
    /// Full pages of text that were scanned, one like the other from across the room.
    case fullPages
    /// Pages that look nothing like each other. The app of the scanner writes its name under each.
    case signedByTheScanner
    /// A few words on each, such as notes or a line to sign.
    case fewWords
  }

  @Test(
    "second: A page of a scan that is held back isn't sent after another was put in front", arguments: Scan.allCases)
  func secondScans(_ scan: Scan) async throws {
    try await Shelf.work { shelf in
      let pages: [(pdf: Data, page: Int)]
      let line = scan == .signedByTheScanner ? "Scanned with ClearScan" : nil
      switch scan {
      case .fullPages: pages = (0..<4).map { (Papers.report(4), $0) }
      case .fewWords:
        let notes = try pagesSaying([
          "Thank you for coming.", "Diagnosis of Nora Ellis", "Signed on 1 March", "With this letter",
        ])
        pages = (0..<4).map { (notes, $0) }
      case .signedByTheScanner:
        pages = [(Papers.agreement(), 0), (Papers.statement(), 0), (Papers.agreement(), 2), (Papers.form(), 0)]
      }
      let file = try shelf.files.add(try scanned(Array(pages.prefix(3)), line: line), named: "Scan.pdf")
      let likenesses = try ReadFile(file).likenesses()
      print("SECOND \(scan): \(Set(likenesses).count) likenesses of \(likenesses.count) pages")
      let first = shelf.sit()
      first.hand.open(file)
      first.hand.settle(1)
      first.model.holdBack([first.model.packet.pages[1].id])
      #expect(first.quit())
      try scanned([pages[3]] + pages.prefix(3), line: line).write(to: file)

      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.model.message != nil })
      let sent = second.model.packet.pages.compactMap { $0.source?.index }
      let said = self.wholeMessage(second)
      print("SECOND \(scan): sent \(sent), said \(said)")
      #expect(!sent.contains(2) || said.contains("held back"), "The secret one is sent: \(sent). \(said)")
    }
  }

  /// The page before it was dropped, and the secret one was reworded a little.
  @Test("second: A page that is held back and loses its place is said", arguments: [true, false])
  func secondHeldPageLosesItsPlace(isHeld: Bool) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(
        try pagesSaying(["Summary of the case", "Diagnosis of Nora Ellis", "Signatures"]), named: "Case.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.hand.settle(1)
      let secret = first.model.packet.pages[1].id
      if isHeld {
        first.model.holdBack([secret])
      } else {
        first.model.add(.blackout(CGRect(x: 60, y: 690, width: 300, height: 30), text: "Nora Ellis"), to: secret)
      }
      first.drawBox()
      #expect(first.quit())
      try pagesSaying(["Diagnosis of Nora Ellis, reviewed", "Signatures"]).write(to: file)

      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.model.message != nil })
      let sent = second.model.packet.pages.compactMap { $0.source?.index }
      let said = self.wholeMessage(second)
      print("SECOND held \(isHeld): sent \(sent), black \(second.model.heldDetailCount), said \(said)")
      #expect(
        !sent.contains(0) || said.contains("held back") || said.contains("black"),
        "It is sent: \(sent), and all that is said is: \(said)")
    }
  }

  /// The private notes are the last page. Nothing was noted about the pages, as in all work from before.
  @Test("second: The last page that is held back isn't sent because another one was taken out before it")
  func secondLastPage() throws {
    let files = try SampleFiles()
    defer { files.delete() }
    var packet = try ReadFile(files.agreement).packet
    try packet.takeOut([packet.pages[2].id])
    let document = try #require(PDFDocument(url: files.agreement))
    document.removePage(at: 1)
    let new = try ReadFile(try files.add(try #require(document.dataRepresentation()), named: "new.pdf"))
    let old = try ReadFile(files.agreement)
    let fitted = try packet.savedWork.fitted(to: new.packet, insteadOf: old.digest)
    let back = try new.packet(with: fitted.work, added: [], originals: [])
    let sent = back.pages.compactMap { $0.source?.index }
    print("SECOND last page: sent \(sent), left \(fitted.left), doubtful \(fitted.doubtfulHeld)")
    #expect(
      !sent.contains(1) || !fitted.doubtfulHeld.isEmpty || fitted.lostHeld > 0, "the notes are sent, and nobody is told"
    )
  }

  enum InCommon: CaseIterable, Sendable { case emptyPage, scans, shortScans }

  @Test(
    "second: An empty page or a scan doesn't make two documents the same", .disabled("Still open"),
    arguments: InCommon.allCases)
  func secondAnotherDocument(_ what: InCommon) async throws {
    try await Shelf.work { shelf in
      @MainActor func withEmptyPage(_ data: Data) throws -> Data {
        let document = try #require(PDFDocument(data: data))
        document.insert(PDFPage(), at: document.pageCount)
        return try #require(document.dataRepresentation())
      }
      let report = Papers.report(9)
      let (old, new): (Data, Data)
      switch what {
      case .emptyPage: (old, new) = try (withEmptyPage(Papers.statement()), withEmptyPage(Papers.report(3)))
      case .scans: (old, new) = try (scanned([(report, 0), (report, 1)]), scanned([(report, 6), (report, 7)]))
      case .shortScans:
        let letters = try pagesSaying(["Dear Edith, the lease is signed.", "Receipt for 41.75"])
        (old, new) = try (scanned([(letters, 0)]), scanned([(letters, 1)]))
      }
      let file = try shelf.files.add(old, named: "Scan.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.hand.settle(1)
      let box = first.drawBox()
      #expect(first.quit())
      let filed = shelf.files.folder.appending(path: "Lease.pdf")
      try FileManager.default.moveItem(at: file, to: filed)
      try new.write(to: file)

      let second = shelf.sit()
      second.hand.open(file)
      second.hand.settle(0.3)
      let asked = try #require(second.model.question).message()
      print("SECOND \(what): asked \(asked.title) \(asked.action ?? "")")
      #expect(asked.title == "This isn’t the PDF you worked on here.")
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { !second.hand.boxes().isEmpty })
      second.waitUntilKept()
      #expect(second.hand.wait(3) { second.windows.recents.documents.count == 2 }, "the lease isn't listed any more")
      let document = try #require(second.model.saver.document)
      #expect(second.finish { try await second.windows.forget(document) } == nil)
      #expect(second.quit())
      #expect(try shelf.isKept(box), "the work on the lease went with that on the other document")
    }
  }

  // MARK: What belongs together

  @Test(
    "second: A file that is written again each night is listed once, also after the third time", .disabled("Still open")
  )
  func secondListedOnce() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.agreement
      for round in 0..<5 {
        let sitting = shelf.sit()
        print("SECOND round \(round): \(sitting.windows.recents.documents.count) listed")
        #expect(sitting.windows.recents.documents.count == min(round, 1), "round \(round)")
        sitting.hand.open(file)
        if round > 0 {
          #expect(sitting.hand.press("Carry on"))
          #expect(sitting.hand.wait { sitting.hand.boxes().count == round })
        }
        sitting.drawBox(100 + CGFloat(round) * 60)
        sitting.waitUntilKept()
        #expect(sitting.quit())
        try shelf.writeAnew(file)
      }
    }
  }

  /// Nora's form is done and filed away. Olive has the same address, so her form is begun with Nora's answers.
  @Test(
    "second: Forgetting one person's form leaves another one's, which lies elsewhere by now", .disabled("Still open"))
  func secondForgetsAnothersForm() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.form
      let blank = try Data(contentsOf: file)
      let first = shelf.sit()
      first.hand.open(file)
      let noras = first.drawBox()
      #expect(first.quit())
      let filed = shelf.files.folder.appending(path: "Nora.pdf")
      try FileManager.default.moveItem(at: file, to: filed)
      try blank.write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Carry on"))
      #expect(second.hand.wait { second.hand.boxes() == [noras] })
      second.model.change { $0.delete(marks: [noras]) }
      second.drawBox(300)
      second.waitUntilKept()
      print("SECOND forms listed: \(second.windows.recents.documents.count)")
      let document = try #require(second.model.saver.document)
      #expect(second.finish { try await second.windows.forget(document) } == nil)
      #expect(second.quit())
      let third = shelf.sit()
      third.hand.open(filed)
      #expect(third.hand.boxes() == [noras], "Nora's own file has lost its work")
    }
  }

  /// The same while Nora's form is still open in its own window.
  @Test(
    "second: Forgetting one person's form doesn't close and delete another one's that is open", .disabled("Still open"))
  func secondForgetsAnOpenForm() async throws {
    try await Shelf.work { shelf in
      let file = shelf.files.form
      let blank = try Data(contentsOf: file)
      let sitting = shelf.sit()
      sitting.hand.open(file)
      let noras = sitting.drawBox()
      sitting.waitUntilKept()
      try FileManager.default.moveItem(at: file, to: shelf.files.folder.appending(path: "Nora.pdf"))
      try blank.write(to: file)
      sitting.windows.open([file])
      #expect(sitting.hand.wait { sitting.windows.all.last?.model?.question != nil })
      let olives = try #require(sitting.windows.all.last?.model)
      olives.endQuestion(.action)
      #expect(sitting.hand.wait { olives.packet.pages[0].marks.map(\.id) == [noras] })
      #expect(sitting.hand.wait { olives.saver.standing == .kept })
      let document = try #require(olives.saver.document)
      #expect(sitting.finish { try await sitting.windows.forget(document) } == nil)
      print("SECOND open form: \(sitting.hand.controller.model == nil ? "closed" : "still open")")
      #expect(sitting.hand.controller.model != nil, "the window with Nora's form is empty")
      #expect(try shelf.isKept(noras), "and its work is gone")
    }
  }

  enum Replacement: CaseIterable, Sendable { case newVersion, writtenAgain }

  /// A file is replaced while it is open, opens beside the old window, and someone goes on in that one.
  @Test(
    "second: What is done after its work was copied isn't hidden by the copy", .disabled("Still open"),
    arguments: Replacement.allCases)
  func secondGoesOnInTheOldWindow(_ what: Replacement) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Draft.pdf")
      let sitting = shelf.sit()
      sitting.hand.open(file)
      let box = sitting.drawBox()
      sitting.hand.settle(1)
      sitting.waitUntilKept()
      if what == .newVersion {
        try Papers.report(4).write(to: file, options: .atomic)
      } else {
        try shelf.writeAnew(file)
      }
      sitting.windows.open([file])
      #expect(sitting.hand.wait { sitting.windows.all.last?.model?.question != nil })
      let new = try #require(sitting.windows.all.last?.model)
      new.endQuestion(.action)
      #expect(sitting.hand.wait { new.packet.pages[0].marks.map(\.id) == [box] })
      #expect(sitting.hand.wait { new.saver.standing == .kept })
      let later = sitting.drawBox(300)
      #expect(sitting.waitUntilKept())
      #expect(sitting.quit())
      #expect(try shelf.isKept(later))
      let next = shelf.sit()
      next.hand.open(file)
      next.hand.settle(2)
      let listed = next.windows.recents.documents.count
      print(
        "SECOND old window, \(what): question \(next.model.question != nil), boxes \(next.hand.boxes().count), listed \(listed), said \(self.wholeMessage(next))"
      )
      #expect(
        next.model.question != nil || next.hand.boxes().contains(later) || listed == 2,
        "nothing says that there is more")
    }
  }

  /// No page of the one is in the other, so every page is read before the window shows anything.
  @Test("second: A long scan in the place of another one opens in time")
  func secondLongScan() async throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let pages = (0..<40).map { _ in (pdf: Papers.agreement(), page: 0) }
    let file = try files.add(try scanned(pages), named: "Scan.pdf")
    let read = try ReadFile(file)
    let start = ContinuousClock.now
    let isThere = try read.hasPage(in: [])
    let scans = ContinuousClock.now - start
    let text = try ReadFile(try files.add(Papers.report(40), named: "Report.pdf"))
    let next = ContinuousClock.now
    _ = try text.hasPage(in: [])
    print("SECOND 40 pages: scans \(scans), words \(ContinuousClock.now - next)")
    #expect(!isThere)
  }

  @Test("second: What was brought while the store was closed still goes with its document", .disabled("Still open"))
  func secondBroughtInMemory() async throws {
    try await Shelf.work { shelf in
      let zero = shelf.sit()
      zero.hand.open(shelf.files.statement)
      zero.drawBox()
      #expect(zero.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let sitting = shelf.sit()
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let early = sitting.window()
      early.open(file)
      early.model.add(.blackout(Self.black, text: "5550104728"), to: early.model.packet.pages[0].id)
      early.settle(1.5)
      early.close()
      try Papers.report(4).write(to: file)
      sitting.hand.open(file)
      #expect(sitting.hand.press("Bring my marks"))
      #expect(sitting.hand.wait { sitting.model.heldDetailCount == 1 })
      sitting.hand.settle(1)
      keys.agree()
      sitting.keeper.openStore(.explain)
      #expect(sitting.hand.wait { sitting.keeper.lasts })
      sitting.drawBox()
      #expect(sitting.waitUntilKept())
      sitting.hand.settle(1)
      let document = try #require(sitting.model.saver.document)
      #expect(sitting.finish { try await sitting.windows.forget(document) } == nil)
      let left = try sitting.documents.map(\.name)
      #expect(left == ["Statement.pdf"], "\(left)")
    }
  }

  // MARK: Stopped

  enum Leaving: CaseIterable, Sendable { case closing, quitting }

  /// Someone has made a mark, presses *Bring my marks*, and is gone before the marks are there.
  @Test(
    "second: Pressing the button and leaving at once isn't an answer", .disabled("Still open"),
    arguments: Leaving.allCases)
  func secondLeavesAtOnce(_ leaving: Leaving) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(60), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      #expect(first.quit())
      try Papers.report(61).write(to: file)
      let second = shelf.sit()
      second.hand.open(file)
      let own = second.drawBox(300)
      second.waitUntilKept()
      second.model.endQuestion(.action)
      if leaving == .closing {
        second.hand.window.performClose(nil)
        #expect(second.hand.wait { !second.hand.window.isVisible })
      }
      #expect(second.quit())
      let third = shelf.sit()
      third.hand.open(file)
      third.hand.settle(0.5)
      print(
        "SECOND \(leaving): boxes \(third.hand.boxes().count) own \(third.hand.boxes() == [own]) asked \(String(describing: third.model.question?.message().title))"
      )
      #expect(
        third.model.question != nil || third.model.heldDetailCount == 1,
        "the earlier work is never mentioned again")
    }
  }

  @Test(
    "second: Stopped at any moment of bringing marks, the earlier work is offered or there", .disabled("Still open"),
    arguments: [false, true])
  func secondStoppedAnywhere(hasOwn: Bool) async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      first.model.insert([shelf.files.form], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      first.model.holdBack([first.model.packet.pages[1].id])
      #expect(first.quit())
      try Papers.report(4).write(to: file)

      let moments = shelf.moments()
      let second = shelf.sit()
      second.hand.open(file)
      if hasOwn {
        second.drawBox(300)
        second.waitUntilKept()
      }
      moments.watch(true)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.model.heldDetailCount == 1 })
      #expect(second.waitUntilKept())
      second.hand.settle(0.5)
      moments.watch(false)
      var silent: [Int] = []
      var halves: [Int] = []
      for (number, moment) in moments.all.enumerated() {
        let found = try shelf.found(for: file, at: moment)
        let hasBlack = found.shown.contains(where: \.isBlackout)
        if !hasBlack, !found.asked.contains(where: { $0.heldDetails == 1 }) { silent.append(number) }
        // The page and the black on the other one.
        if hasBlack, found.held != 2 { halves.append(number) }
      }
      print("SECOND stopped, own \(hasOwn): \(moments.all.count) moments, silent \(silent), halves \(halves)")
      #expect(silent.isEmpty && halves.isEmpty && !moments.all.isEmpty)
    }
  }

  @Test("second: Stopped at any moment of forgetting, all of a document is there or none", .disabled("Still open"))
  func secondForgettingStopped() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      first.model.insert([shelf.files.form], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 4 })
      #expect(first.quit())
      try Papers.report(4).write(to: file)
      let moments = shelf.moments()
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.hand.press("Bring my marks"))
      #expect(second.hand.wait { second.model.heldDetailCount == 1 })
      #expect(second.waitUntilKept())
      second.hand.settle(0.5)
      moments.watch(true)
      let document = try #require(second.model.saver.document)
      #expect(second.finish { try await second.windows.forget(document) } == nil)
      moments.watch(false)
      let counts = try moments.all.map { try shelf.found(for: file, at: $0).documents }
      print("SECOND forgetting: \(counts)")
      #expect(!counts.isEmpty && counts.allSatisfy { $0 == 2 || $0 == 0 })
    }
  }

  // MARK: The message about older work

  @Test("second: That work may be older is said again as long as nothing was changed in it", .disabled("Still open"))
  func secondMayBeOlderAgain() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.drawBox()
      first.hand.settle(1)
      first.waitUntilKept()
      let document = try #require(first.model.saver.document)
      let record = shelf.place.folder.appending(path: "records/\(document.description)")
      let old = try Data(contentsOf: record)
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      #expect(first.quit())
      try old.write(to: record)
      try FileManager.default.removeItem(at: shelf.place.folder.appending(path: "index"))
      for time in 1...2 {
        let sitting = shelf.sit()
        sitting.hand.open(shelf.files.agreement)
        let said = self.wholeMessage(sitting)
        print("SECOND older, time \(time): \(said)")
        #expect(said.hasPrefix("This may be an older state of your work."), "time \(time)")
        // It is only looked at.
        sitting.hand.settle(2)
        #expect(sitting.quit())
      }
    }
  }

  // MARK: A copy that is on its way

  /// Someone saves one page as a PDF while macOS still asks about the key. Then the earlier work comes back.
  @Test("second: A copy of one page doesn't become one of all pages")
  func secondOnePageOnly() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      #expect(first.quit())
      let keys = LateKeys(shelf.place.keys)
      shelf.place.keys = keys
      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      second.model.send(aim: .save, only: [second.model.packet.pages[1].id])
      #expect(second.hand.wait(30) { second.model.copyToSend != nil })
      #expect(second.model.copyToSend?.pages.count == 1)
      // The save panel is open by now, and lies over the slip.
      keys.agree()
      second.keeper.openStore(.explain)
      #expect(second.hand.wait { second.model.heldDetailCount == 1 })
      second.hand.wait(40) { second.model.copyToSend != nil }
      let file = shelf.files.folder.appending(path: "Rental agreement, page 2.pdf")
      second.model.save(to: file)
      let pages = PDFDocument(url: file)?.pageCount ?? 0
      print("SECOND one page: \(pages) saved")
      #expect(pages <= 1, "page 2 was chosen, and \(pages) pages were saved")
    }
  }

  // MARK: Before and after these changes

  @Test("second: Work as the app wrote it before opens whole, and it can read what is written now")
  func secondBeforeAndAfter() async throws {
    try await Shelf.work { shelf in
      let file = try shelf.files.add(Papers.report(3), named: "Report.pdf")
      let photo = try shelf.files.add(try #require(Papers.photo()), named: "Photo.jpg")
      let first = shelf.sit()
      first.hand.open(file)
      first.model.insert([photo, shelf.files.form], at: 3)
      #expect(first.hand.wait { first.model.packet.pages.count == 5 })
      first.model.add(.blackout(Self.black, text: "5550104728"), to: first.model.packet.pages[0].id)
      first.model.holdBack([first.model.packet.pages[1].id])
      #expect(first.quit())
      // Written again as it was before.
      try shelf.inStore { store in
        let document = try #require(try await store.documents().first)
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        let now = try await store.glance(at: document.id, as: WorkState.self)
        let work = try await store.resume(document.id, in: opened, as: EarlierState.self)
        work.update(EarlierState(now))
        try await work.close()
      }
      let second = shelf.sit()
      second.hand.open(file)
      #expect(second.model.heldDetailCount == 1 && second.model.heldPageCount == 1)
      #expect(second.model.packet.pages.count == 4 && second.said.isEmpty && second.model.question == nil)
      #expect(second.model.packet.isOriginal(photo) && second.model.packet.isOriginal(shelf.files.form))
      second.hand.choose("Undo")
      second.model.undo()
      #expect(second.model.heldDetailCount == 1 && second.model.heldPageCount == 1, "nothing is undone by that")
      second.hand.settle(1.5)
      #expect(second.quit())

      // And now the earlier app looks at what this one has written.
      let earlier = try shelf.inStore { store -> EarlierState in
        let document = try #require(try await store.documents().first)
        return try await store.glance(at: document.id, as: EarlierState.self)
      }
      #expect(earlier.glance.heldDetails == 1 && earlier.glance.heldPages == 1 && earlier.added.count == 2)
      print("SECOND earlier app knows of \(earlier.originals.count) files")

      // Nothing was noted about the pages, so each of the two that matter is named after a change.
      try shelf.inStore { store in
        let document = try #require(try await store.documents().first)
        let opened = try OpenedFile(url: file, contents: Data(contentsOf: file))
        let now = try await store.glance(at: document.id, as: WorkState.self)
        let work = try await store.resume(document.id, in: opened, as: EarlierState.self)
        work.update(EarlierState(now))
        try await work.close()
      }
      try Papers.report(4).write(to: file)
      let third = shelf.sit()
      third.hand.open(file)
      third.hand.settle(0.3)
      #expect(third.model.question != nil && third.hand.press("Bring my marks"))
      #expect(third.hand.wait { third.model.message != nil })
      let said = self.wholeMessage(third)
      print("SECOND from before: \(said)")
      #expect(said.contains("page 1") && said.contains("age 2 is held back"), "\(said)")
      #expect(third.model.heldDetailCount == 1 && third.model.heldPageCount == 1)
    }
  }
}
