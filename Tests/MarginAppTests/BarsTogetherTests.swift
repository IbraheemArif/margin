import CoreGraphics
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// Several bars over one word hide it together. What the app knows about that has to go on being right when one of them is
/// moved, taken away or brought back: a name that is still hidden is looked for, and one that can be read again isn't.
@MainActor
@Suite("Bars together", .serialized)
struct BarsTogetherTests {
  private static let name = "moreno sousa"

  /// Bars over the name on page 1, each a part of its height, as somebody draws them with an area in hand.
  private func desk(_ parts: [ClosedRange<CGFloat>], reader: (any PageReading)? = nil) async throws -> (
    CoverDesk, CGRect
  ) {
    let desk = try CoverDesk(
      CoverDesk.pdf([[("Signed: \(Self.name)", 72, 700)], [("The flat is let to \(Self.name) in spring", 72, 700)]]),
      reader: reader)
    let name = try await desk.words().filter { $0.text != "Signed:" }.reduce(CGRect.null) { $0.union($1.area) }
    for part in parts { try await draw(Self.bar(part, over: name), on: desk) }
    return (desk, name)
  }

  private nonisolated static func bar(_ part: ClosedRange<CGFloat>, over name: CGRect) -> CGRect {
    CGRect(
      x: name.minX - 2, y: name.minY + name.height * part.lowerBound, width: name.width + 4,
      height: name.height * (part.upperBound - part.lowerBound))
  }

  private func draw(_ area: CGRect, on desk: CoverDesk, page index: Int = 0) async throws {
    let words = desk.model.texts.words(on: desk.page(index))
    let text = WordRange.text(under: area, with: desk.page(index).blackoutAreas, in: words)
    desk.model.blackOut([Cover(area: area, text: words.isEmpty ? nil : text)], on: desk.page(index).id)
    try await desk.settle()
  }

  /// What the app knows, and what somebody would say who looked under the same black for the first time.
  private func isRight(_ desk: CoverDesk) async throws -> Bool {
    var packet = desk.model.packet
    for var mark in packet.pages[0].marks where mark.isBlackout {
      mark.kind = .blackout(Blackout(try #require(mark.blackout).area))
      try packet.replace(mark)
    }
    func words(_ packet: Packet) async throws -> Set<String> {
      Set(try await PDFKitReader().hidden(in: packet, leaving: []).texts.flatMap { HeldText.words(of: $0.text) })
    }
    return try await words(desk.model.packet) == words(packet)
  }

  private func isTold(_ desk: CoverDesk) async throws -> Bool { try await desk.question()?.contains(Self.name) == true }

  private func check(_ desk: CoverDesk, isTold expected: Bool, _ when: String) async throws {
    let (isRight, isTold) = (try await isRight(desk), try await isTold(desk))
    #expect(isRight && isTold == expected, "\(when): \(desk.black) under \(desk.page(0).blackoutAreas)")
  }

  @Test("A name goes on being told as long as what is left of the bars hides it, and no longer")
  func takenAway() async throws {
    let (desk, _) = try await desk([0...0.2, 0.2...0.4, 0.4...0.6, 0.6...0.8, 0.8...1])
    try await check(desk, isTold: true, "five bars")
    // From the last one on down to one. Two of them hide less than half of it. A copy isn't stopped either because a bar
    // says something that it no longer hides.
    for left in [4, 3, 2, 1] {
      let last = try #require(desk.page(0).marks.last { $0.isBlackout })
      desk.model.delete([last.id])
      try await check(desk, isTold: left > 2, "\(left) bars left")
    }
    for left in 2...5 {
      desk.model.undo()
      #expect(desk.page(0).blackoutAreas.count == left)
      try await check(desk, isTold: left > 2, "\(left) bars again")
    }
    await desk.close()
  }

  @Test("The same when a bar is moved off the name and back, and undone")
  func moved() async throws {
    let (desk, _) = try await desk([0...0.17, 0.17...0.34, 0.34...0.51])
    try await check(desk, isTold: true, "three bars")
    // The middle one, which wasn't the one that said it. What is left is over less than half of the small letters.
    let middle = desk.page(0).marks.filter(\.isBlackout)[1].id
    desk.model.move([middle], by: CGSize(width: 0, height: -200), during: Packet.Gesture())
    try await check(desk, isTold: false, "one moved away")
    desk.model.undo()
    try await check(desk, isTold: true, "undone")
    desk.model.redo()
    try await check(desk, isTold: false, "done again")
    desk.model.move([middle], by: CGSize(width: 0, height: 200), during: Packet.Gesture())
    try await check(desk, isTold: true, "moved back")
    await desk.close()
  }

  @Test("Many bars count together, however thin each of them is beside a large name")
  func veryThin() async throws {
    let desk = try CoverDesk(
      DragOverPapersTests.paper([("Whitlock", 72, 600, 60)], [("The flat is let to Whitlock in spring", 72, 700, 12)]))
    let name = try #require(try await desk.words().first?.letters)
    // As thin as a hand can draw them, a twentieth of the letters.
    for row in 0..<20 {
      let bar = CGRect(x: name.minX - 2, y: name.minY + CGFloat(row) * 2, width: name.width + 4, height: 2)
      #expect(bar.height < name.height * 0.06)
      try await draw(bar, on: desk)
    }
    #expect(try await desk.question()?.contains("Whitlock") == true, "\(desk.black)")
    #expect(try await isRight(desk))
    // Eight of them are over a third of it.
    let bars = desk.page(0).marks.filter(\.isBlackout).map(\.id)
    desk.model.delete(Array(bars.dropFirst(8)))
    #expect(try await desk.question() == nil, "\(desk.black)")
    #expect(try await isRight(desk))
    desk.model.undo()
    #expect(try await desk.question()?.contains("Whitlock") == true, "\(desk.black)")
    #expect(try await isRight(desk))
    await desk.close()
  }

  @Test("The same when some of them come with a large step, go with it, and come again")
  func largeStep() async throws {
    let (desk, name) = try await desk([0...0.17, 0.17...0.34])
    let model = desk.model
    try await check(desk, isTold: false, "two bars")
    let (first, second) = (desk.page(0).id, desk.page(1).id)
    model.change(many: 1_000) { packet in
      let gesture = Packet.Gesture()
      // What it says is worked out aside, and nobody knows there that it hides a name together with the others.
      try packet.add(.blackout(Self.bar(0.34...0.51, over: name), text: ""), to: first, during: gesture)
      for index in 0..<999 {
        let area = CGRect(x: 80 + index % 40 * 3, y: 200 + index / 40 * 8, width: 30, height: 7)
        try packet.add(.blackout(area, text: ""), to: second, during: gesture)
      }
    } then: { _ in
    }
    func checkNotes(_ count: Int, isTold: Bool, _ when: String) async throws {
      try await desk.until(when) { model.largeStep == nil }
      let page = desk.page(0)
      #expect(page.blackoutAreas.count == count && model.wordsAside == nil, "\(when)")
      #expect(model.known[first]?.held?.facts == model.heldFacts(on: page), "\(when)")
      #expect(desk.black.contains(Self.name) == isTold, "\(when): \(desk.black)")
      let isRight = try await isRight(desk)
      #expect(isRight, "\(when)")
    }
    #expect(model.largeStep != nil)
    try await checkNotes(3, isTold: true, "come")
    model.undo()
    try await checkNotes(2, isTold: false, "gone")
    model.redo()
    try await checkNotes(3, isTold: true, "come again")
    await desk.close()
  }

  @Test("Nothing is offered to be covered where several bars hide it already")
  func offered() async throws {
    let (desk, name) = try await desk([])
    let words = try await desk.words(1).filter { Self.name.contains($0.text) }
    let other = words.reduce(CGRect.null) { $0.union($1.area) }
    // So that the page is read, and what is black there says something.
    _ = await desk.model.texts.text(of: desk.page(1))
    try await draw(name.insetBy(dx: -2, dy: -1), on: desk)
    try await desk.until("the offer") { desk.model.isSaid(SameElsewhere.id) }
    for part in [0...0.2, 0.2...0.4] as [ClosedRange<CGFloat>] {
      try await draw(Self.bar(part, over: other), on: desk, page: 1)
      #expect(desk.model.isSaid(SameElsewhere.id), "a good part of it can still be read")
    }
    try await draw(Self.bar(0.4...0.6, over: other), on: desk, page: 1)
    try await desk.until("that there is none") { !desk.model.isSaid(SameElsewhere.id) }
    await desk.close()
  }

  @Test("Whether nothing of a word is left goes by all bars, and by its length on a page that lies on its side")
  func nothingLeft() {
    let word = CGRect(x: 100, y: 200, width: 60, height: 12)
    func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
      CGRect(x: 100 + x, y: 200 + y, width: width, height: height)
    }
    let cases: [(bars: [CGRect], isGone: Bool)] = [
      ([bar(-2, -2, 64, 16)], true), ([bar(-2, 0, 64, 3)], false), ([bar(-2, 0, 64, 3), bar(-2, 3, 64, 4)], true),
      ([bar(-2, 0, 64, 3), bar(-2, 1, 64, 3)], false), ([bar(-2, -2, 32, 16)], false),
      ([bar(-2, -2, 32, 16), bar(30, -2, 32, 16)], true), ([bar(-2, 0, 64, 4), bar(-2, 4, 32, 4)], false), ([], false),
    ]
    let side = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 400, ty: 0)
    for (bars, isGone) in cases {
      #expect(bars.hide(word) == isGone, "\(bars)")
      #expect(bars.map { $0.applying(side) }.hide(word.applying(side)) == isGone, "on its side: \(bars)")
    }
  }

  @Test("Black over a line doesn't say the line under it, which it only grazes and which has black of its own")
  func grazing() async throws {
    let desk = try CoverDesk(CoverDesk.pdf([[("Nora Ellis", 72, 700), ("Mark Moreno", 72, 688)]]))
    let words = try await desk.words()
    for (first, last) in [(0, 1), (2, 3)] {
      let (from, to) = (words[first].area, words[last].area)
      try await desk.drag(from: CGPoint(x: from.midX, y: from.midY), to: CGPoint(x: to.midX, y: to.midY))
    }
    #expect(desk.black == ["Nora Ellis", "Mark Moreno"])
    #expect(try await isRight(desk), "\(desk.black)")
    await desk.close()
  }

  @Test(
    "Whatever is done with bars in any order, the app knows what they hide", arguments: 1...8 as ClosedRange<UInt64>)
  func anything(_ seed: UInt64) async throws {
    var state = seed &* 0x9E37_79B9_7F4A_7C15
    func next(_ count: Int) -> Int {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Int((state >> 33) % UInt64(count))
    }
    let (desk, name) = try await desk([])
    for step in 0..<40 {
      let bars = desk.page(0).marks.filter(\.isBlackout)
      switch bars.isEmpty ? 0 : next(6) {
      case 0, 1:
        let low = CGFloat(next(9)) / 10
        try await draw(Self.bar(low...(low + 0.05 + CGFloat(next(4)) / 10), over: name), on: desk)
      case 2: desk.model.delete([bars[next(bars.count)].id])
      case 3:
        let way = CGFloat(next(9) - 4) * 2
        desk.model.move([bars[next(bars.count)].id], by: CGSize(width: 0, height: way), during: Packet.Gesture())
      case 4: desk.model.undo()
      default: desk.model.redo()
      }
      #expect(try await isRight(desk), "step \(step): \(desk.black) under \(desk.page(0).blackoutAreas)")
    }
    await desk.close()
  }

  @Test("On a page that nobody has read black beside some that went says nothing, until a copy looks for itself")
  func unread() async throws {
    let gate = SlowReader.Gate()
    gate.close(0)
    let (desk, name) = try await desk([], reader: SlowReader(gate))
    for part in [0...0.2, 0.2...0.4, 0.4...0.6] as [ClosedRange<CGFloat>] {
      desk.model.add(
        .blackout(Self.bar(part, over: name), text: part.lowerBound > 0.3 ? Self.name : ""), to: desk.page(0).id)
    }
    let first = try #require(desk.page(0).marks.first).id
    desk.model.delete([first])
    #expect(desk.page(0).marks.allSatisfy { $0.blackout?.text == nil })
    gate.open()
    #expect(try await isRight(desk))
    await desk.close()
  }
}
