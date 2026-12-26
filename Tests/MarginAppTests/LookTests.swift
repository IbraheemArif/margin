import AppKit
import DeskKit
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What is typed looks like what is printed beside it.
extension WindowTests {
  /// One page with a title, lines of print, and light words on a dark band at its foot.
  private static func paper(font: String, bold: String, size: CGFloat) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    context.beginPDFPage(nil)
    func write(_ text: String, _ name: String, _ size: CGFloat, at point: CGPoint, _ colour: CGColor = .black) {
      let font = CTFontCreateWithName(name as CFString, size, nil)
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(
          string: text,
          attributes: [
            .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): colour,
          ]))
      context.textPosition = point
      CTLineDraw(line, context)
    }
    write("A title in bold letters", bold, 20, at: CGPoint(x: 72, y: 700))
    for row in 0..<12 {
      write(
        "The tenant pays the rent on the first day of month \(row)", font, size, at: CGPoint(x: 72, y: 640 - row * 20))
    }
    context.setFillColor(CGColor(srgbRed: 0.1, green: 0.2, blue: 0.3, alpha: 1))
    context.fill(CGRect(x: 0, y: 40, width: 612, height: 160))
    write("Light words on a dark ground", font, 30, at: CGPoint(x: 72, y: 110), CGColor(gray: 0.95, alpha: 1))
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  private func withPaper(font: String, bold: String, size: CGFloat, _ work: @escaping @MainActor (Hand) throws -> Void)
    async throws
  {
    try await withPaper(Self.paper(font: font, bold: bold, size: size), work)
  }

  private func withPaper(_ paper: Data, _ work: @escaping @MainActor (Hand) throws -> Void) async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "look-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: Engines.nora))))
      defer { hand.close() }
      #expect(hand.open(file))
      #expect(hand.wait(20) { !hand.desk.wordsAreMissing })
      try work(hand)
    }
  }

  @MainActor private func type(_ text: String, at place: CGPoint, _ hand: Hand) -> TextNote? {
    if hand.model.tool != .text { hand.model.choose(.text) }
    hand.click(hand.onPage(0, place.x, place.y))
    hand.type(text)
    hand.press(.escape)
    return hand.model.packet.pages[0].marks.last?.note
  }

  @Test(
    "A text looks like the print beside it",
    arguments: [
      ("TimesNewRomanPSMT", "TimesNewRomanPS-BoldMT", 11.0), ("Georgia", "Georgia-Bold", 10.0),
      ("ArialMT", "Arial-BoldMT", 9.0),
    ])
  func textLooksLikeThePrint(font: String, bold: String, size: Double) async throws {
    try await withPaper(font: font, bold: bold, size: size) { hand in
      let note = try #require(self.type("Nora", at: CGPoint(x: 420, y: 792 - 560), hand))
      #expect(note.look?.font == font && abs(note.size - size) < 0.6, "\(String(describing: note.look)) \(note.size)")
      #expect(note.look?.colour == PaperColour(red: 0, green: 0, blue: 0))
      // Beside a title nobody writes another one.
      let title = try #require(self.type("Two", at: CGPoint(x: 420, y: 792 - 706), hand))
      #expect(title.look?.font == font && abs(title.size - size) < 0.6)
      // On a dark ground it is as light as the words there.
      let light = try #require(self.type("Three", at: CGPoint(x: 520, y: 792 - 118), hand))
      #expect((light.look?.colour?.red ?? 0) > 200)
    }
  }

  @Test("A text beside a row of a table is as large as the row, and only a title that stands alone is passed over")
  func textBesideATable() async throws {
    try await withPaper(Papers.agreement()) { hand in
      let usual = try #require(hand.model.texts.words(on: hand.model.packet.pages[0]).usualStyle)
      #expect(usual.size < 10, "most of the page is small, so its rows of 14 are far larger")
      let row = try #require(self.type("or longer", at: CGPoint(x: 430, y: 417), hand))
      #expect(row.size == 14 && row.look?.font == "Baskerville", "\(row.size) \(String(describing: row.look))")
      let title = try #require(self.type("Second copy", at: CGPoint(x: 470, y: 300), hand))
      #expect(title.size == 10, "\(title.size)")
    }
    // The two texts of a row that has nothing over or under it.
    try await withPaper(Papers.invoice()) { hand in
      let total = try #require(self.type("in dollars", at: CGPoint(x: 400, y: 406), hand))
      #expect(total.size == 15, "\(total.size)")
    }
  }

  @Test("Where something was whited out, the new words look like the old ones, also if they were bold")
  func overWhite() async throws {
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      let title = model.texts.words(on: page).prefix(5).map(\.area).reduce(CGRect.null) { $0.union($1) }
      var options = model.options
      options.cover = .paper
      model.setOptions(options)
      model.blackOut([Cover(area: title)], on: page.id)
      let note = try #require(self.type("Another title", at: CGPoint(x: title.minX + 4, y: 792 - title.midY), hand))
      #expect(note.look?.font == "Georgia-Bold" && abs(note.size - 20) < 0.6)
    }
  }

  @Test("What someone chose stays, and Match brings the look of the page back")
  func ownChoice() async throws {
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      model.choose(.text)
      var options = model.options
      options.text.size = 18
      model.setOptions(options)
      let large = try #require(self.type("Large", at: CGPoint(x: 420, y: 300), hand))
      #expect(large.size == 18 && large.look?.font == "Georgia")
      options = model.options
      options.text.matches = false
      model.setOptions(options)
      let plain = try #require(self.type("Plain", at: CGPoint(x: 420, y: 340), hand))
      #expect(plain.look == nil)
      let id = try #require(model.packet.pages[0].marks.last?.id)
      model.select(id)
      options = model.options
      #expect(!options.text.matches)
      options.text.matches = true
      model.setOptions(options)
      #expect(model.packet.pages[0][id]?.note?.look?.font == "Georgia" && model.packet.pages[0][id]?.note?.size == 11)
      hand.command("z")
      #expect(model.packet.pages[0][id]?.note?.look == nil)
      // Another colour is another colour, and the font stays.
      model.select(try #require(model.packet.pages[0].marks.first?.id))
      options = model.options
      options.text.colour = .rust
      model.setOptions(options)
      let first = try #require(model.packet.pages[0].marks.first)
      #expect(first.note?.look?.font == "Georgia" && first.note?.look?.colour == nil && first.ink == .pencil)
    }
  }

  @Test("Answers look like the form, and can be read in a copy")
  func answersLookLikeTheForm() async throws {
    var copy = Data()
    try await Desk.onRunLoop {
      let hand = Hand(engines: .real(Keeper(WorkInMemory(details: Engines.nora))))
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "form-\(UUID().uuidString).pdf")
      try Papers.form().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      let model = hand.model
      #expect(hand.wait(20) { model.headOffers.contains { $0.id == .fillIn } })
      let usual = try #require(model.allBlanks.first?.blank.look)
      #expect(usual.font != nil)
      model.useTheRest()
      model.hurry()
      #expect(hand.wait(10) { model.packet.pages[0].marks.count > 1 })
      let answers = model.packet.pages[0].marks.compactMap(\.answer)
      #expect(answers.allSatisfy { $0.look == usual })
      copy = try Export.data(for: model.packet.pages)
    }
    #expect(PDFDocument(data: copy)?.page(at: 0)?.string?.contains("Nora Ellis") == true)
  }

  @Test("A text can be bold, slanted, centred and on a ground, in any font, and all of it is in the copy and kept")
  func styles() async throws {
    var copy = Data()
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      @MainActor func change(_ work: (inout TextOptions) -> Void) {
        var options = model.options
        work(&options.text)
        model.setOptions(options)
      }
      _ = self.type("Wide words here\nshort", at: CGPoint(x: 380, y: 300), hand)
      let id = try #require(model.packet.pages[0].marks.last?.id)
      model.select(id)
      #expect(model.options.text.font == "Georgia" && model.options.text.matches && !model.options.text.isBold)
      hand.command("b")
      #expect(model.options.text.isBold && model.packet.pages[0][id]?.note?.look?.isBold == true)
      let wide = try #require(model.packet.pages[0][id]?.frame.width)
      change { $0.font = "Courier New" }
      #expect(model.options.text.font == "Courier New" && model.options.text.isBold && !model.options.text.matches)
      #expect(try #require(model.packet.pages[0][id]?.frame.width) > wide)
      change { $0.isItalic = true }
      change { $0.alignment = .right }
      change { $0.ground = .yellow }
      let note = try #require(model.packet.pages[0][id]?.note)
      #expect(note.alignment == .right && note.ground != nil)
      // The short line begins further right than the long one, and the caret knows it.
      let lines = note.letterPlaces.areas(of: 0..<note.text.utf16.count)
      #expect(lines.count == 2 && lines[1].minX > lines[0].minX + 20, "\(lines)")
      let kept = try JSONDecoder().decode(TextNote.self, from: JSONEncoder().encode(note))
      #expect(kept == note)
      copy = try Export.data(for: model.packet.pages)
      for _ in 0..<5 { hand.command("z") }
      #expect(model.packet.pages[0][id]?.note?.text == "Wide words here\nshort")
      #expect(
        model.packet.pages[0][id]?.note?.look?.isBold == nil && model.packet.pages[0][id]?.note?.alignment == .left)

      // What was chosen for a new text is meant for the next one too.
      model.select(nil)
      model.choose(.text)
      change { $0.isBold = true }
      let next = try #require(self.type("Next", at: CGPoint(x: 380, y: 400), hand))
      #expect(next.look?.font == "Georgia" && next.look?.isBold == true)
    }
    let text = PDFDocument(data: copy)?.page(at: 0)?.string ?? ""
    #expect(text.contains("Wide words here") && text.contains("short"))
  }

  @Test("Printed words can be changed in their place, and come back as they were if nobody changes them")
  func rewriting() async throws {
    var copy = Data()
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      hand.drag(from: hand.onPage(0, 90, 792 - 604), to: hand.onPage(0, 180, 792 - 604))
      #expect(model.canRewrite)
      model.switchMargin()
      hand.settle(0.3)
      #expect(hand.press("Edit text"))
      #expect(model.typedText == "The tenant pays the rent on the first day of month 2")
      let note = try #require(model.typedNote)
      #expect(note.look?.font == "Georgia" && abs(note.size - 11) < 0.1)
      // It stands where the print stood, to a fraction of a point.
      let words = model.texts.words(on: page).filter { abs($0.area.midY - 603) < 8 }
      let old = words.map(\.area).reduce(CGRect.null) { $0.union($1) }
      let new = note.letterPlaces.areas(of: 0..<note.text.utf16.count).reduce(CGRect.null) { $0.union($1) }
      #expect(
        abs(old.minX - new.minX) < 0.6 && abs(old.maxX - new.maxX) < 1.5 && abs(old.minY - new.minY) < 1,
        "\(old) \(new)")
      hand.press(.escape)
      #expect(model.packet.pages[0].marks.isEmpty, "nothing was changed, so nothing was done")

      hand.drag(from: hand.onPage(0, 90, 792 - 604), to: hand.onPage(0, 180, 792 - 604))
      hand.command("e", .shift)
      hand.command("a")
      hand.type("The owner pays the rent for month 2")
      hand.press(.escape)
      #expect(model.packet.pages[0].marks.count == 2 && model.packet.pages[0].marks[0].cover?.paper != nil)
      copy = try Export.data(for: model.packet.pages, searchableWith: VisionReader())
      _ = try CheckedCopy.make(of: model.packet.pages, hidden: .now(in: model.packet))

      // Two lines stay two lines, as far from each other as before.
      hand.drag(from: hand.onPage(0, 90, 792 - 544), to: hand.onPage(0, 180, 792 - 524))
      model.rewriteSelectedWords()
      #expect(model.typedText.split(separator: "\n").count == 2 || model.typedText.contains("month 5 The"))
      #expect(abs((model.typedNote?.pitch ?? 0) - 20) < 0.5)
      hand.press(.escape)
    }
    let text = PDFDocument(data: copy)?.page(at: 0)?.string ?? ""
    #expect(text.contains("owner pays") && !text.contains("first day of month 2"), "\(text)")
  }

  enum UndoneTyping: CaseIterable { case plain, afterALetter, fromFarAway, undone }

  /// The ways in which somebody comes back to the words that were there.
  @MainActor private static let waysBack: [(name: String, type: @MainActor (Hand, String) -> Void)] = [
    ("nothing typed", { _, _ in }),
    (
      "all of it at once",
      { hand, printed in
        hand.command("a")
        hand.type(printed)
      }
    ),
    (
      "all of it, letter by letter",
      { hand, printed in
        hand.command("a")
        for letter in printed { hand.type(String(letter)) }
      }
    ),
    (
      "nothing left in between",
      { hand, printed in
        hand.command("a")
        hand.press(.delete)
        hand.type(printed)
      }
    ),
    (
      "the last letter",
      { hand, printed in
        hand.press(.right, flags: .command)
        hand.press(.delete)
        hand.type(String(printed.suffix(1)))
      }
    ),
    (
      "a letter more, and a pause",
      { hand, _ in
        hand.press(.right, flags: .command)
        hand.type("5")
        hand.settle(1.3)
        hand.press(.delete)
      }
    ),
    (
      "a line break",
      { hand, printed in
        hand.press(.right, flags: .command)
        hand.press(.enter)
        #expect(hand.model.typedText == printed + "\n")
        hand.press(.delete)
      }
    ),
    (
      "bold and not bold",
      { hand, _ in
        hand.command("b")
        #expect(hand.model.typedNote?.look?.isBold == true)
        hand.command("b")
      }
    ),
  ]

  @Test("Whoever types the printed words again as they were has done nothing, in whatever steps and however it ends")
  func rewritingTheSame() async throws {
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      let words = model.texts.words(on: page)
      let cell = try #require(words.first { $0.text == "Twelve" }).area
      let next = try #require(words.first { $0.text == "Monday," }).area
      let place = hand.onPage(0, cell.midX, 792 - cell.midY)
      // Something that was done before, which is what Undo is about afterwards.
      let box = Mark.box(CGRect(x: 40, y: 40, width: 60, height: 30))
      model.add(box, to: page.id)
      let steps = model.packet.stepCount
      @MainActor func check(_ moment: Comment) {
        #expect(model.packet.pages[0].marks == [box] && model.packet.stepCount == steps, moment)
        #expect(!model.packet.canRedo, moment)
      }
      for way in Self.waysBack {
        model.choose(.editText)
        hand.click(place)
        #expect(model.typedText == "Twelve months")
        way.type(hand, "Twelve months")
        #expect(model.typedText == "Twelve months", "\(way.name)")
        hand.press(.escape)
        #expect(model.typing == nil)
        check("\(way.name)")
      }
      let ends: [(name: String, end: @MainActor () -> Void)] = [
        ("the next cell", { hand.click(hand.onPage(0, next.midX, 792 - next.midY)) }),
        ("another tool", { hand.model.press(.highlight) }),
      ]
      for end in ends {
        model.choose(.editText)
        hand.click(place)
        hand.command("a")
        for letter in "Twelve months" { hand.type(String(letter)) }
        end.end()
        #expect(model.packet.pages[0].marks.allSatisfy { $0.note?.text != "Twelve months" }, "\(end.name)")
        if model.typing != nil {
          #expect(model.typedText.hasPrefix("Monday,"))
          hand.press(.escape)
        }
        check("\(end.name)")
      }
      hand.command("z")
      #expect(model.packet.pages[0].marks.isEmpty, "one Undo takes back what was done before")
      hand.command("z", .shift)
      check("and Redo brings back that, and nothing of what was typed")
    }
  }

  @Test("What was undone down to the printed words comes back with Redo", arguments: UndoneTyping.allCases)
  func redoAfterThePrint(_ way: UndoneTyping) async throws {
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      for x in [100.0, 200] { model.add(.box(CGRect(x: x, y: 650, width: 40, height: 40)), to: page.id) }
      model.choose(.editText)
      let cell = try #require(model.texts.words(on: page).first { $0.text == "Twelve" }).area
      hand.click(hand.onPage(0, cell.midX, 792 - cell.midY))
      hand.command("a")
      hand.press(.right)
      if way == .afterALetter {
        hand.type("x")
        hand.press(.delete)
        hand.settle(1.3)
      }
      for letter in " and a day" { hand.type(String(letter)) }
      for _ in 0..<20 where model.typedText != "Twelve months" { hand.command("z") }
      #expect(model.typedText == "Twelve months" && model.packet.canRedo)
      if way == .fromFarAway {
        hand.scroll(hand.onPage(2, 0, 200).y - 200)
        hand.settle(0.5)
        #expect(hand.desk.scrolledTo.y > 1000)
      }
      let place = hand.desk.scrolledTo
      if way == .undone { hand.command("z") } else { hand.press(.escape) }
      hand.settle(0.5)
      #expect(model.typing == nil && model.packet.pages[0].marks.count == 2 && model.packet.stepCount == 2)
      #expect(abs(hand.desk.scrolledTo.y - place.y) < 1, "the paper stays where it is")
      hand.command("z", .shift)
      let text = try #require(model.packet.pages[0].marks.last?.note?.text)
      #expect(text.hasPrefix("Twelve months ") && model.packet.pages[0].marks.count == 4, "with the white under it")
      while model.packet.canRedo { hand.command("z", .shift) }
      #expect(model.packet.pages[0].marks.last?.note?.text == "Twelve months and a day")
      while model.packet.stepCount > 2 { hand.command("z") }
      #expect(model.packet.pages[0].marks.count == 2)
    }
  }

  @Test("One Undo takes back no more than one step, also after every word was deleted", arguments: [true, false])
  func undoingAfterDeletingAll(typesBefore: Bool) async throws {
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let cell = try #require(model.texts.words(on: model.packet.pages[0]).first { $0.text == "Twelve" }).area
      model.choose(.editText)
      hand.click(hand.onPage(0, cell.midX, 792 - cell.midY))
      hand.command("a")
      if typesBefore {
        for letter in "Thirteen months and a day" { hand.type(String(letter)) }
        hand.command("a")
      }
      hand.press(.delete)
      for letter in "Six" { hand.type(String(letter)) }
      let steps = model.packet.stepCount
      let typed = model.packet.pages[0].marks
      hand.command("z")
      #expect(model.packet.stepCount == steps - 1 && model.packet.canRedo)
      #expect(model.typing != nil && model.typedText.isEmpty, "the empty place, with the caret in it")
      for _ in 0..<20 where model.packet.canUndo { hand.command("z") }
      #expect(model.packet.pages[0].marks.isEmpty && model.typing == nil)
      while model.packet.canRedo { hand.command("z", .shift) }
      #expect(model.packet.pages[0].marks == typed)
    }
  }

  @Test("Undo right after the click brings the print back, and Redo doesn't put white over it")
  func undoingTheClick() async throws {
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let cell = try #require(model.texts.words(on: model.packet.pages[0]).first { $0.text == "Twelve" }).area
      let place = hand.onPage(0, cell.midX, 792 - cell.midY)
      model.choose(.editText)
      hand.click(place)
      hand.command("z")
      #expect(model.typing == nil && model.tool == .editText)
      #expect(model.packet.pages[0].marks.isEmpty && !model.packet.canUndo && !model.packet.canRedo)
      // Nobody types without a caret, and the next click begins as the first one did.
      hand.type("S")
      #expect(model.packet.pages[0].marks.isEmpty)
      hand.click(place)
      #expect(model.typedText == "Twelve months")
      // The page is moved and moved back meanwhile, which has nothing to do with the words.
      let ids = model.packet.pages.map(\.id)
      model.movePages([ids[2]], to: 1)
      hand.command("z")
      hand.press(.escape)
      if model.typing != nil { hand.press(.escape) }
      hand.command("z", .shift)
      #expect(model.packet.pages.map(\.id) != ids && model.packet.pages.allSatisfy(\.marks.isEmpty))
      #expect(!model.packet.canRedo)
    }
  }

  @Test("A copy that is made while the caret is in printed words that nobody has changed has the page as it was")
  func sendingUnchangedPrint() async throws {
    let paper = Papers.agreement()
    let before = PDFDocument(data: paper)?.page(at: 0)?.string
    try await withPaper(paper) { hand in
      let model = hand.model
      let cell = try #require(model.texts.words(on: model.packet.pages[0]).first { $0.text == "Twelve" }).area
      let place = hand.onPage(0, cell.midX, 792 - cell.midY)
      @MainActor func send() throws -> CheckedCopy {
        hand.command("s", .shift)
        #expect(hand.wait(40) { model.checked != nil })
        defer {
          model.leaveSheet()
          hand.settle(0.6)
        }
        return try #require(model.checked)
      }
      model.choose(.editText)
      hand.click(place)
      hand.command("a")
      for letter in "Twelve months" { hand.type(String(letter)) }
      let copy = try send()
      #expect(copy.pages[0].marks.isEmpty && PDFDocument(data: copy.data)?.page(at: 0)?.string == before)
      #expect(model.typing == nil && model.tool == .editText && !model.packet.canUndo)
      // A page that is dragged out goes in the same way.
      hand.click(place)
      #expect(model.typedText == "Twelve months")
      #expect(model.pagesAsSeen([model.packet.pages[0].id]).first?.marks.isEmpty == true)
      // What is different goes along, and typing goes on.
      hand.click(place)
      hand.command("a")
      hand.type("Six months")
      let other = try send()
      #expect(PDFDocument(data: other.data)?.page(at: 0)?.string?.contains("Six months") == true)
      #expect(model.typedText == "Six months")
    }
  }

  @Test("Words of a scan that are typed again as they were are the picture again")
  func rewritingTheSameOnAScan() async throws {
    try await withPaper(Scans.file([["Account 4471 0093 2258", "Nora Ellis lives at 14 Alder Lane"]])) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      model.texts.read(page)
      #expect(hand.wait(20) { model.texts.isRead(page) && model.texts.text(on: page) != nil })
      let word = try #require(model.texts.words(on: page).first { $0.text == "Alder" }).area
      model.choose(.editText)
      hand.click(hand.onPage(0, word.midX, page.size.height - word.midY))
      let printed = model.typedText
      #expect(printed.contains("Alder"))
      hand.command("a")
      for letter in printed { hand.type(String(letter)) }
      hand.press(.escape)
      #expect(model.packet.pages[0].marks.isEmpty && !model.packet.canUndo && !model.packet.canRedo)
    }
  }

  @Test("Bold, another size, colour or font for printed words is kept, also if no letter is different")
  func onlyTheLookOfPrint() async throws {
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let cell = try #require(model.texts.words(on: model.packet.pages[0]).first { $0.text == "Twelve" }).area
      let looks: [(name: String, choose: (inout TextOptions) -> Void)] = [
        ("bold", { $0.isBold = true }), ("size", { $0.size = 22 }), ("colour", { $0.colour = .rust }),
        ("font", { $0.font = "Georgia" }),
      ]
      for look in looks {
        model.choose(.editText)
        hand.click(hand.onPage(0, cell.midX, 792 - cell.midY))
        let printed = try #require(model.packet.pages[0].marks.last)
        var options = model.options
        look.choose(&options.text)
        model.setOptions(options)
        let chosen = try #require(model.packet.pages[0].marks.last)
        #expect(chosen != printed && chosen.note?.text == "Twelve months", "\(look.name)")
        hand.press(.escape)
        #expect(model.typing == nil && model.packet.pages[0].marks.last == chosen, "\(look.name)")
        while model.packet.canUndo { model.undo() }
        #expect(model.packet.pages[0].marks.isEmpty)
      }
    }
  }

  @Test("In a table Edit text takes the cell under the pointer, and the rest of its row stays as it was")
  func rewritingACell() async throws {
    var copy = Data()
    try await withPaper(Papers.agreement()) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      let text = try #require(model.texts.text(on: page))
      let cell = model.texts.words(on: page).filter { ["Twelve", "months"].contains($0.text) }
      #expect(cell.count == 2)
      let old = cell.map(\.area).reduce(CGRect.null) { $0.union($1) }
      let place = hand.onPage(0, old.midX, 792 - old.midY)
      model.choose(.editText)
      hand.click(place)
      #expect(model.typedText == "Twelve months")
      let note = try #require(model.typedNote)
      #expect(note.look?.font == "Baskerville" && abs(note.size - 14) < 0.1)
      let new = note.letterPlaces.areas(of: 0..<note.text.utf16.count).reduce(CGRect.null) { $0.union($1) }
      #expect(
        abs(old.minX - new.minX) < 0.6 && abs(old.maxX - new.maxX) < 1.5 && abs(old.minY - new.minY) < 1,
        "\(old) \(new)")
      hand.command("a")
      hand.type("Six months")
      hand.press(.escape)

      // Everything else on the page can still be selected.
      let all = 0..<text.count
      func words(_ said: String) -> [Substring] { said.split(whereSeparator: \.isWhitespace) }
      let left = words(text.text(of: all, except: model.packet.pages[0].blackAreas))
      #expect(left == words(text.text(of: all, except: [])).filter { $0 != "Twelve" && $0 != "months" })
      copy = try Export.data(for: model.packet.pages, searchableWith: VisionReader())

      // The label is a text of its own, with its own look, and so it is with a click right beside it.
      while model.packet.canUndo { model.undo() }
      let label = try #require(model.texts.words(on: page).first { $0.text == "For" }).area
      hand.click(hand.onPage(0, label.maxX + 2, 792 - label.midY))
      #expect(model.typedText == "For" && model.typedNote?.look?.font == "Baskerville-Italic")
      hand.press(.escape)

      // One text can't take the place of both, because that would close the gap between them.
      model.choose(nil)
      hand.drag(from: hand.onPage(0, label.minX + 1, 792 - label.midY), to: place)
      #expect(model.selectedText?.hasPrefix("For") == true && !model.canRewrite)
      hand.drag(from: hand.onPage(0, old.minX + 1, 792 - old.midY), to: place)
      #expect(model.canRewrite)
    }
    let said = PDFDocument(data: copy)?.page(at: 0)?.string ?? ""
    #expect(said.contains("For") && said.contains("Six months") && !said.contains("Twelve"), "\(said)")
  }

  @Test("Two cells that the file has as one word are two texts for Edit text, and one word for black and for copying")
  func rewritingBesideAnAmount() async throws {
    try await withPaper(Papers.statement()) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      let text = try #require(model.texts.text(on: page))
      let all = 0..<text.count
      #expect(text.text(of: all, except: []).contains("Rent− 1,480.00"), "that is how the file has it")
      let name = try #require(text.word(at: CGPoint(x: 140, y: 792 - 437), within: 2, except: []))
      let black = text.wordAreas(of: text.wholeWords(around: name), except: [])
      #expect(black.count == 1 && black[0].width > 350, "\(black)")
      model.choose(.editText)
      hand.click(hand.onPage(0, 140, 437))
      #expect(model.typedText == "Rent")
      #expect(model.typedNote?.look?.font == "AvenirNext-Regular" && model.typedNote?.size == 10.5)
      hand.command("a")
      hand.type("Flat")
      hand.press(.escape)
      let left = text.text(of: all, except: model.packet.pages[0].blackAreas)
      #expect(left.contains("− 1,480.00") && left.contains("12 Jan") && !left.contains("Rent"), "\(left)")
    }
  }

  @Test("With Edit text a double click takes a word and a triple click the line, and what is typed takes its place")
  func rewritingWithSeveralClicks() async throws {
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      let word = try #require(
        model.texts.words(on: model.packet.pages[0]).last { abs($0.area.midY - 603) < 8 && $0.text == "month" }
      ).area
      let line = "The tenant pays the rent on the first day of month 2"
      for (clicks, now) in [
        (2, line.replacingOccurrences(of: "month", with: "New")), (3, "New"),
      ] {
        model.choose(.editText)
        hand.click(hand.onPage(0, word.midX, 792 - word.midY), clicks: clicks)
        #expect(model.typedText == line && model.rewriting != nil)
        hand.type("New")
        hand.press(.escape)
        let marks = model.packet.pages[0].marks
        #expect(marks.count == 2 && marks.first?.isWhiteOut == true, "the print is gone under what was typed")
        #expect(marks.last?.note?.text == now)
        while model.packet.canUndo { model.undo() }
        #expect(model.packet.pages[0].marks.isEmpty)
      }
      // Asked for again while it is typed in, it goes on as it is.
      hand.click(hand.onPage(0, word.midX, 792 - word.midY))
      let mark = try #require(model.typing?.mark)
      model.editText(mark)
      #expect(model.packet.pages[0].marks.count == 2 && model.typing?.mark == mark && model.rewriting != nil)
    }
  }

  @Test("A line with a word under black or under paper isn't offered for editing, whichever of its words are selected")
  func rewritingBesideBlack() async throws {
    try await withPaper(font: "Georgia", bold: "Georgia-Bold", size: 11) { hand in
      let model = hand.model
      let page = model.packet.pages[0]
      @MainActor func selectLine() {
        model.choose(nil)
        hand.drag(from: hand.onPage(0, 90, 792 - 604), to: hand.onPage(0, 130, 792 - 604))
        #expect(model.hasSelectedWords)
      }
      let word = try #require(
        model.texts.words(on: page).last { abs($0.area.midY - 603) < 8 && $0.text == "month" })
      for cover in [Mark.blackout(word.area, text: "month"), .whiteOut(word.area, paper: .white)] {
        selectLine()
        #expect(model.canRewrite)
        #expect(hand.wait { hand.desk.margin.notes.contains { $0.kind == .chosen(canEdit: true) } })
        let (read, letters) = (
          try #require(model.texts.text(on: page)), try #require(model.selectedLetters.first).letters
        )
        model.add(cover, to: page.id)
        selectLine()
        #expect(!model.canRewrite)
        #expect(hand.wait { hand.desk.margin.notes.contains { $0.kind == .chosen(canEdit: false) } })
        #expect(!hand.desk.margin.notes.contains { $0.kind == .chosen(canEdit: true) })
        hand.command("e", .shift)
        model.rewriteSelectedWords()
        // Also asked for with the page as it was before.
        model.rewrite(letters, of: read, on: page)
        #expect(model.typing == nil && model.packet.pages[0].marks == [cover])
        hand.command("z")
        #expect(model.packet.pages[0].marks.isEmpty)
      }
      // Black on another line is no reason.
      model.add(.blackout(word.area.offsetBy(dx: 0, dy: -60), text: "x"), to: page.id)
      selectLine()
      #expect(model.canRewrite)
    }
  }
}
