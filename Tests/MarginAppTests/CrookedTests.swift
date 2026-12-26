import AppKit
import DeskKit
import Foundation
import MarginCore
import MarginUI
import TestSupport
import Testing
import os

@testable import MarginApp

// Scans that are crooked: their note stays in view with them, and what is said about the others is true.

extension WindowTests {
  @Test(
    "The note of a crooked page is in view as long as its upper half is, at any size, and isn't counted as above or below",
    arguments: [
      CGSize(width: 1_280, height: 700), CGSize(width: 900, height: 600), CGSize(width: 1_800, height: 1_050),
    ]
  )
  func crookedNoteStaysInView(window: CGSize) async throws {
    try await Desk.report(4) { desk in
      let (hand, model) = (desk.hand, desk.model)
      hand.window.setContentSize(window)
      for page in desk.pages { model.texts.read(page) }
      try #require(hand.wait(30) { desk.pages.allSatisfy(model.texts.isRead) })
      // The second one, because the first begins beside the head of the margin.
      let page = desk.pages[1]
      model.crooked[page.id] = page.look
      hand.settle(0.6)
      let words = Words.current
      let counts = [
        words.margin.above(1), words.margin.below(1),
        words.pages.isCrookedInShort + ", " + words.margin.further("page 2"),
      ]
      var looks = 0
      for zoom in [0.25, 0.5, 1, 3, 8] {
        desk.desk.setZoom(zoom)
        hand.settle(0.3)
        for down in stride(from: 0.0, through: 0.48, by: 0.24) {
          for under in [30.0, 200] {
            desk.scroll(1, down * page.size.height, to: hand.onPage(0, 0, 0).y + desk.desk.place.scroll + under)
            hand.settle(0.15)
            // Beside the end of the document the page can't come up there, and another one is looked at.
            let middle = hand.onPage(1, 0, page.size.height / 2).y
            let top = hand.onPage(0, 0, 0).y + desk.desk.place.scroll + desk.desk.place.paperTop
            guard model.currentPage == page.id, middle > top else { continue }
            looks += 1
            let place = "at \(zoom), \(down) of the page, \(under) under the bar"
            let margin = desk.desk.margin
            let head = MarginColumn.highest(
              under: margin.head, width: desk.desk.place.marginWidth, textScale: margin.textScale)
            guard let button = hand.frame(of: words.pages.straighten) else {
              Issue.record("nothing to press \(place)")
              continue
            }
            // A small button answers two points around itself.
            #expect(button.minY >= top + head - 2, "under the head \(place)")
            #expect(button.maxY <= window.height - Measure.marginFoot, "under the foot \(place)")
            for count in counts { #expect(hand.frame(of: count) == nil, "\(count) \(place)") }
          }
        }
      }
      #expect(looks >= 18, "\(looks)")
    }
  }

  @Test(
    "That others are crooked is said without a number while nobody has read them all, and all of them are laid straight"
  )
  func allCrookedPages() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "crooked-\(UUID().uuidString).pdf")
      let leans: [CGFloat] = [1.5, -1, 0, 0, 0, 0, 2, 0, -1.5]
      let pages = leans.indices.map { page in
        (1...5).map { "Line \($0) of letter \(page) that somebody laid down in a hurry" }
      }
      try Scans.file(pages, leaning: leans).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      model.texts.read(model.packet.pages[1])
      #expect(hand.wait(30) { model.crookedFacts.count == 2 })
      try #require(!model.texts.isRead(model.packet.pages[8]), "nobody was there")
      model.straighten([model.packet.pages[0].id])
      #expect(hand.wait(30) { model.packet.pages[0].hasOriginal && model.isSaid("straightened") })
      #expect(model.message?.detail == "Other pages are crooked too.")
      model.messages.endShown(.action)
      #expect(hand.wait(60) { model.message?.title == "3 pages are straight now." }, "\(model.message as Any)")
      let straight = [true, true, false, false, false, false, true, false, true]
      #expect(model.packet.pages.map(\.hasOriginal) == straight)
      hand.command("z")
      #expect(model.packet.pages.map(\.hasOriginal) == [true] + Array(repeating: false, count: 8), "one step")
    }
  }
}

/// A scan whose pages lean as it is told, without anything being drawn or recognized.
private struct Leaning: PageReading {
  /// What was asked of it.
  final class Log: Sendable {
    struct State {
      var read: Set<Int> = []
      var isBusy = 0
      var mostAtOnce = 0
    }
    let state = OSAllocatedUnfairLock(initialState: State())
    var read: Set<Int> { state.withLock(\.read) }
  }

  let log = Log()
  /// By the number of the page. Nil if nothing on it says how it lies.
  let degrees: @Sendable (Int) -> Double?
  var isPrint: @Sendable (Int) -> Bool = { _ in false }
  var cantBeDrawn: Set<Int> = []
  var pace = Duration.zero

  var canStraighten: Bool { true }
  func isScan(_ page: Page) -> Bool { page.source.map { !isPrint($0.index) } ?? true }
  func lean(of page: Page) -> Double? {
    guard isScan(page) else { return nil }
    return page.source.map { degrees($0.index).map { $0 * .pi / 180 } } ?? 0
  }

  func words(on page: Page) async throws -> [PageWord] {
    if let index = page.source?.index { log.state.withLock { _ = $0.read.insert(index) } }
    return [PageWord("Word", in: CGRect(x: 72, y: 600, width: 40, height: 12), line: 0)]
  }

  func straightened(_ page: Page) async throws -> StraightPage? {
    guard isScan(page) else { return nil }
    guard let lean = lean(of: page) else { throw NotStraightened.noLines }
    if lean == 0 { return nil }
    log.state.withLock {
      $0.isBusy += 1
      $0.mostAtOnce = max($0.mostAtOnce, $0.isBusy)
    }
    defer { log.state.withLock { $0.isBusy -= 1 } }
    if pace > .zero { try await Task.sleep(for: pace) }
    if let index = page.source?.index, cantBeDrawn.contains(index) { throw PageNotRead() }
    let context = CGContext(
      data: nil, width: 61, height: 79, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.none.rawValue)
    guard let picture = context?.makeImage() else { throw NotStraightened.notDrawn }
    return StraightPage(picture: try PagePicture(picture), size: page.size, move: { $0 })
  }

  func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
  func name(for text: String) -> String { text }
}

extension WindowTests {
  /// Works at a document of so many pages with this reader, once what is near the view was read.
  private func atPages(
    _ count: Int, _ reader: Leaning, _ work: @escaping @MainActor (Hand) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      let files = try SampleFiles()
      defer { files.delete() }
      var engines = Engines.samples()
      engines.pages = reader
      let hand = Hand(engines: engines)
      defer { hand.close() }
      try #require(hand.open(files.add(StrangeFiles.rawPages(count).data, named: "Scan.pdf")))
      try #require(hand.wait(30) { hand.model.texts.isRead(hand.model.packet.pages[0]) })
      hand.settle(0.3)
      try work(hand)
    }
  }

  @Test(
    "Of a thousand pages all that are crooked are laid straight, one after another, and the window answers meanwhile")
  func thousandCrookedPages() async throws {
    let reader = Leaning(degrees: { $0 % 10 == 0 ? 2 : 0.1 }, isPrint: { $0 % 7 == 3 }, cantBeDrawn: [510])
    try await atPages(1_000, reader) { hand in
      let model = hand.model
      let crooked = (0..<1_000).filter { $0 % 10 == 0 && $0 % 7 != 3 }
      // Nothing is said of others as long as nobody knows of one.
      model.texts.read(model.packet.pages[20])
      let isRead = hand.wait { model.crookedFacts.count == 2 }
      #expect(isRead)
      model.straighten([model.packet.pages[0].id])
      #expect(hand.wait(20) { model.message?.detail == "Other pages are crooked too." }, "\(model.message as Any)")
      var said: Set<String> = []
      let whole = Stress.measure(
        hand, most: 240, { model.messages.endShown(.action) },
        until: {
          if model.message?.kind == .lasting, let title = model.message?.title { said.insert(title) }
          return model.message?.kind == .problem
        })
      print(
        "DBG a thousand pages: \(Stress.ms(whole.time)), held at most \(Stress.ms(whole.held)), worked \(Stress.ms(whole.worked))"
      )
      #expect(whole.held < Pace.limit(.milliseconds(400)) / .milliseconds(1), "\(whole.held), worked \(whole.worked)")
      #expect(model.message?.title == "Page 511 couldn’t be straightened.")
      #expect(
        model.message?.detail == "macOS couldn’t draw it. \(crooked.count - 2) pages are straight now.",
        "\(model.message as Any)")
      // It only says how far it is among all pages.
      #expect(
        !said.isEmpty && said.allSatisfy { $0.hasPrefix("Looking for crooked pages, ") && $0.hasSuffix(" of 1000") })
      let straight = model.packet.pages.indices.filter { model.packet.pages[$0].hasOriginal }
      #expect(straight == crooked.filter { $0 != 510 })
      #expect(reader.log.state.withLock(\.mostAtOnce) == 1)
      #expect(!reader.log.read.contains { $0 > 100 && $0 % 7 == 3 }, "what isn't a scan isn't read")
      model.unsay("straightened")
      hand.command("z")
      #expect(model.packet.pages.indices.filter { model.packet.pages[$0].hasOriginal } == [0], "one step")
    }
  }

  @Test(
    "A number is said once every page that could be crooked was looked at, and a page that is left as it is stays so")
  func numberOfCrookedPages() async throws {
    let reader = Leaning(degrees: { $0 < 4 ? -2 : 0 }, isPrint: { $0 >= 5 })
    try await atPages(30, reader) { hand in
      let model = hand.model
      let pages = model.packet.pages
      for page in pages.prefix(5) { model.texts.read(page) }
      #expect(hand.wait { model.crookedFacts.count == 4 })
      model.leaveCrooked(pages[3].id)
      // Its words are forgotten and read again, and it isn't said a second time.
      model.noteLean(of: pages[3].id)
      #expect(model.crookedFacts.count == 3)
      model.straighten([pages[0].id])
      #expect(hand.wait { model.message?.detail == "2 more pages are crooked." }, "\(model.message as Any)")
      model.messages.endShown(.action)
      #expect(hand.wait { model.message?.title == "2 pages are straight now." }, "\(model.message as Any)")
      #expect(model.packet.pages.prefix(5).map(\.hasOriginal) == [true, true, true, false, false])
      // Somebody who chooses it means it.
      model.straighten([pages[3].id])
      #expect(hand.wait { model.packet.pages[3].hasOriginal })
      hand.settle(0.3)
      model.straightenAll()
      let isNone = hand.wait { model.message?.title == "Nothing else is crooked." }
      #expect(isNone && model.message?.detail == nil, "\(model.message as Any)")
    }
  }

  @Test("A page with too few lines to tell isn't called straight and is no problem, and closing the message ends it")
  func unclearPagesAndCallingOff() async throws {
    let reader = Leaning(degrees: { $0 == 20 ? nil : $0 % 2 == 0 ? 2 : 0 }, pace: .milliseconds(60))
    try await atPages(40, reader) { hand in
      let model = hand.model
      model.straighten([model.packet.pages[0].id])
      #expect(hand.wait { model.isSaid("straightened") && model.message?.action != nil })
      model.messages.endShown(.action)
      #expect(hand.wait { model.packet.pages[4].hasOriginal && model.message?.kind == .lasting })
      model.messages.endShown(nil)
      hand.settle(0.5)
      let count = model.packet.pages.count(where: \.hasOriginal)
      #expect(model.message?.title == "Stopped. \(count - 1) pages are straight now." && model.message?.kind == .notice)
      #expect(!model.packet.pages[36].hasOriginal && model.packet.pages[2].hasOriginal)
      model.straightenAll()
      // Nobody asked for the one with too few lines, so what was done comes first.
      let isDone = hand.wait(20) { model.message?.title.hasSuffix("pages are straight now.") == true }
      #expect(isDone, "\(model.message as Any)")
      #expect(model.message?.kind == .notice && model.message?.detail == "Page 21 has too few lines to tell.")
      #expect(model.packet.pages[36].hasOriginal && !model.packet.pages[20].hasOriginal)
      model.unsay("straightened")
      model.straightenAll()
      let isNone = hand.wait(20) { model.message?.title == "No other crooked pages were found." }
      #expect(isNone, "\(model.message as Any)")
      #expect(model.message?.kind == .notice && model.message?.detail == "Page 21 has too few lines to tell.")
      // Whoever chooses it hears why nothing happens.
      model.unsay("straightened")
      model.straighten([model.packet.pages[20].id])
      let isProblem = hand.wait(20) { model.message?.kind == .problem }
      #expect(isProblem && model.message?.title == "Page 21 couldn’t be straightened.", "\(model.message as Any)")
      #expect(model.message?.detail?.hasPrefix("There aren’t enough lines of text on it") == true)
    }
  }

  @Test(
    "Several pages with too few lines are named, many are counted, and one that couldn't be drawn is still a problem")
  func manyUnclearPages() async throws {
    for (unclear, detail) in [
      ([4, 9], "Pages 5 and 10 have too few lines to tell."), ([4, 6, 8, 10], "4 pages have too few lines to tell."),
    ] {
      try await atPages(12, Leaning(degrees: { unclear.contains($0) ? nil : $0 == 0 ? 2 : 0 })) { hand in
        let model = hand.model
        model.straightenAll()
        let isDone = hand.wait(20) { model.message?.kind == .notice }
        #expect(isDone && model.message?.title == "The page is straight now.", "\(model.message as Any)")
        #expect(model.message?.detail == detail)
      }
    }
    let reader = Leaning(degrees: { $0 == 4 ? nil : 2 }, cantBeDrawn: [7])
    try await atPages(12, reader) { hand in
      let model = hand.model
      model.straightenAll()
      let isProblem = hand.wait(20) { model.message?.kind == .problem }
      #expect(isProblem && model.message?.title == "Pages 5 and 8 couldn’t be straightened.", "\(model.message as Any)")
      #expect(model.message?.detail?.hasSuffix("10 pages are straight now.") == true)
    }
  }
}
