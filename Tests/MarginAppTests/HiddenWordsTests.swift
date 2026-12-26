import CoreGraphics
import CoreText
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is looked for, on real pages: in cells, in letters that stand far apart, in scans and in the names of files. What
/// counts as a name is in `TellingTests`.
extension HiddenTests {
  @Test(
    "It is called by what was covered, and if only a part of it is left, by that part",
    arguments: [
      (
        "Nora Ellis, Senior Designer", "Signed for Nora Ellis in spring",
        "“Nora Ellis”, a part of what"
      ),
      ("Nora Ellis", "Ms Ellis has paid", "“Ellis”, a part of what you blacked out, can still be read on page 2."),
      ("Nora Ellis", "Signed for N. Ellis", "“N. Ellis”, a part of what you blacked out, can still be read on page 2."),
      (
        "Tenant: Nora Ellis, born 9 June 1994", "for Ellis, Nora",
        "“Nora Ellis” is blacked out, but can still be read on page 2."
      ),
      ("Account number 4417 1234 5678", "from 441712345678", "“4417 1234 5678” is blacked out, but can still be read"),
      (
        "Email: grace.young@mail.example", "to grace.young@mail.example",
        "“grace.young@mail.example” is blacked out, but can still"
      ),
      (
        "Passport AB 123 456", "AB 123 456 was checked", "“AB 123 456” is blacked out, but can still be read on page 2."
      ),
      (
        "Property: 12 High Street", "lives at 12 High Street now",
        "“12 High Street” is blacked out, but can still be read"
      ),
      (
        "12 Main Street, Springfield, IL 62704", "Write to 12 Main Street or call",
        "“12 Main Street” is blacked out, but can still be read on page 2."
      ),
      (
        "Calle Mayor 5, 28013 Madrid", "Write to Calle Mayor 5 or call",
        "“Calle Mayor 5” is blacked out, but can still be read on page 2."
      ),
      ("dismissed for theft", "was dismissed for theft", "“dismissed for theft” is blacked out, but can still be read"),
      (
        "Visa 4417 1234 5678 9113 04/28", "from 4417123456789113",
        "“4417123456789113”, a part of what you blacked out, can still be read on page 2."
      ),
      ("Last name: Hill", "Ms Hill has paid", "“Hill” is blacked out, but can still be read on page 2."),
      ("Surname: Green", "Ms Green has paid", "“Green” is blacked out, but can still be read on page 2."),
      (
        "First name: Grace          Last name: Hill", "Grace Hill has paid",
        "“Grace Hill” is blacked out, but can still be read on page 2."
      ),
      (
        "Nora Ellis and Olive Hart", "for Nora Ellis and Olive Hart",
        "Some things are blacked out, but can still be read on page 2."
      ),
    ])
  func isCalled(_ covered: String, _ other: String, _ message: String) async throws {
    let desk = try CoverDesk(covered, other)
    try await desk.dragLine()
    let question = try await desk.question()
    #expect(question?.hasPrefix(message) == true, "\(question ?? "nothing"), black: \(desk.black)")
    await desk.close()
  }

  @Test("Two people over their lines for signing are two people, and the words of a row belong to its cells")
  func cells() async throws {
    for (left, right) in [("Peter Miller", "Susan Clark"), ("Grace Young", "Mathematics"), ("Mark Wood", "Ottawa")] {
      let desk = try CoverDesk(
        CoverDesk.pdf([[(left, 72, 700), (right, 330, 700)], [("Signed for \(left) in spring", 72, 700)]]))
      try await desk.dragLine()
      #expect(try await desk.question()?.hasPrefix("“\(left)” is blacked out") == true, "\(desk.black)")
      await desk.close()
    }
  }

  @Test(
    "A name in letters that stand far apart is found where they don't", arguments: [1.5, 2, 3, 4, 6, 9] as [CGFloat])
  func spreadLetters(_ spacing: CGFloat) async throws {
    for name in ["NORA ELLIS", "GRACE YOUNG", "Nora Whitlock", "Mark Wood"] {
      let desk = try CoverDesk(name, "Signed for \(name.capitalized) in spring", spacing: spacing)
      try await desk.dragLine()
      #expect(try await desk.question() != nil, "\(desk.black)")
      await desk.close()
    }
  }

  @Test("If black lies on one half of a name, the other half is told, and nothing more once both are covered")
  func besideTheBlack() async throws {
    let desk = try CoverDesk("Let to Nora Ellis from May", "Signed for Nora Ellis in spring")
    try await desk.drag(from: CGPoint(x: 114, y: 704), to: CGPoint(x: 154, y: 704))
    #expect(desk.black == ["Nora Ellis"])
    try await desk.click("Nora", on: 1)
    let question = try await desk.question(only: nil)
    #expect(question?.hasPrefix("“Ellis”, a part of what") == true, "\(question ?? "nothing")")
    #expect(try await desk.question() != nil, "also if page 2 leaves by itself")
    try await desk.click("Ellis", on: 1)
    #expect(try await desk.question(only: nil) == nil)
    await desk.close()
  }

  /// - Parameter pitch: How wide a box is.
  private static func boxes(_ text: String, size: CGFloat, pitch: CGFloat, isCentred: Bool) throws -> CoverDesk {
    let page = "Signed by \(text) in spring"
    return try CoverDesk(
      CoverDesk.drawn([
        { context in
          for (index, letter) in text.enumerated() {
            let x = 72 + CGFloat(index) * pitch
            context.stroke(CGRect(x: x, y: 694, width: pitch, height: size * 1.6))
            let line = Self.line(String(letter), size: size)
            let room = isCentred ? (pitch - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2 : 2
            context.textPosition = CGPoint(x: x + room, y: 700)
            CTLineDraw(line, context)
          }
        },
        { context in
          context.textPosition = CGPoint(x: 72, y: 700)
          CTLineDraw(Self.line(page, size: 12), context)
        },
      ]))
  }

  private static func line(_ text: String, size: CGFloat) -> CTLine {
    let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
    return CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
  }

  @Test(
    "What a form has in boxes, one letter in each, is found where it is written as a word",
    arguments: ["Nora Whitlock", "NORA WHITLOCK", "Ellis", "5550104728", "4417123456789113"],
    [(12, 14.2), (10, 14.2), (10, 18), (9, 18), (12, 22), (14, 28), (8, 17)] as [(CGFloat, CGFloat)])
  func inBoxes(_ text: String, _ form: (size: CGFloat, pitch: CGFloat)) async throws {
    for isCentred in [true, false] {
      let pitch = min(form.pitch, 520 / CGFloat(text.count))
      let desk = try Self.boxes(text, size: form.size, pitch: pitch, isCentred: isCentred)
      try await desk.dragLine()
      #expect(try await desk.question() != nil, "\(desk.black)")
      await desk.close()
    }
  }

  @Test(
    "Single digits in the cells of a table are no number", arguments: [28, 36, 60] as [CGFloat],
    [9, 10, 11] as [CGFloat])
  func digitsInCells(_ column: CGFloat, _ size: CGFloat) async throws {
    let desk = try Self.boxes("31425", size: size, pitch: column, isCentred: true)
    try await desk.dragLine()
    #expect(try await desk.question() == nil, "\(desk.black)")
    #expect(desk.black.first?.split(whereSeparator: \.isWhitespace).count == 5)
    await desk.close()
  }

  @Test("Letters of a line belong together if they stand in boxes, and in no other case")
  func cellsAndBoxes() {
    func text(_ words: [(String, CGFloat, CGFloat)], upright: Bool = false) -> String {
      words.map { word, x, y in
        let area = CGRect(x: x, y: y, width: CGFloat(word.count) * 6, height: 12)
        return FoundWord(word, in: upright ? CGRect(x: -area.maxY, y: area.minX, width: 12, height: area.width) : area)
      }.inCells
    }
    func row(_ letters: String, every pitch: CGFloat, y: CGFloat = 0) -> [(String, CGFloat, CGFloat)] {
      letters.enumerated().filter { $1 != " " }.map { (String($1), CGFloat($0) * pitch, y) }
    }
    #expect(
      text(row("5550104728", every: 18)) == "5550104728"
        && text(row("5550104728", every: 18), upright: true) == "5550104728")
    #expect(text(row("Mark Wood", every: 20)) == "Mark Wood")
    #expect(text(row("55501", every: 18) + row("04728", every: 18, y: -20)) == "55501\n04728")
    // Two letters that were read as one word.
    #expect(text([("N", 0, 0), ("or", 24, 0), ("a", 54, 0), ("h", 72, 0), ("s", 90, 0)]) == "Norahs")
    // A few marks beside each other, the columns of a table, and amounts of which some have one digit.
    #expect(text(row("314", every: 18)) == "3 1 4")
    #expect(text(row("2132", every: 20)) == "2\t1\t3\t2" && text(row("213212", every: 30)) == "2\t1\t3\t2\t1\t2")
    #expect(text([("3", 0, 0), ("1", 22, 0), ("4", 57, 0), ("1", 75, 0), ("5", 110, 0)]).contains("\t"))
    #expect(
      text([("12", 0, 0), ("3", 22, 0), ("40", 44, 0), ("1", 66, 0), ("5", 88, 0)]).split(
        whereSeparator: \.isWhitespace
      ).count == 5)
    // The groups of a date.
    let date = zip("09061994", [0, 18, 44, 62, 88, 106, 124, 142] as [CGFloat]).map { (String($0), $1, CGFloat(0)) }
    #expect(text(date) == "09 06 1994")
  }

  @Test("A name in two lines of a cell is found, whichever of the pages has it so", arguments: [false, true])
  func linesOfACell(_ isScan: Bool) async throws {
    func table(_ first: String, _ second: String) -> [CoverDesk.Print] {
      [
        ("Tenant", 72, 740), ("What for", 180, 740), ("Paid", 330, 740), (first, 72, 700),
        ("Rent for the month", 180, 700), ("1 May", 330, 700), (second, 72, 686), ("of May and heating", 180, 686),
        ("in cash", 330, 686),
      ]
    }
    let sentence: [CoverDesk.Print] = [("Signed for Nora Ellis in spring", 72, 700)]
    let desk = try CoverDesk(CoverDesk.pdf([table("Nora", "Ellis"), sentence], isScan: isScan))
    try await desk.dragLine(at: 700, to: 110)
    try await desk.dragLine(at: 686, to: 110)
    #expect(try await desk.question(only: nil)?.contains("“Nora Ellis”") == true, "\(desk.black)")
    await desk.close()
    let other = try CoverDesk(
      CoverDesk.pdf([[("Nora Ellermann", 72, 700)], table("Nora Eller-", "mann")], isScan: isScan))
    try await other.dragLine()
    #expect(try await other.question() != nil)
    await other.close()
  }

  @Test(
    "The name of a file says nothing of a number, an address or a person, however much was covered with it",
    arguments: [
      ("Account 4417 1234 5678", "Statement 441712345678", "Statement"),
      ("Email grace.young@mail.example", "Letter to grace.young@mail.example", "Letter"),
      ("Date of birth 9 June 1994", "Born 9 June 1994", "Born"), ("N O R A   E L L I S", "Nora Ellis CV", "CV"),
      ("Nora Ellis          Toronto          Paid", "Nora Ellis lease", "Lease"),
      ("Smith", "The Smiths lease", "The lease"),
      ("Sean O’Brien", "Lease OBrien", "Lease"), ("12 High Street", "12 High Street lease", "Lease"),
      ("Anna Smith-Jones", "Lease Jones", "Lease"),
    ])
  func namesOfFiles(_ covered: String, _ name: String, _ clean: String) async throws {
    let desk = try CoverDesk(covered, "Nothing", name: name)
    try await desk.dragLine()
    #expect(try await desk.question() == nil)
    let hidden = Hidden.now(in: desk.model.packet)
    #expect(hidden.cleaned(name, orElse: "Document").text == clean, "\(desk.black)")
    await desk.close()
  }

  @Test(
    "Each part of a covered name goes out of the name of a file, also a word that everybody uses",
    arguments: [
      ("Grace Young", "Young lease", "Lease"), ("Grace Young", "young_grace lease", "lease"),
      ("Grace Young", "Lease Ms Young", "Lease Ms"), ("Bill Page", "Page 2 of lease", "2 of lease"),
      ("April Summers", "Statement April 2026", "Statement 2026"), ("April Summers", "AprilSummers2026", "2026"),
      ("48 Ridge Road", "48 Ridge Road lease", "Lease"), ("Bill Gross", "Lease Bill Gross", "Lease"),
      ("Signed: N.Ellis", "Ellis lease", "Lease"),
    ])
  func everydayWordsInNames(_ covered: String, _ name: String, _ clean: String) throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
    try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: covered), to: packet.pages[0].id)
    #expect(Hidden.now(in: packet).cleaned(name, orElse: "Document").text == clean)
  }

  @Test("*Length 12* is written in every file, so it is only looked for on the pages")
  func isNoInstruction() async throws {
    #expect(
      !HeldText(.init(asItStands: "Length 12")).isDistinct && HeldText(.init(asItStands: "12 High Street")).isDistinct)
    let desk = try CoverDesk("Length 1", "Length 1 is the other one")
    try await desk.dragLine()
    #expect(try await desk.question()?.contains("“Length 1”") == true)
    await desk.close()
  }

  @Test("Numbers under each other are told one by one, by their own names")
  func column() throws {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"], ["x"]]), from: URL(filePath: "/x.pdf")))
    for (index, text) in ["046 454 286", "123 456 782", "012 345 674"].enumerated() {
      let area = CGRect(x: 50, y: 90 - CGFloat(index) * 20, width: 90, height: 18)
      try packet.add(.blackout(area, text: text), to: packet.pages[0].id)
    }
    let words = "Deducted for 123 456 782 in May".split(separator: " ").enumerated().map {
      FoundWord(String($1), in: CGRect(x: CGFloat($0) * 60, y: 300, width: 50, height: 12))
    }
    let places = Hidden.now(in: packet).places(on: packet.pages[1].id, among: words).withoutPartsOfOthers
    #expect(places.map(\.text) == ["123 456 782"])
  }

  // MARK: What is a part of something else

  @Test(
    "A part of something that was covered too says nothing new, whoever covered it, wherever, and in whatever order",
    arguments: [
      ("GRACE M YOUNG", "Young", "Young savers get more"), ("Grace Young", "YOUNG, GRACE", "The Young Vic"),
      ("Grace Young", "Grace Anne Young", "Anne has paid"), ("Ignatius Holloway", "Holloway-Nakamura", "Ms Nakamura"),
      ("AB 123 456 789", "123 456 789", "AB 12"), ("9 June 1994", "June 9, 1994", "in 1994"),
      ("88 Juniper Court", "Juniper Court", "the juniper"), ("AB 123 456", "123456", "AB rules"),
    ])
  func partsSayNothingNew(_ whole: String, _ part: String, _ quiet: String) throws {
    for texts in [[whole, part], [part, whole]] {
      var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"], ["x"]]), from: URL(filePath: "/x.pdf")))
      let pages = packet.pages.map(\.id)
      for (text, page) in zip(texts, pages) {
        try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: text), to: page)
      }
      let words = quiet.split(separator: " ").enumerated().map {
        FoundWord(String($1), in: CGRect(x: CGFloat($0) * 60, y: 300, width: 50, height: 12))
      }
      let hidden = Hidden.now(in: packet)
      #expect(hidden.words.count == 1, "\(hidden.words.map(\.text))")
      #expect(hidden.places(on: pages[1], among: words).isEmpty)
      // Nothing is offered either for the part by itself.
      let index = texts[0] == part ? 0 : 1
      var own = Hidden(in: packet, under: [try #require(packet.pages[index].marks.first).id])
      own.sort(Telling.wordsNow(in: own.texts))
      #expect(own.places(on: pages[1], among: words).isEmpty)
    }
  }

  @Test("The offer says what it is about: up to two things by their names, the longest first, and how many more")
  func offerNamesThings() async throws {
    let page: [CoverDesk.Print] = [
      ("GRACE M YOUNG", 72, 700), ("88 JUNIPER COURT APT 4B", 72, 684), ("MAPLEWOOD OH 43999", 72, 668),
    ]
    let desk = try CoverDesk(
      CoverDesk.pdf([page, [("Young, Grace, of Maplewood, at 88 Juniper Court", 72, 700)]]))
    try await desk.drag(from: CGPoint(x: 66, y: 705), to: CGPoint(x: 560, y: 672))
    try await desk.until("the offer") { desk.model.isSaid(SameElsewhere.id) }
    #expect(
      desk.model.message?.title == "“88 JUNIPER COURT”, “GRACE M YOUNG” and 1 more are in 3 more places.",
      "\(desk.model.message?.detail ?? "")")
    await desk.close()
    let long = Words.current.elsewhere.onPage(["GB29 NWBK 6016 1331 9268 19, held at the branch", "Nora Ellis"], 2)
    #expect(long == "“GB29 NWBK 6016…at the branch” and “Nora Ellis” are on page 2 too.")
  }

  @Test("The end of a number that somebody covered by itself is told as well, whatever else is covered")
  func endOfANumber() throws {
    for texts in [["4417", "4000 1234 5678 4417"], ["Card 4000 1234 5678 4417", "4417"]] {
      var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"]]), from: URL(filePath: "/x.pdf")))
      for text in texts {
        try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: text), to: packet.pages[0].id)
      }
      let words = "Paid with the card that ends in 4417".split(separator: " ").enumerated().map {
        FoundWord(String($1), in: CGRect(x: CGFloat($0) * 60, y: 300, width: 50, height: 12))
      }
      #expect(Hidden.now(in: packet).places(on: packet.pages[0].id, among: words).map(\.text) == ["4417"])
    }
  }

  // MARK: Whoever covers all that is offered has nothing left to look at

  /// A page that says something in every way, and each word of it by itself as well, as a shop or a product is called.
  private func covering(_ covered: String, _ lines: [String]) throws -> [String] {
    var packet = Packet(try SourceFile(contents: HiddenDesk.pdf([["x"], ["x"]]), from: URL(filePath: "/x.pdf")))
    let (first, second) = (packet.pages[0].id, packet.pages[1].id)
    let alone = covered.split { !$0.isLetter && !$0.isNumber }.flatMap {
      ["\($0.capitalized) savers", "A \($0) for all"]
    }
    let words = (lines + alone).enumerated().flatMap { number, line in
      line.split(whereSeparator: \.isWhitespace).enumerated().map { index, word in
        let place = CGPoint(x: 20 + CGFloat(index) * 44, y: 770 - CGFloat(number) * 14)
        return FoundWord(String(word), in: CGRect(origin: place, size: CGSize(width: 40, height: 10)))
      }
    }
    try packet.add(.blackout(CGRect(x: 50, y: 50, width: 90, height: 20), text: covered), to: first)
    func open() -> [MarginCore.LastLook.Place] {
      let black = packet.pages[1].blackAreas
      return Hidden.now(in: packet).places(on: second, among: words).filter { place in
        !place.areas.allSatisfy { area in black.contains { $0.hidesPart(of: area) } }
      }
    }
    for place in open() {
      // As *Black out there too* does: what stands on one line is one area.
      for line in Dictionary(grouping: place.areas, by: \.minY).values {
        let area = line.reduce(CGRect.null) { $0.union($1) }
        let text = words.filter { area.hidesPart(of: $0.area) }.map(\.text).joined(separator: " ")
        try packet.add(.blackout(area.insetBy(dx: -1, dy: -1), text: text), to: second)
      }
    }
    return open().map { "\($0.said) (\($0.text))" }
  }

  @Test(
    "After covering all that is offered nothing is left, whatever was covered", arguments: TellingTests.table.indices)
  func endsAfterOnce(_ row: Int) throws {
    let (covered, told, quiet) = TellingTests.table[row]
    let left = try covering(covered, told + quiet)
    #expect(left == [], "\(covered): \(left)")
  }

  @Test("The same for names, in every way they are written", arguments: TellingTests.names)
  func endsAfterOnceForNames(_ name: String) throws {
    let words = name.split(separator: " ").map(String.init)
    let turned = words.count > 1 ? "\(words[words.count - 1]), \(words.dropLast().joined(separator: " "))" : name
    let last = words[words.count - 1]
    let lines = ["Dear Ms. \(last),", name.uppercased(), "\(turned) 12.50", "\(last)'s Bakery", "\(name)’s lease"]
    for covered in [name, "Tenant: \(name), born 9 June 1994"] {
      let left = try covering(covered, lines)
      #expect(left == [], "\(covered): \(left)")
    }
  }

  /// Papers as people have them. What is dragged over is given by the first and the last height of the drag.
  nonisolated static let papers:
    [(name: String, pages: [[(String, Double, Double)]], drags: [(Double, Double, Double)])] = [
      (
        "a statement with a letter and a table",
        [
          [
            ("GRACE M YOUNG", 72, 700), ("88 JUNIPER COURT APT 4B", 72, 684), ("MAPLEWOOD OH 43999", 72, 668),
            ("Dear Ms. Young,", 72, 620), ("Thank you for being with Maplewood Savings, Grace.", 72, 600),
            ("Account number 0417552986", 72, 560),
          ],
          [
            ("12 May", 72, 700), ("YOUNG'S BAKERY", 160, 700), ("18.20", 400, 700), ("13 May", 72, 680),
            ("Transfer from YOUNG GRACE", 160, 680), ("120.00", 400, 680), ("14 May", 72, 660),
            ("88 GRILL MAPLEWOOD", 160, 660), ("31.50", 400, 660), ("Account ending 2986", 72, 600),
          ],
          [
            ("Young savers get more. Ask at 88 Main Street.", 72, 700), ("Grace Period for cards: 21 days", 72, 680),
            ("Account 0417 5529 86, Grace Marie Young", 72, 640),
          ],
        ], [(705, 66, 672), (564, 66, 564)]
      ),
      (
        "a lease with signatures",
        [
          [
            ("Tenant", 72, 700), ("Daniel O'Rourke", 160, 700), ("14 March 1988", 300, 700), ("555 010 4417", 420, 700),
            ("The home is let to Daniel P. O'Rourke for one year.", 72, 640),
          ],
          [
            ("Daniel O'Rourke", 72, 300), ("Tenant", 72, 284), ("DANIEL P. O'ROURKE", 72, 268),
            ("D. O'Rourke, born March 14, 1988, phone 555-010-4417", 72, 200), ("O'Rourke's Bar is next door", 72, 180),
          ],
        ], [(704, 66, 704)]
      ),
      (
        "a letter with an address, and a form",
        [
          [
            ("Mark Wood", 72, 700), ("Flat 9, 12 Harbour Street", 72, 684), ("London SW1A 9ZZ", 72, 668),
            ("Dear Mr Wood", 72, 620), ("the floor is made of wood from Harbour Mills", 72, 600),
          ],
          [
            ("Family name", 72, 700), ("Wood", 200, 700), ("First name", 72, 680), ("Mark", 200, 680),
            ("Postcode", 72, 660), ("SW1A 9ZZ", 200, 660), ("Mark the box if you live in London", 72, 600),
            ("Harbour Street 12", 200, 640), ("Mr M. Wood", 72, 560),
          ],
        ], [(705, 66, 672)]
      ),
    ]

  @Test(
    "After covering all that is offered the last look is calm, on papers as people have them", arguments: papers.indices
  )
  func endsAfterOnceOnPapers(_ index: Int) async throws {
    let paper = Self.papers[index]
    for (from, left, to) in paper.drags {
      let desk = try CoverDesk(
        CoverDesk.pdf(paper.pages.map { $0.map { ($0.0, CGFloat($0.1), CGFloat($0.2)) } }))
      try await desk.drag(from: CGPoint(x: left, y: from), to: CGPoint(x: 560, y: to))
      try await desk.coverWhatIsOffered()
      let left = try await desk.open()
      #expect(left == [], "\(paper.name): \(left), \(desk.black)")
      #expect(try await desk.question(only: nil) == nil, "\(paper.name)")
      #expect(!desk.model.isSaid(SameElsewhere.id))
      await desk.close()
    }
  }
}
