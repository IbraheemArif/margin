import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Where each page and each mark is, how many pages there are, and which ones have changed: all of that is kept, and has
/// to be what one would find by going through all pages.
struct PageListTests {
  let folder: TemporaryFolder
  let original: Packet

  init() throws {
    folder = try TemporaryFolder()
    original = Packet(try folder.open(RawPDF.pages(["A", "B", "C", "D", "E"]).data))
  }

  /// What a page looks like with everything on it, for telling whether it is another one.
  private struct Seen: Equatable {
    let look: Page.Look
    let marks, cutOff: [Mark]
    let number, watermark: Mark?

    init(_ page: Page) {
      (look, marks, cutOff) = (page.look, page.marks, page.cutOff)
      (number, watermark) = (page.number, page.watermark)
    }
  }

  /// Compares what a packet knows with a fresh count, and what it says has changed with how it was before.
  private func check(_ packet: inout Packet, since before: Packet, _ what: String) {
    let every = packet.everyPage
    let sent = every.filter(\.isSent)
    #expect(packet.pages.map(\.id) == sent.map(\.id), "\(what)")
    #expect(packet.pages.map(\.marks) == sent.map(\.marks) && packet.pages.map(\.look) == sent.map(\.look), "\(what)")
    #expect(packet.pageCount == every.count { !$0.isGone }, "\(what)")
    #expect(packet.heldPageCount == every.count { $0.isHeld && !$0.isGone }, "\(what)")
    #expect(packet.heldPages.map(\.id) == every.filter { $0.isHeld && !$0.isGone }.map(\.id), "\(what)")
    #expect(packet.pagesWithBlind.map(\.id) == every.filter { !$0.isGone && $0.hasBlind }.map(\.id), "\(what)")
    for (place, page) in every.enumerated() {
      #expect(packet.place(of: page.id) == place, "\(what)")
      #expect(packet.index(of: page.id) == sent.firstIndex { $0.id == page.id }, "\(what)")
      #expect(packet.page(page.id)?.id == (page.isSent ? page.id : nil), "\(what)")
      let held = page.isHeld ? [page.id] : page.marks.filter(\.isBlackout).map(\.id)
      #expect(packet.heldBack(on: page.id) == (page.isGone ? [] : held), "\(what)")
      for mark in page.everyMark {
        #expect(packet.page(with: mark.id)?.id == sent.first { $0[mark.id] != nil }?.id, "\(what)")
        #expect(packet.keeps(mark.id) == !page.isGone, "\(what)")
      }
    }
    // Every mark that was there before and isn't now is found nowhere.
    let there = Set(every.flatMap(\.everyMark).map(\.id))
    for mark in before.everyPage.flatMap(\.everyMark) where !there.contains(mark.id) {
      #expect(!packet.keeps(mark.id) && packet.page(with: mark.id) == nil, "\(what)")
    }
    // The numbers are the ones that all pages get from the beginning.
    var made: [Page.ID: PageLabels.Made] = [:]
    let labels = packet.shownLabels.onPages(sent, among: every.filter { !$0.isGone }, made: &made)
    for page in packet.pages {
      #expect(page.number == labels[page.id]?.number && page.watermark == labels[page.id]?.watermark, "\(what)")
    }
    // Everything that is different was said, and what wasn't said is as it was.
    let changes = packet.takeChanges()
    let (old, new) = (before.pages, packet.pages)
    if old.map(\.id) != new.map(\.id) || before.heldPages.map(\.id) != packet.heldPages.map(\.id) {
      #expect(changes.isOtherOrder, "\(what)")
    }
    let known = Dictionary(uniqueKeysWithValues: old.map { ($0.id, Seen($0)) })
    for page in new where known[page.id] != Seen(page) { #expect(changes.pages.contains(page.id), "\(what)") }
    for page in Set(known.keys).subtracting(new.map(\.id)) { #expect(changes.pages.contains(page), "\(what)") }
    #expect(packet.takeChanges().isEmpty)
  }

  private func change(
    _ packet: inout Packet, _ random: inout SeededRandom, _ other: SourceFile, _ gesture: Packet.Gesture?
  ) throws -> String {
    func chance(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    let some = packet.pages.filter { _ in Bool.random(using: &random) }.map(\.id)
    guard let page = packet.pages.randomElement(using: &random) else { return "nothing" }
    let mark = page.marks.randomElement(using: &random)
    let area = CGRect(x: chance(1...500), y: chance(1...600), width: chance(10...90), height: chance(10...90))
    switch chance(0...21) {
    case 0, 1, 2:
      try packet.add(chance(0...1) == 0 ? .box(area) : .blackout(area), to: page.id, during: gesture)
      return "add"
    case 3:
      if let mark { try packet.move(mark: mark.id, by: CGSize(width: 9, height: 4), during: gesture) }
      return "move"
    case 4:
      if let mark, let target = packet.pages.randomElement(using: &random) {
        try packet.move(
          marks: [mark.id], by: CGSize(width: 4, height: 4), to: target.id, during: gesture ?? Packet.Gesture())
      }
      return "move to another page"
    case 5:
      packet.delete(marks: page.marks.filter { _ in Bool.random(using: &random) }.map(\.id), during: gesture)
      return "delete marks"
    case 6:
      // More than a few on one page, so that they are done in one go.
      for _ in 0..<20 { try packet.add(.box(area), to: page.id, during: gesture) }
      return "add many"
    case 7:
      packet.delete(marks: packet.pages.flatMap(\.marks).map(\.id))
      return "delete all marks"
    case 8: try packet.takeOut(some)
    case 9: if let held = packet.heldBack.randomElement(using: &random) { packet.putBack(held.id) }
    case 10:
      if let held = packet.heldPages.randomElement(using: &random) {
        packet.putBack(held.id, at: chance(0...packet.pages.count))
      }
    case 11: packet.move(some, to: chance(0...packet.pages.count))
    case 12: packet.turn(some)
    case 13: try packet.crop([page.id: CGRect(x: 40, y: 40, width: 400, height: 500)])
    case 14: packet.uncrop(packet.pages.map(\.id))
    case 15: try packet.insert(other, at: chance(0...packet.pages.count), during: gesture)
    case 16: try packet.insert(.blank(CGSize(width: 300, height: 400)), at: chance(0...packet.pages.count))
    case 17: try packet.delete(pages: [page.id] + packet.heldPages.map(\.id))
    case 18:
      var labels = PageLabels()
      labels.numbers = chance(0...2) == 0 ? nil : PageNumbers(pages: LabelPages(countsLeftOut: chance(0...1) == 0))
      labels.watermark = chance(0...1) == 0 ? nil : Watermark(words: "Draft")
      packet.setLabels(labels, named: "Number")
      return "labels"
    case 19:
      packet.trial = chance(0...1) == 0 ? nil : PageLabels(numbers: PageNumbers(words: "Page {n}"))
      return "trial"
    case 20 where chance(0...3) == 0: packet.revert(to: original)
    case 21:
      learnSome(&packet, &random)
      return "learn"
    default: return "nothing"
    }
    return "pages"
  }

  /// Learns what is under some of the black, also under some that is known already, and holds it against going through all
  /// marks of all pages.
  private func learnSome(_ packet: inout Packet, _ random: inout SeededRandom) {
    let black = packet.everyPage.flatMap(\.everyMark).filter(\.isBlackout)
    var texts: [Mark.ID: String] = [:]
    for mark in black where Bool.random(using: &random) {
      texts[mark.id] = ["Nora Ellis", "", String(repeating: "x", count: Limits.coveredTextLength + 1)]
        .randomElement(using: &random)
    }
    let wanted = packet.everyPage.map { page in
      page.everyMark.map { mark in
        guard var cover = mark.blackout, cover.text == nil, let text = texts[mark.id],
          text.utf8.count <= Limits.coveredTextLength
        else { return mark }
        cover.text = text
        var mark = mark
        mark.kind = .blackout(cover)
        return mark
      }
    }
    let (undo, redo) = (packet.canUndo, packet.canRedo)
    packet.learn(texts)
    #expect(packet.everyPage.map(\.everyMark) == wanted && packet.canUndo == undo && packet.canRedo == redo)
  }

  @Test(arguments: 1...12) func whatIsKnownIsWhatAFreshCountSays(_ seed: UInt64) throws {
    var random = SeededRandom(seed: seed)
    var packet = original
    var gesture: Packet.Gesture?
    for step in 0..<150 {
      let other = try folder.open(RawPDF.pages(["X", "Y"]).data, as: "other.pdf")
      let before = packet
      var what = "refused"
      do { what = try change(&packet, &random, other, gesture) } catch is Problem {}
      check(&packet, since: before, "\(seed), \(step): \(what)")
      if Int.random(in: 0..<4, using: &random) == 0 { gesture = Bool.random(using: &random) ? Packet.Gesture() : nil }
      if let gesture, Int.random(in: 0..<12, using: &random) == 0 {
        let before = packet
        packet.cancel(gesture)
        check(&packet, since: before, "\(seed), \(step): called off")
      }
      guard Int.random(in: 0..<5, using: &random) == 0 else { continue }
      let count = Int.random(in: 1...6, using: &random)
      for way in [true, false] {
        for _ in 0..<count {
          let before = packet
          _ = way ? packet.undo() : packet.redo()
          check(&packet, since: before, "\(seed), \(step): \(way ? "undone" : "done again")")
        }
      }
      // What is kept and brought back knows the same of itself, and so does a document that is joined from it.
      let files = packet.sources
      var back = try Packet(
        restoring: packet.savedWork, files: files,
        pictures: Dictionary(uniqueKeysWithValues: packet.pictures.map { ($0.digest, $0.data) }))
      let same = back
      check(&back, since: same, "\(seed), \(step): brought back")
      var joined = packet.joined(with: Packet(other).pages)
      let alike = joined
      check(&joined, since: alike, "\(seed), \(step): joined")
    }
    while packet.canUndo {
      let before = packet
      packet.undo()
      check(&packet, since: before, "\(seed), at the end")
    }
  }

  @Test func aMarkIsOnOnePageAlsoIfThatIsLeftOut() throws {
    var packet = original
    let mark = Mark.box(CGRect(x: 10, y: 10, width: 50, height: 50))
    let (first, second) = (packet.pages[0].id, packet.pages[1].id)
    try packet.add(mark, to: first)
    try packet.takeOut(first)
    #expect(throws: Problem.unusableMark) { try packet.add(mark, to: second) }
    // Work with one mark on two pages couldn't be brought back.
    _ = try Packet(restoring: packet.savedWork, files: packet.sources)
  }

  @Test func oneMarkIsLookedForOnOnePageHoweverManyThereAre() throws {
    var packet = Packet(try folder.open(RawPDF.pages(Array(repeating: "X", count: 400)).data, as: "long.pdf"))
    let page = packet.pages[399].id
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 50, height: 50))
    let start = packet.looks
    try packet.add(mark, to: page)
    let gesture = Packet.Gesture()
    for step in 1...50 { try packet.move(mark: mark.id, by: CGSize(width: step, height: 0), during: gesture) }
    packet.undo()
    packet.redo()
    #expect(packet.looks - start == 53, "\(packet.looks - start)")
    // Three black areas on each page in one step, and each of them touches only its own.
    let before = packet.looks
    let covering = Packet.Gesture()
    for page in packet.pages {
      for place in 0..<3 {
        try packet.add(
          .blackout(CGRect(x: 10, y: 10 + place * 30, width: 60, height: 20)), to: page.id, during: covering)
      }
    }
    #expect(packet.looks - before == 1_200)
    packet.undo()
    #expect(packet.looks - before == 1_600, "each page once, with all three")
  }

  @Test func allMarksOfAPageGoAndComeBackInTheirOrder() throws {
    var packet = original
    let page = packet.pages[0].id
    for number in 0..<60 { try packet.add(.box(CGRect(x: number, y: 10, width: 20, height: 20)), to: page) }
    let all = packet.pages[0].marks
    // Some of them, and in another order than they lie in.
    packet.delete(marks: all.enumerated().filter { $0.offset % 3 == 0 }.map(\.element.id).reversed())
    #expect(packet.pages[0].marks == all.enumerated().filter { $0.offset % 3 != 0 }.map(\.element))
    packet.undo()
    #expect(packet.pages[0].marks == all)
    packet.delete(marks: all.map(\.id))
    #expect(packet.pages[0].marks.isEmpty)
    packet.undo()
    #expect(packet.pages[0].marks == all)
    packet.redo()
    #expect(packet.pages[0].marks.isEmpty)
  }
}
