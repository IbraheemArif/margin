import CoreGraphics
import Foundation
import TestSupport
import Testing

@testable import MarginCore

struct HistoryTests {
  let folder: TemporaryFolder
  var packet: Packet
  let ids: [Page.ID]

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["A", "B", "C", "D"]).data))
    ids = packet.pages.map(\.id)
  }

  /// Such as blacking out everything that was found in a long document, or filling in every blank of a long form.
  @Test func thousandsOfChangesInOneStepTakeMomentsAndAreUndoneAtOnce() throws {
    var packet = Packet(try folder.open(RawPDF.pages(Array(repeating: "X", count: 500)).data))
    let gesture = Packet.Gesture()
    let adding = try Pace.work {
      for (number, page) in (packet.pages + packet.pages + packet.pages).enumerated() {
        try packet.add(
          .blackout(CGRect(x: 10, y: 10 + Double(number % 3) * 30, width: 60, height: 20)), to: page.id, during: gesture
        )
      }
    }
    #expect(adding < Pace.limit(.seconds(5)), "\(adding)")
    #expect(packet.pages.allSatisfy { $0.marks.count == 3 })
    packet.undo()
    #expect(packet.pages.allSatisfy(\.marks.isEmpty) && !packet.canUndo)
  }

  /// Such as printed words that were typed again as they were, in several steps and with something else in between.
  @Test mutating func marksThatCameToNothingAreInNoStepAnyMore() throws {
    let (kept, cover) = (
      Mark.box(CGRect(x: 1, y: 1, width: 50, height: 50)),
      Mark.whiteOut(CGRect(x: 90, y: 90, width: 80, height: 20), paper: .white)
    )
    let text = Mark.text("Rent", at: CGPoint(x: 100, y: 100), on: packet.pages[0])
    let circle = Mark.circle(CGRect(x: 200, y: 200, width: 50, height: 50))
    try packet.add(kept, to: ids[0])
    let gesture = Packet.Gesture()
    try packet.add(cover, to: ids[0], during: gesture)
    try packet.add(text, to: ids[0], during: gesture)
    try packet.setText(of: text.id, to: "Ren")
    packet.turn([ids[0]])
    try packet.add(circle, to: ids[1])
    try packet.setText(of: text.id, to: "Rent")
    packet.forget(marks: [cover.id, text.id])
    #expect(packet.pages[0].marks.map(\.id) == [kept.id] && !packet.canRedo)
    #expect(packet.stepCount == 3, "the box, the turn and the circle")
    #expect(packet.undo()?.name == "Draw Circle" && packet.pages[1].marks.isEmpty)
    #expect(packet.undo()?.name == "Turn Page" && packet.pages[0].marks == [kept])
    #expect(packet.undo()?.name == "Draw Box" && !packet.canUndo)
    for _ in 0..<3 { packet.redo() }
    #expect(packet.pages[0].marks.map(\.id) == [kept.id] && packet.pages[1].marks == [circle] && !packet.canRedo)
  }

  /// Whatever was undone on the way, one step puts them there again together with what was done with them first.
  @Test(arguments: [false, true]) mutating func marksThatCameToNothingWithUndoComeBackWithRedo(turned: Bool) throws {
    let cover = Mark.whiteOut(CGRect(x: 90, y: 90, width: 80, height: 20), paper: .white)
    let text = Mark.text("Rent", at: CGPoint(x: 100, y: 100), on: packet.pages[0])
    let gesture = Packet.Gesture()
    try packet.add(cover, to: ids[0], during: gesture)
    try packet.add(text, to: ids[0], during: gesture)
    let printed = packet.pages[0]
    if turned { packet.turn([ids[0]]) }
    let before = packet.pages[0]
    try packet.setText(of: text.id, to: "Rents")
    let one = packet.pages[0].marks
    try packet.setText(of: text.id, to: "Rents due")
    let two = packet.pages[0].marks
    packet.undo()
    packet.undo()
    #expect(packet.pages[0].marks == before.marks)
    if turned { packet.undo() }
    #expect(packet.pages[0].marks == printed.marks)
    packet.forget(marks: [cover.id, text.id])
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo && packet.canRedo)
    if turned { packet.redo() }
    packet.redo()
    #expect(packet.pages[0].marks == one && packet.pages[0].turn == before.turn)
    packet.redo()
    #expect(packet.pages[0].marks == two && !packet.canRedo)
    for _ in 0..<3 { packet.undo() }
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo && packet.pages[0].turn == printed.turn)
  }

  /// Somebody types over printed words with other work in between, goes back any number of steps and leaves the words. The
  /// pages look as before without them, undo never brings them back, and redo ends where they were.
  @Test func forgettingAgreesWithWhatWasSeen() throws {
    func marks(_ pages: [Page], without gone: Set<Mark.ID> = []) -> [[Mark]] {
      pages.map { $0.marks.filter { !gone.contains($0.id) } }
    }
    for seed in UInt64(0)..<400 {
      var random = SeededRandom(seed: seed)
      var packet = packet
      let cover = Mark.whiteOut(CGRect(x: 90, y: 90, width: 80, height: 20), paper: .white)
      let text = Mark.text("Rent", at: CGPoint(x: 100, y: 100), on: packet.pages[0])
      let (gone, gesture): (Set, Packet.Gesture) = ([cover.id, text.id], Packet.Gesture())
      try packet.add(cover, to: ids[0], during: gesture)
      try packet.add(text, to: ids[0], during: gesture)
      for number in 0..<Int.random(in: 1...8, using: &random) {
        switch Int.random(in: 0..<6, using: &random) {
        case 0: packet.delete(marks: [text.id])
        case 1: packet.move([ids[0]], to: Int.random(in: 0..<4, using: &random))
        case 2: try packet.add(.box(CGRect(x: 10 * number, y: 10, width: 20, height: 20)), to: ids[number % 4])
        default:
          if packet.page(with: text.id) == nil { try packet.add(text, to: ids[0]) }
          try packet.setText(of: text.id, to: "word \(number)")
        }
      }
      let last = packet.pages
      for _ in 0..<Int.random(in: 0..<packet.stepCount, using: &random) { packet.undo() }
      let now = packet.pages
      let isUndone =
        now.flatMap(\.marks).filter { gone.contains($0.id) } != last.flatMap(\.marks).filter { gone.contains($0.id) }
      packet.forget(marks: [cover.id, text.id])
      #expect(
        marks(packet.pages) == marks(now, without: gone) && packet.pages.map(\.id) == now.map(\.id), "seed \(seed)")
      while packet.canUndo {
        packet.undo()
        #expect(marks(packet.pages) == marks(packet.pages, without: gone), "seed \(seed)")
      }
      #expect(packet.pages.map(\.id) == ids && packet.pages.allSatisfy(\.marks.isEmpty), "seed \(seed)")
      while packet.canRedo { packet.redo() }
      #expect(packet.pages.map(\.id) == last.map(\.id), "seed \(seed)")
      let isSame = marks(packet.pages) == marks(last)
      #expect(isSame || !isUndone && marks(packet.pages) == marks(last, without: gone), "seed \(seed)")
    }
  }

  @Test mutating func namesWhatItWouldTakeBackAndWhere() throws {
    let circle = Mark.circle(CGRect(x: 100, y: 100, width: 50, height: 50))
    try packet.add(circle, to: ids[2])
    #expect(packet.undoName == "Draw Circle" && packet.redoName == nil)
    let change = packet.undo()
    #expect(change == Packet.Change(name: "Draw Circle", page: ids[2], area: circle.frame))
    #expect(packet.undoName == nil && packet.redoName == "Draw Circle" && packet.canRedo)
    #expect(packet.redo() == change && packet.pages[2][circle.id] == circle)
    packet.undo()
    try packet.add(.box(CGRect(x: 1, y: 1, width: 50, height: 50)), to: ids[0])
    #expect(!packet.canRedo && packet.redo() == nil)
  }

  @Test(arguments: [
    (Mark.pen([.zero, CGPoint(x: 50, y: 50)]), "Draw", "Move Drawing"),
    (.highlighter([.zero, CGPoint(x: 50, y: 50)]), "Highlight", "Move Highlight"),
    (.line(from: .zero, to: CGPoint(x: 50, y: 50)), "Draw Line", "Move Line"),
    (.arrow(from: .zero, to: CGPoint(x: 50, y: 50)), "Draw Arrow", "Move Arrow"),
    (.box(CGRect(x: 1, y: 1, width: 50, height: 50)), "Draw Box", "Move Box"),
    (.signature(madeUpSignature, on: CGPoint(x: 50, y: 50), height: 30), "Sign", "Move Signature"),
    (.blackout(CGRect(x: 1, y: 1, width: 50, height: 50)), "Black Out", "Move Black Area"),
  ])
  mutating func hasANameForEachMark(_ mark: Mark, _ adding: String, _ moving: String) throws {
    try packet.add(mark, to: ids[0])
    #expect(packet.undoName == adding)
    try packet.move(mark: mark.id, by: CGSize(width: 5, height: 5))
    #expect(packet.undoName == moving)
  }

  @Test mutating func aDragIsOneStep() throws {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 50, height: 50))
    try packet.add(mark, to: ids[0])
    let drag = Packet.Gesture()
    for step in 1...300 {
      try packet.move(mark: mark.id, by: CGSize(width: step, height: 0), during: drag)
    }
    #expect(packet.pages[0][mark.id]?.frame.minX == 400)
    #expect(packet.history.editCounts == [1, 1])
    packet.undo()
    #expect(packet.pages[0][mark.id] == mark)
    packet.redo()
    #expect(packet.pages[0][mark.id]?.frame.minX == 400)
    packet.undo()
    packet.undo()
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo)
  }

  @Test mutating func typingIsOneStepAlsoWhenEverythingIsDeletedOnTheWay() throws {
    let typing = Packet.Gesture()
    var note = Mark.text("H", at: CGPoint(x: 100, y: 500), on: packet.pages[0])
    try packet.add(note, to: ids[0], during: typing)
    for text in ["He", "Hel", "He", "H"] {
      try packet.setText(of: note.id, to: text, during: typing)
    }
    try packet.setText(of: note.id, to: "", during: typing)
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo)
    guard case .text(var words) = note.kind else { return }
    words.text = "Good"
    note.kind = .text(words)
    try packet.add(note, to: ids[0], during: typing)
    try packet.setText(of: note.id, to: "Good day", during: typing)
    #expect(packet.undoName == "Add Text" && packet.history.editCounts == [1])
    packet.undo()
    #expect(packet.pages[0].marks.isEmpty && !packet.canUndo)
  }

  @Test mutating func severalThingsCanBeOneStep() throws {
    let covering = Packet.Gesture()
    for id in ids {
      try packet.add(
        .blackout(CGRect(x: 60, y: 690, width: 50, height: 30)), to: id, during: covering)
    }
    #expect(packet.history.editCounts == [4])
    packet.undo()
    #expect(!packet.pages.contains(where: \.hasBlackout) && !packet.canUndo)
    packet.redo()
    #expect(packet.pages.count(where: \.hasBlackout) == 4)
  }

  @Test mutating func draggingBackLeavesNothingToUndo() throws {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 50, height: 50))
    try packet.add(mark, to: ids[0])
    let drag = Packet.Gesture()
    for x in [10, 30, 0] as [CGFloat] {
      try packet.move(mark: mark.id, by: CGSize(width: x, height: 0), during: drag)
    }
    #expect(packet.history.editCounts == [1] && packet.undoName == "Draw Box")
    try packet.replace(mark)
    #expect(packet.history.editCounts == [1])
  }

  /// Squeezing a drawing flat loses its shape, unless each part of the drag starts from the first.
  @Test mutating func aDrawingSurvivesBeingSqueezed() throws {
    let mark = Mark.pen((0...40).map { CGPoint(x: 100 + $0 * 3, y: 300 + ($0 % 8) * 10) })
    try packet.add(mark, to: ids[0])
    let corner = try #require(mark.handles[.topRight])
    let drag = Packet.Gesture()
    try packet.resize(mark: mark.id, .topRight, to: CGPoint(x: 0, y: 0), during: drag)
    let flat = try #require(packet.pages[0][mark.id]).frame
    #expect(flat.height < 10)
    try packet.resize(mark: mark.id, .topRight, to: corner + CGPoint(x: 1, y: 0), during: drag)
    let after = try #require(packet.pages[0][mark.id]).frame
    #expect(abs(after.height - mark.frame.height) < 1e-9)
    #expect(abs(after.width - mark.frame.width - 1) < 1e-9)
  }

  @Test mutating func escapeTakesBackADragAndNothingElse() throws {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 50, height: 50))
    try packet.add(mark, to: ids[0])
    let drag = Packet.Gesture()
    try packet.move(mark: mark.id, by: CGSize(width: 9, height: 9), during: drag)
    packet.cancel(drag)
    #expect(packet.pages[0][mark.id] == mark && !packet.canRedo)
    packet.cancel(drag)
    packet.cancel(Packet.Gesture())
    #expect(packet.undoName == "Draw Box")
  }

  @Test mutating func whatComesToNothingLeavesRedoAsItWas() throws {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 50, height: 50))
    let other = Mark.circle(CGRect(x: 200, y: 100, width: 50, height: 50))
    for mark in [mark, other] { try packet.add(mark, to: ids[0]) }
    packet.undo()
    for isCancelled in [true, false] {
      let drag = Packet.Gesture()
      for x in [9, 20] as [CGFloat] {
        try packet.move(mark: mark.id, by: CGSize(width: x, height: 9), during: drag)
      }
      #expect(!packet.canRedo)
      if isCancelled {
        packet.cancel(drag)
      } else {
        try packet.move(mark: mark.id, by: .zero, during: drag)
      }
      #expect(packet.redoName == "Draw Circle" && packet.undoName == "Draw Box")
    }
    packet.redo()
    #expect(packet.pages[0].marks == [mark, other] && !packet.canRedo)
  }

  @Test mutating func aMarkGoesToAnotherPageAndBackInOneStep() throws {
    let marks = (0..<3).map { Mark.box(CGRect(x: 100 + $0 * 10, y: 100, width: 50, height: 50)) }
    for mark in marks { try packet.add(mark, to: ids[0]) }
    let drag = Packet.Gesture()
    let id = marks[1].id
    try packet.move(marks: [id], by: CGSize(width: 5, height: 0), during: drag)
    try packet.move(marks: [id], by: CGSize(width: 0, height: 300), to: ids[1], during: drag)
    try packet.move(marks: [id], by: CGSize(width: 0, height: 320), to: ids[2], during: drag)
    #expect(packet.pages[0].marks.map(\.id) == [marks[0].id, marks[2].id])
    #expect(packet.pages[1].marks.isEmpty)
    let there = CGRect(x: 110, y: 420, width: 50, height: 50)
    #expect(packet.pages[2].marks.map(\.frame) == [there])
    #expect(packet.history.editCounts.count == 4 && packet.undoName == "Move Box")
    // Undo and redo each say where it is after that.
    #expect(packet.undo() == .init(name: "Move Box", page: ids[0], area: marks[1].frame))
    #expect(packet.pages[0].marks == marks && packet.pages[2].marks.isEmpty)
    #expect(packet.redo() == .init(name: "Move Box", page: ids[2], area: there))
    packet.undo()

    let back = Packet.Gesture()
    try packet.move(marks: [id], by: CGSize(width: 0, height: 300), to: ids[1], during: back)
    try packet.move(marks: [id], by: .zero, to: ids[0], during: back)
    #expect(packet.pages[0].marks == marks && packet.history.editCounts.count == 3)
    try packet.move(marks: [id], by: CGSize(width: 0, height: 300), to: ids[1], during: back)
    packet.cancel(back)
    #expect(packet.pages[0].marks == marks && packet.pages[1].marks.isEmpty)
    #expect(throws: Problem.unusableMark) {
      try packet.move(marks: [id], by: .zero, to: UUID(), during: back)
    }
  }

  @Test mutating func tidyingIsAStepOfItsOwn() throws {
    let rough = Mark.pen([CGPoint(x: 100, y: 100), CGPoint(x: 150, y: 101)])
    try packet.add(rough, to: ids[0])
    var clean = rough
    clean.kind = .line(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 150, y: 100))
    try packet.tidy(clean)
    #expect(packet.undoName == "Draw Line" && packet.pages[0].marks == [clean])
    packet.undo()
    #expect(packet.pages[0].marks == [rough] && packet.undoName == "Draw")
  }

  // MARK: Everything, in any order

  /// All that can be seen of a packet, without what undo knows.
  private func state(_ packet: Packet) -> SavedWork { packet.savedWork }

  private func changeSomething(
    _ packet: inout Packet, _ random: inout SeededRandom, _ other: SourceFile, _ scan: PagePicture,
    _ gesture: Packet.Gesture?
  ) throws {
    let page = packet.pages[Int.random(in: 0..<packet.pages.count, using: &random)]
    let mark = page.marks.randomElement(using: &random)
    let point = CGPoint(
      x: .random(in: 0...500, using: &random), y: .random(in: 0...500, using: &random))
    let area = CGRect(origin: point, size: CGSize(width: 60, height: 30))
    switch Int.random(in: 0..<18, using: &random) {
    case 0, 1:
      let new = MarkTests.oneOfEach.randomElement(using: &random)?.copy ?? .box(area)
      try packet.add(new, to: page.id, during: gesture)
    case 2: try packet.add(.blackout(area, text: "x"), to: page.id, during: gesture)
    case 3:
      if let mark {
        try packet.move(mark: mark.id, by: CGSize(width: 9, height: -7), during: gesture)
      }
    case 4:
      if let mark, let handle = mark.handles.keys.sorted(by: { $0.rawValue < $1.rawValue }).first {
        try packet.resize(mark: mark.id, handle, to: point, during: gesture)
      }
    case 5: if let mark, !mark.isBlackout { try packet.restyle(mark: mark.id, ink: .black) }
    case 6: if let mark { packet.delete(marks: [mark.id], during: gesture) }
    case 7:
      if let mark { try packet.duplicate(marks: [mark.id], during: gesture ?? Packet.Gesture()) }
    case 8: try packet.takeOut(page.id)
    case 9: if let held = packet.heldBack.randomElement(using: &random) { packet.putBack(held.id) }
    case 10: packet.move(page.id, to: Int.random(in: 0..<packet.pages.count, using: &random))
    case 11:
      packet.move(
        packet.pages.filter { _ in Bool.random(using: &random) }.map(\.id),
        to: Int.random(in: 0..<packet.pages.count, using: &random))
    case 12: packet.turn([page.id], by: QuarterTurn(Int.random(in: 1...3, using: &random)))
    case 16:
      if let mark, let target = packet.pages.randomElement(using: &random) {
        try packet.move(
          marks: [mark.id], by: CGSize(width: 4, height: 4), to: target.id,
          during: gesture ?? Packet.Gesture())
      }
    case 13:
      try packet.insert(
        other, pages: [1], at: Int.random(in: 0...packet.pages.count, using: &random))
    case 14: try packet.insert(scan, at: Int.random(in: 0...packet.pages.count, using: &random))
    case 15:
      try packet.replace(page.id, with: scan, size: page.size) { CGPoint(x: $0.x + 1, y: $0.y) }
    default: try packet.restoreOriginal(of: page.id) { CGPoint(x: $0.x - 1, y: $0.y) }
    }
  }

  @Test(arguments: 1...20) func undoAndRedoRestoreEverythingExactly(_ seed: UInt64) throws {
    var random = SeededRandom(seed: seed)
    var packet = packet
    let other = try folder.open(RawPDF.pages(["X", "Y"]).data, as: "other.pdf")
    let scan = try PagePicture(PagesTests.picture(60, 80))
    var states = [state(packet)]
    var gesture: Packet.Gesture?
    for _ in 0..<120 {
      let steps = packet.history.editCounts.count
      // A refused change has to leave everything as it was, so errors are part of the test.
      let before = state(packet)
      do {
        try changeSomething(&packet, &random, other, scan, gesture)
      } catch {
        #expect(state(packet) == before)
      }
      let now = packet.history.editCounts.count
      if now == steps + 1 {
        states.append(state(packet))
      } else if now == steps {
        states[states.count - 1] = state(packet)
      } else {
        states.removeLast()
      }
      #expect(states.last == state(packet) && states.count == now + 1)
      if Int.random(in: 0..<3, using: &random) == 0 {
        gesture = Bool.random(using: &random) ? Packet.Gesture() : nil
      }
      // Now and then a few steps back, and either forward again or on from there.
      if Int.random(in: 0..<6, using: &random) == 0 {
        let count = Int.random(in: 1...3, using: &random)
        var undone = 0
        for _ in 0..<count where packet.undo() != nil {
          undone += 1
          #expect(state(packet) == states[states.count - 1 - undone])
        }
        if Bool.random(using: &random) {
          for _ in 0..<undone { packet.redo() }
        } else {
          states.removeLast(undone)
        }
        #expect(state(packet) == states.last)
      }
    }
    // A last change, so that nothing is left over from going back.
    try packet.add(.box(CGRect(x: 1, y: 1, width: 50, height: 50)), to: packet.firstPage)
    states.append(state(packet))
    for expected in states.dropLast().reversed() {
      packet.undo()
      #expect(state(packet) == expected)
    }
    #expect(!packet.canUndo)
    for expected in states.dropFirst() {
      packet.redo()
      #expect(state(packet) == expected)
    }
    #expect(!packet.canRedo && states.count > 30)
  }

  /// What a step costs must not depend on how much is on the page or in the packet. How much memory
  /// is really used can't be measured here, while other tests run.
  @Test mutating func aStepHoldsOnlyWhatItChanged() throws {
    let marks = (0..<400).map { index in
      Mark.box(CGRect(x: index, y: 100, width: 20, height: 20))
    }
    for mark in marks { try packet.add(mark, to: ids[0]) }
    for round in 1...10 {
      for mark in marks {
        try packet.move(mark: mark.id, by: CGSize(width: 0, height: round % 2 == 0 ? 5 : -5))
      }
    }
    #expect(packet.history.editCounts.count == 4_400)
    #expect(Set(packet.history.editCounts) == [1])
    #expect(MemoryLayout<History.Edit>.stride <= 512)
  }
}
