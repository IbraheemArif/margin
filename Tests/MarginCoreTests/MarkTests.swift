import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Marks on one letter-size page: finding, moving, resizing and changing them.
struct MarkTests {
  let folder: TemporaryFolder
  var packet: Packet
  var page: Page { packet.pages[0] }

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["ONE", "TWO"]).data))
  }

  private mutating func put(_ mark: Mark) throws -> Mark.ID {
    try packet.add(mark, to: packet.firstPage)
    return mark.id
  }

  static let oneOfEach: [Mark] =
    OrdinaryExportTests.oneOfEach + [
      .blackout(CGRect(x: 100, y: 240, width: 60, height: 20))
    ]

  // MARK: Clicking

  @Test mutating func findsWhatIsUnderTheClick() throws {
    let box = try put(.box(CGRect(x: 100, y: 100, width: 200, height: 100)))
    let line = try put(.line(from: CGPoint(x: 120, y: 150), to: CGPoint(x: 280, y: 150)))
    let black = try put(.blackout(CGRect(x: 400, y: 400, width: 50, height: 20)))
    #expect(page.mark(at: CGPoint(x: 101, y: 150))?.id == box)
    #expect(page.mark(at: CGPoint(x: 200, y: 153))?.id == line)
    #expect(page.mark(at: CGPoint(x: 425, y: 410))?.id == black)
    // Inside the box but near nothing, so what is printed there can still be reached.
    #expect(page.mark(at: CGPoint(x: 200, y: 125)) == nil)
    #expect(page.mark(at: CGPoint(x: 500, y: 700)) == nil)
  }

  @Test mutating func allowsForAnUnsteadyClickOnAThinLine() throws {
    let line = try put(
      Mark(.line(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 250, y: 50)), width: 1))
    #expect(page.mark(at: CGPoint(x: 100, y: 55))?.id == line)
    #expect(page.mark(at: CGPoint(x: 100, y: 56)) == nil)
    #expect(page.mark(at: CGPoint(x: 100, y: 60), within: 10)?.id == line)
    #expect(page.mark(at: CGPoint(x: 100, y: 52), within: 1) == nil)
  }

  @Test mutating func prefersADirectHitAndThenTheTopmost() throws {
    let below = try put(.line(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 250, y: 50)))
    let above = try put(.line(from: CGPoint(x: 50, y: 54), to: CGPoint(x: 250, y: 54)))
    #expect(page.mark(at: CGPoint(x: 100, y: 50))?.id == below)
    #expect(page.mark(at: CGPoint(x: 100, y: 54))?.id == above)
    let same = try put(.line(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 250, y: 50)))
    #expect(page.mark(at: CGPoint(x: 100, y: 50))?.id == same)
  }

  /// Black is drawn over everything, so it is also what a click on it means.
  @Test mutating func findsBlackBeforeWhatWasDrawnLater() throws {
    let black = try put(.blackout(CGRect(x: 50, y: 50, width: 100, height: 100)))
    _ = try put(.pen([CGPoint(x: 60, y: 60), CGPoint(x: 140, y: 140)]))
    #expect(page.mark(at: CGPoint(x: 100, y: 100))?.id == black)
  }

  @Test(arguments: oneOfEach) func everyMarkIsFoundInItsFrame(_ mark: Mark) {
    let frame = mark.frame
    let near = stride(from: frame.minX, through: frame.maxX, by: 1).contains { x in
      stride(from: frame.minY, through: frame.maxY, by: 1).contains { y in
        mark.distance(to: CGPoint(x: x, y: y)) == 0
      }
    }
    #expect(near)
    #expect(mark.distance(to: CGPoint(x: frame.maxX + 30, y: frame.maxY + 30)) > 20)
  }

  /// What is drawn stays inside the frame, so a window can redraw that part only.
  @Test(arguments: oneOfEach) func drawsOnlyInsideItsFrame(_ mark: Mark) throws {
    let picture = try Pixels(width: 612, height: 400) { mark.draw(in: $0) }
    let frame = mark.frame.insetBy(dx: -1.5, dy: -1.5)
    var drawn = 0
    for row in 0..<400 {
      for column in 0..<300 where picture[column, row] != [255, 255, 255] {
        drawn += 1
        if !frame.contains(CGPoint(x: CGFloat(column) + 0.5, y: CGFloat(row) + 0.5)) {
          Issue.record("\(mark.kind) is drawn at \(column), \(row), outside \(frame)")
          return
        }
      }
    }
    #expect(drawn > 20)
  }

  // MARK: Changing

  @Test(arguments: oneOfEach) mutating func movesWithoutChangingShape(_ mark: Mark) throws {
    let id = try put(mark)
    try packet.move(mark: id, by: CGSize(width: 30, height: 12))
    let moved = try #require(page[id])
    #expect(abs(moved.frame.minX - mark.frame.minX - 30) < 1e-9)
    #expect(abs(moved.frame.minY - mark.frame.minY - 12) < 1e-9)
    #expect(abs(moved.frame.width - mark.frame.width) < 1e-9)
    try packet.move(mark: id, by: CGSize(width: -30, height: -12))
    #expect(abs(try #require(page[id]).frame.minX - mark.frame.minX) < 1e-9)
  }

  @Test mutating func staysOnThePageWholeHoweverFarItIsMoved() throws {
    let paper = CGRect(origin: .zero, size: page.size).insetBy(dx: -0.01, dy: -0.01)
    for mark in Self.oneOfEach {
      let id = try put(mark)
      for distance in [CGSize(width: 9_000, height: 0), CGSize(width: -9_000, height: -9_000)] {
        try packet.move(mark: id, by: distance)
        #expect(paper.contains(try #require(page[id]).frame))
      }
    }
  }

  @Test mutating func cannotBePulledOutOfThePage() throws {
    let box = try put(.box(CGRect(x: 500, y: 100, width: 80, height: 40)))
    try packet.resize(mark: box, .topRight, to: CGPoint(x: 9_000, y: 9_000))
    #expect(
      page[box]?.frame == CGRect(x: 500, y: 100, width: 112, height: page.size.height - 100))
    // A signature keeps its proportions, so its other side may be the one that gets there first.
    let name = try put(.signature(madeUpSignature, on: CGPoint(x: 500, y: 300), height: 20))
    let before = try #require(page[name]).frame
    try packet.resize(mark: name, .topRight, to: CGPoint(x: before.minX, y: 700))
    let after = try #require(page[name]).frame
    #expect(abs(after.maxX - 612) < 0.01 && after.width > before.width)
    #expect(abs(after.width / after.height - before.width / before.height) < 1e-6)
  }

  /// Someone who means what is under a mark looks through it.
  @Test mutating func looksThroughMarksThatAreNotWanted() throws {
    let below = try put(.text("a", at: CGPoint(x: 100, y: 500), on: page))
    let above = try put(.blackout(CGRect(x: 90, y: 400, width: 300, height: 120)))
    let point = CGPoint(x: 110, y: 495)
    #expect(page.mark(at: point)?.id == above)
    #expect(page.mark(at: point) { !$0.isBlackout }?.id == below)
  }

  @Test func resizesABoxByEachHandle() {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 100, height: 50))
    #expect(mark.handles.count == 8)
    let goals: [Mark.Handle: CGRect] = [
      .topRight: CGRect(x: 100, y: 100, width: 120, height: 70),
      .right: CGRect(x: 100, y: 100, width: 120, height: 50),
      .top: CGRect(x: 100, y: 100, width: 100, height: 70),
      .bottomLeft: CGRect(x: 120, y: 120, width: 80, height: 30),
      .left: CGRect(x: 120, y: 100, width: 80, height: 50),
      .bottom: CGRect(x: 100, y: 120, width: 100, height: 30),
      .topLeft: CGRect(x: 120, y: 100, width: 80, height: 70),
      .bottomRight: CGRect(x: 100, y: 120, width: 120, height: 30),
    ]
    for (handle, goal) in goals {
      guard let place = mark.handles[handle] else {
        Issue.record("There is no \(handle)")
        continue
      }
      let dragged = mark.resized(handle, to: CGPoint(x: place.x + 20, y: place.y + 20))
      #expect(dragged.frame == goal, "\(handle)")
    }
    #expect(mark.handle(at: CGPoint(x: 203, y: 152)) == .topRight)
    #expect(mark.handle(at: CGPoint(x: 150, y: 125)) == nil)
  }

  @Test func cannotBePulledInsideOut() {
    let mark = Mark.circle(CGRect(x: 100, y: 100, width: 100, height: 50))
    let squeezed = mark.resized(.right, to: CGPoint(x: -500, y: 0)).frame
    #expect(squeezed.minX == 100 && squeezed.width > 3 && squeezed.width < 10)
  }

  @Test func keepsProportionsWhenAsked() {
    let mark = Mark.box(CGRect(x: 100, y: 100, width: 100, height: 50))
    let larger = mark.resized(.topRight, to: CGPoint(x: 300, y: 160), keepingShape: true).frame
    #expect(larger == CGRect(x: 100, y: 100, width: 200, height: 100))
    let signature = Mark.signature(madeUpSignature, on: CGPoint(x: 100, y: 100), height: 30)
    let before = signature.frame
    let after = signature.resized(.bottomLeft, to: CGPoint(x: 50, y: 90)).frame
    #expect(abs(after.width / after.height - before.width / before.height) < 1e-9)
    #expect(abs(after.maxX - before.maxX) < 1e-9 && abs(after.maxY - before.maxY) < 1e-9)
    #expect(signature.handles.count == 4)
  }

  @Test func movesTheEndsOfAnArrow() {
    let arrow = Mark.arrow(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 90, y: 10))
    let place = CGPoint(x: 50, y: 80)
    #expect(arrow.resized(.end, to: place).kind == .arrow(from: CGPoint(x: 10, y: 10), to: place))
    #expect(arrow.resized(.start, to: place).kind == .arrow(from: place, to: CGPoint(x: 90, y: 10)))
  }

  @Test func stretchesADrawing() {
    let mark = Mark(
      .pen(Stroke([CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 20), CGPoint(x: 100, y: 0)])))
    let larger = mark.resized(.topRight, to: CGPoint(x: 200, y: 40))
    #expect(
      larger.kind
        == .pen(Stroke([CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 40), CGPoint(x: 200, y: 0)])))
    let level = Mark(.pen(Stroke([CGPoint(x: 0, y: 9), CGPoint(x: 100, y: 9)])))
    #expect(
      level.resized(.right, to: CGPoint(x: 50, y: 9)).kind
        == .pen(Stroke([CGPoint(x: 0, y: 9), CGPoint(x: 50, y: 9)])))
  }

  @Test mutating func changesColourAndWidth() throws {
    let id = try put(.circle(CGRect(x: 100, y: 100, width: 80, height: 80)))
    try packet.restyle(mark: id, ink: .black)
    #expect(page[id]?.ink == .black && page[id]?.width == 2.6)
    #expect(packet.undoName == "Change Colour")
    try packet.restyle(mark: id, width: 5)
    #expect(page[id]?.ink == .black && page[id]?.width == 5)
    #expect(throws: Problem.unusableMark) { try packet.restyle(mark: id, width: .nan) }
    #expect(throws: Problem.unusableMark) { try packet.restyle(mark: id, width: 0) }
    #expect(page[id]?.width == 5)
  }

  /// Black that could be made yellow would still hide nothing from someone who looks closely.
  @Test mutating func blackStaysBlack() throws {
    var mark = Mark.blackout(CGRect(x: 100, y: 100, width: 80, height: 20))
    let id = try put(mark)
    #expect(throws: Problem.unusableMark) { try packet.restyle(mark: id, ink: .yellow) }
    mark.ink = .yellow
    try packet.replace(mark)
    #expect(page[id]?.ink == .black)
  }

  @Test func inksAreTheOnesInTheDesign() {
    func hex(_ ink: Mark.Ink) -> String {
      (ink.colour.components ?? []).prefix(3)
        .map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
    }
    #expect(hex(.pencil) == "B44832" && hex(.pen) == "23324A" && hex(.black) == "000000")
    #expect(Mark.pen([]).ink == .pencil && Mark.highlighter([]).ink == .yellow)
    #expect(Mark.signature(madeUpSignature, on: .zero, height: 20).ink == .pen)
  }

  @Test mutating func deletesAndDuplicates() throws {
    let id = try put(.box(CGRect(x: 100, y: 100, width: 80, height: 40)))
    let twin = try packet.duplicate(marks: [id], during: Packet.Gesture())[0]
    #expect(twin != id && page.marks.map(\.id) == [id, twin])
    #expect(page[twin]?.frame == CGRect(x: 112, y: 88, width: 80, height: 40))
    packet.delete(marks: [id])
    #expect(page.marks.map(\.id) == [twin] && packet.undoName == "Delete Box")
    packet.undo()
    #expect(page.marks.map(\.id) == [id, twin])
    packet.delete(marks: [id, twin])
    #expect(page.marks.isEmpty)
    packet.undo()
    #expect(page.marks.map(\.id) == [id, twin])
  }

  @Test mutating func saysSoWhenTheMarkIsGone() throws {
    let id = try put(.box(CGRect(x: 100, y: 100, width: 80, height: 40)))
    packet.delete(marks: [id])
    let count = packet.history.editCounts.count
    #expect(throws: Problem.unusableMark) { try packet.move(mark: id, by: .zero) }
    #expect(throws: Problem.unusableMark) {
      try packet.duplicate(marks: [id], during: Packet.Gesture())
    }
    #expect(throws: Problem.unusableMark) { try packet.setText(of: id, to: "x") }
    packet.delete(marks: [id])
    #expect(packet.history.editCounts.count == count)
  }

  @Test mutating func limitsMarksOnAPage() throws {
    var work = SavedWork(packet)
    let many = (0..<Limits.marksPerPage).map { _ in
      Mark.box(CGRect(x: 1, y: 1, width: 9, height: 9))
    }
    work = try work.changingFirstPage(marks: many)
    var full = try Packet(restoring: work, files: packet.sources)
    let page = full.firstPage
    #expect(throws: Problem.tooManyMarks) { try full.add(many[0].copy, to: page) }
    try full.move(mark: many[0].id, by: CGSize(width: 1, height: 1))
  }

  // MARK: Text

  /// Every line has to fit, or the last one would silently be missing from the copy.
  @Test(arguments: [40, 90, 230, 500] as [CGFloat]) func showsEveryLineOfAText(_ width: CGFloat)
    throws
  {
    let words = (1...60).map { "word\($0)" }.joined(separator: " ") + "\nlast\n\nline"
    var packet = packet
    let note = TextNote(words, topLeft: CGPoint(x: 20, y: 780), width: width, size: 9)
    try packet.add(Mark(.text(note)), to: packet.firstPage)
    let copy = try text(of: Export.data(for: [packet.pages[0]]))
    #expect((1...60).allSatisfy { copy.contains("word\($0)") } && copy.contains("last"))
    #expect(copy.contains("line"))
  }

  @Test mutating func growsToTheEdgeOfThePaperAndThenDownwards() throws {
    let mark = Mark.text("a", at: CGPoint(x: 100, y: 500), on: page)
    let id = try put(mark)
    #expect(mark.frame.width < 20)
    try packet.setText(of: id, to: "a few words more")
    let line = try #require(page[id]).frame
    #expect(line.minX == 100 && line.width > 80 && line.width < 110)
    #expect(line.height == mark.frame.height)
    try packet.setText(of: id, to: String(repeating: "word ", count: 60))
    let frame = try #require(page[id]).frame
    #expect(frame.maxY == 500 && frame.minX == 100 && frame.maxX <= 600)
    #expect(frame.width > 400 && frame.height > mark.frame.height * 2)
    try packet.setText(of: id, to: "a")
    #expect(page[id]?.frame == mark.frame)
  }

  @Test mutating func keepsTheWidthThatItWasGivenByHand() throws {
    let id = try put(.text("a few words more", at: CGPoint(x: 100, y: 500), on: page))
    try packet.resize(mark: id, .right, to: CGPoint(x: 150, y: 490))
    try packet.setText(of: id, to: "a few words more and more")
    let frame = try #require(page[id]).frame
    #expect(frame.width == 50 && frame.minX == 100 && frame.maxY == 500)
    try packet.restyle(mark: id, textSize: 18)
    #expect(page[id]?.frame.width == 50)
  }

  @Test mutating func endsItsLinesWhereThePaperEndsWhereverItIsMoved() throws {
    let words = String(repeating: "word ", count: 24)
    let id = try put(.text(words, at: CGPoint(x: 300, y: 500), on: page))
    let before = try #require(page[id])
    #expect(before.frame.maxX == 600)
    let drag = Packet.Gesture()
    for x in [-280, 60, 900, 0] as [CGFloat] {
      try packet.move(mark: id, by: CGSize(width: x, height: 0), during: drag)
      let frame = try #require(page[id]).frame
      #expect(frame.minX == max(min(300 + x, 612 - 230), 0) && frame.maxX <= 612, "\(x)")
      #expect(abs(frame.maxY - 500) < 1e-9)
      #expect(x < 0 ? frame.height < before.frame.height : frame.height >= before.frame.height)
    }
    #expect(page[id] == before && packet.undoName == "Add Text")
    // Given a width by hand, it keeps that.
    try packet.resize(mark: id, .right, to: CGPoint(x: 420, y: 490))
    try packet.move(mark: id, by: CGSize(width: -280, height: 0))
    #expect(page[id]?.frame.width == 120)
  }

  @Test mutating func goTogetherAsFarAsTheFirstOfThemCan() throws {
    let boxes = [40, 140].map { Mark.box(CGRect(x: $0, y: 300, width: 80, height: 30)) }
    for box in boxes { try packet.add(box, to: page.id) }
    let drag = Packet.Gesture()
    var gone = try packet.move(
      marks: boxes.map(\.id), by: CGSize(width: -500, height: 20), during: drag)
    #expect(gone == CGSize(width: -40, height: 20))
    #expect(page.marks.map(\.frame.minX) == [0, 100])
    gone = try packet.move(
      marks: boxes.map(\.id), by: CGSize(width: -500, height: 900), to: packet.pages[0].id,
      during: drag)
    #expect(gone == CGSize(width: -40, height: 462))
    #expect(page.marks.map(\.frame.maxY) == [792, 792])
    let twins = try packet.duplicate(marks: boxes.map(\.id), during: Packet.Gesture())
    #expect(twins.compactMap { page[$0]?.frame.minX } == [12, 112])
    #expect(boxes.moved(by: CGSize(width: 900, height: 0), on: page.size).map(\.frame.maxX) == [512, 612])
  }

  @Test mutating func beginsWhereItWasPutAlsoNearTheEdge() throws {
    let id = try put(.text("9", at: CGPoint(x: 560, y: 500), on: page))
    #expect(page[id]?.frame.minX == 560)
    try packet.setText(of: id, to: "9 June 1994")
    let frame = try #require(page[id]).frame
    #expect(frame.maxX == 612 && frame.minX > 530 && frame.height < 25, "it is still one line")
  }

  /// Beside a short line of a text is bare paper, also inside its frame.
  @Test func isFoundByItsWordsAndNotByItsFrame() {
    let note = TextNote("Sam\n\nSmith", topLeft: CGPoint(x: 100, y: 500), width: 230)
    let mark = Mark(.text(note))
    #expect(mark.distance(to: CGPoint(x: 110, y: 492)) == 0)
    #expect(mark.distance(to: CGPoint(x: 128, y: 492)) == 0, "just behind the last letter")
    #expect(mark.distance(to: CGPoint(x: 105, y: 478)) == 0, "an empty line")
    #expect(mark.distance(to: CGPoint(x: 200, y: 492)) > 50)
  }

  @Test mutating func staysOnThePageWhileTypingAtItsFoot() throws {
    let id = try put(.text("a", at: CGPoint(x: 100, y: 20), on: page))
    try packet.setText(of: id, to: String(repeating: "word ", count: 120))
    let frame = try #require(page[id]).frame
    #expect(frame.minY >= 0 && frame.maxY > 60)
  }

  @Test func reflowsWhenItsWidthChanges() {
    let mark = Mark.text(
      String(repeating: "word ", count: 40), at: CGPoint(x: 100, y: 500), on: page)
    #expect(Set(mark.handles.keys) == [.left, .right])
    let narrow = mark.resized(.right, to: CGPoint(x: 180, y: 0)).frame
    #expect(narrow.width == 80 && narrow.maxY == 500 && narrow.height > mark.frame.height * 2)
  }

  // MARK: Answers and signatures

  @Test mutating func keepsAnAnswerThatCanBeChangedAndCleared() throws {
    let cells = (0..<4).map { CGPoint(x: 100 + 18 * CGFloat($0), y: 300) }
    func place(_ value: String) -> Answer.Place {
      .letters(zip(value, cells).map { Answer.Run(String($0), at: $1) }, size: 13, angle: 0)
    }
    let mark = Mark(
      .answer(
        Answer(
          "1990", place: place("1990"), area: CGRect(x: 95, y: 295, width: 80, height: 20),
          blank: "birth year")))
    let id = try put(mark)
    #expect(page[id]?.ink == .pen && packet.undoName == "Fill In")
    #expect(page.mark(at: CGPoint(x: 130, y: 305))?.id == id)
    try packet.setAnswer(of: id, to: "1991", at: place("1991"))
    #expect(page[id]?.answer?.value == "1991" && page[id]?.answer?.blank == "birth year")
    let copy = try text(of: Export.data(for: [page])).filter { !$0.isWhitespace }
    #expect(copy.contains("1991"))
    packet.delete(marks: [id])
    #expect(packet.undoName == "Clear Answer" && page.marks.isEmpty)
  }

  @Test func refusesAnAnswerWithoutAPlace() {
    let area = CGRect(x: 95, y: 295, width: 80, height: 20)
    for place: Answer.Place in [
      .letters([], size: 12, angle: 0), .letters([.init("", at: .zero)], size: 12, angle: 0),
      .letters([.init("a", at: CGPoint(x: CGFloat.nan, y: 0))], size: 12, angle: 0),
      .letters([.init("a", at: .zero)], size: 0, angle: 0),
      .letters([.init("a", at: .zero)], size: 12, angle: .infinity), .tick(.null), .tick(.zero),
    ] {
      var packet = packet
      let mark = Mark(.answer(Answer("a", place: place, area: area)))
      #expect(throws: Problem.unusableMark) { try packet.add(mark, to: packet.firstPage) }
    }
  }

  @Test func signsOnTheLine() throws {
    let mark = Mark.signature(madeUpSignature, on: CGPoint(x: 100, y: 200), height: 40)
    #expect(mark.frame.height == 40 && mark.frame.minX == 100)
    // Made with its line at 8 of about 40, so a fifth of it hangs below.
    #expect(mark.frame.minY < 196 && mark.frame.minY > 188)
    let narrow = Mark.signature(madeUpSignature, on: .zero, height: 40, width: 30)
    #expect(narrow.frame.width <= 30.001 && narrow.frame.height < 40)
  }

  /// Lines to sign can stand closer together than a name is high.
  @Test func belongsToTheLineItStandsOn() throws {
    let lower = CGRect(x: 100, y: 200, width: 200, height: 30)
    let upper = lower.offsetBy(dx: 0, dy: 34)
    let mark = Mark.signature(madeUpSignature, on: CGPoint(x: 106, y: 200), height: 50)
    #expect(mark.frame.intersects(upper))
    for turns in 0..<4 {
      let (turn, size) = (QuarterTurn(turns), CGSize(width: 612, height: 792))
      guard case .signature(let name) = mark.turned(turn, on: size).kind else { return }
      let areas = [lower, upper].map { $0.applying(turn.transform(on: size)) }
      #expect(name.distance(toFootOf: areas[0], lying: turn) < 0.001)
      #expect(abs(name.distance(toFootOf: areas[1], lying: turn) - 34) < 0.001)
    }
  }

  @Test func keepsTheVaryingWidthOfASignature() throws {
    let thick = (0...20).map { Signature.Point(x: CGFloat($0) * 5, y: 10, width: $0 < 10 ? 8 : 2) }
    let signature = try #require(Signature([thick]))
    let mark = Mark.signature(signature, on: CGPoint(x: 20, y: 40), height: 16)
    let picture = try Pixels(width: 300, height: 100) { mark.draw(in: $0) }
    func height(at share: CGFloat) -> Int {
      let column = Int(mark.frame.minX + mark.frame.width * share)
      return (0..<100).count { picture[column, $0][0] < 128 }
    }
    #expect(height(at: 0.2) > height(at: 0.8) * 2 && height(at: 0.8) > 1)
  }

  @Test func refusesASignatureThatShowsNothing() {
    #expect(Signature([]) == nil && Signature([[]]) == nil)
    let odd = Signature.Point(x: .nan, y: 0, width: 1)
    #expect(Signature([[odd]]) == nil)
    #expect(Signature([[.init(x: 0, y: 0, width: 1)]], baseline: .infinity) == nil)
    let dot = Signature([[Signature.Point(x: 5, y: 5, width: 2)]])
    #expect(dot?.size == CGSize(width: 1, height: 1))
  }
}

extension Mark {
  /// The same mark with an identity of its own.
  var copy: Mark { Mark(kind, ink: ink, width: width) }
}

extension SavedWork {
  /// For making saved work that no editing could.
  func changingFirstPage(marks: [Mark]) throws -> SavedWork {
    var object = try #require(
      JSONSerialization.jsonObject(with: data()) as? [String: Any])
    var pages = try #require(object["pages"] as? [[String: Any]])
    pages[0]["marks"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(marks))
    object["pages"] = pages
    return try SavedWork(reading: JSONSerialization.data(withJSONObject: object))
  }
}
