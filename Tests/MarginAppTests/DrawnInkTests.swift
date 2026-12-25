import CoreGraphics
import CoreText
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// Whether the black lies on the words that were meant, by where their ink is on the drawn page. What PDFKit says about it
/// isn't asked here: where lines touch it takes them for one, and says of the first letters of the next one that they are
/// somewhere else.
@MainActor
@Suite("Ink on the drawn page", .serialized)
struct DrawnInkTests {
  /// Something printed in one go, as a program writes a line.
  struct Line: Sendable {
    var text: String
    var x: CGFloat
    var y: CGFloat
    var size: CGFloat
    var font: String
  }

  /// Every word is there once, so that one that was covered can be told from all others.
  nonisolated static let letter = [
    "We wrote to Ellis about Ågypj", "Mrs Young of Leeds", "and nobody else", "in", "Jeffrey paid 950 by cheque",
    "a key for Quigley, Žofie", "who left it there.",
  ]
  nonisolated static let allFonts = [
    "Helvetica", "Times-Roman", "ArialMT", "Verdana", "Georgia", "Courier", "HelveticaNeue", "Times-Italic",
  ]
  /// How far apart the lines are, for letters of one point.
  nonisolated static let allSpacings: [CGFloat] = [0.6, 0.7, 0.75, 0.8, 0.85, 0.9, 1, 1.1]
  /// All of it takes half a minute, so that is only done with MARGIN_STRESS.
  nonisolated static let fonts = Stress.isAsked ? allFonts : ["Helvetica", "Georgia", "Times-Italic"]
  nonisolated static let spacings = Stress.isAsked ? allSpacings : [0.6, 0.75, 0.9, 1]

  nonisolated static func letter(_ font: String, _ spacing: CGFloat, size: CGFloat = 12) -> [Line] {
    letter.enumerated().map {
      Line(text: $1, x: 72, y: 700 - CGFloat($0) * size * spacing, size: size, font: font)
    }
  }

  // MARK: The drawn page

  private static func set(_ line: Line, only word: NSRange? = nil) -> CTLine {
    func colour(_ gray: CGFloat) -> CGColor { CGColor(gray: gray, alpha: 1) }
    let text = NSMutableAttributedString(
      string: line.text,
      attributes: [
        .init(kCTFontAttributeName as String): CTFontCreateWithName(line.font as CFString, line.size, nil),
        .init(kCTForegroundColorAttributeName as String): colour(word == nil ? 0 : 1),
      ])
    if let word { text.addAttribute(.init(kCTForegroundColorAttributeName as String), value: colour(0), range: word) }
    return CTLineCreateWithAttributedString(text)
  }

  static func paper(_ lines: [Line]) throws -> Data { try papers([lines]) }

  static func papers(_ pages: [[Line]]) throws -> Data {
    try CoverDesk.drawn(
      pages.map { lines in
        { context in
          for line in lines {
            context.textPosition = CGPoint(x: line.x, y: line.y)
            CTLineDraw(set(line), context)
          }
        }
      })
  }

  /// A word with every place where it has ink, on the page as it lies in the file.
  struct Printed {
    let text: String
    let ink: [CGPoint]
    let middle: CGPoint
    let bounds: CGRect

    init(text: String, ink: [CGPoint], middle: CGPoint) {
      (self.text, self.ink, self.middle) = (text, ink, middle)
      let (x, y) = (ink.map(\.x), ink.map(\.y))
      let corner = CGPoint(x: x.min() ?? 0, y: y.min() ?? 0)
      bounds = CGRect(
        x: corner.x, y: corner.y, width: (x.max() ?? 0) - corner.x, height: (y.max() ?? 0) - corner.y)
    }

    /// How much of its ink is black.
    func share(under black: [CGRect]) -> CGFloat {
      let near = black.filter { $0.intersects(bounds) }.map { $0.insetBy(dx: -0.05, dy: -0.05) }
      guard !near.isEmpty else { return 0 }
      return CGFloat(ink.count { point in near.contains { $0.contains(point) } }) / CGFloat(max(ink.count, 1))
    }
  }

  private static func printed(_ lines: [Line]) throws -> [Printed] {
    try lines.flatMap { line in
      try PDFKitReader.words(in: line.text as NSString).map { range in
        let set = set(line, only: range)
        let (from, to) = (
          CTLineGetOffsetForStringIndex(set, range.location, nil),
          CTLineGetOffsetForStringIndex(set, range.upperBound, nil)
        )
        let around = CGRect(
          x: line.x + from - line.size, y: line.y - line.size, width: to - from + line.size * 2, height: line.size * 2.5
        )
        let scale: CGFloat = 4
        let (width, height) = (Int(around.width * scale), Int(around.height * scale))
        let context = try #require(
          CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setAllowsFontSmoothing(false)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -around.minX, y: -around.minY)
        context.textPosition = CGPoint(x: line.x, y: line.y)
        CTLineDraw(set, context)
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        // Where each piece of ink on a row begins and ends, and its middle. Black has straight sides, so that is all of it.
        var ink: [CGPoint] = []
        for row in 0..<height {
          let y = around.minY + (CGFloat(height - row) - 0.5) / scale
          var begin: Int?
          for column in 0...width {
            let isInk = column < width && pixels[row * width + column] < 170
            if isInk, begin == nil { begin = column }
            guard !isInk, let first = begin else { continue }
            begin = nil
            for x in [CGFloat(first), CGFloat(first + column) / 2, CGFloat(column)] {
              ink.append(CGPoint(x: around.minX + x / scale, y: y))
            }
          }
        }
        return Printed(
          text: (line.text as NSString).substring(with: range), ink: ink,
          middle: CGPoint(x: line.x + (from + to) / 2, y: line.y + line.size * 0.25))
      }
    }
  }

  // MARK: Judging

  struct Verdict {
    var tries = 0
    /// Ink of a word that was meant and isn't black.
    var open: [String] = []
    /// Words that nobody can read any more, and the app doesn't know about it. So it wouldn't look for them elsewhere.
    var unknown: [String] = []
    /// Words that weren't meant and can't be read any more, although their ink lies free of those that were.
    var beside: [String] = []

    static func + (one: Verdict, other: Verdict) -> Verdict {
      Verdict(
        tries: one.tries + other.tries, open: one.open + other.open, unknown: one.unknown + other.unknown,
        beside: one.beside + other.beside)
    }
  }

  private static func isSame(_ one: String, _ other: String) -> Bool { HeldText.plain(one) == HeldText.plain(other) }

  /// A page with these lines, lying in one of the four ways, and where its words have ink then.
  private func page(_ lines: [Line], turn: Int = 0) throws -> (page: Page, printed: [Printed]) {
    var packet = Packet(try SourceFile(contents: Self.paper(lines), from: URL(filePath: "/drawn.pdf")))
    let level = packet.pages[0]
    packet.turn([level.id], by: QuarterTurn(turn))
    let page = packet.pages[0]
    let move = level.fromFile.inverted().concatenating(page.fromFile)
    return (
      page,
      try Self.printed(lines).map { word in
        Printed(text: word.text, ink: word.ink.map { $0.applying(move) }, middle: word.middle.applying(move))
      }
    )
  }

  /// Covers each word by itself, everything from one to another, and each as it is offered on another page.
  ///
  /// - Parameter isText: A drag covers what a reader comes to between its ends. In a table it is what its frame holds.
  func judge(_ lines: [Line], turn: Int = 0, isText: Bool = true, steps: [Int] = [1, 4, 9]) async throws -> Verdict {
    let (page, printed) = try page(lines, turn: turn)
    let words = try await PDFKitReader().words(on: page)
    #expect(words.count == printed.count, "\(words.map(\.text))")
    var verdict = Verdict()
    func expect(_ meant: Set<Int>, _ how: String, _ covers: [Cover], isAllMeant: Bool = true) {
      verdict.tries += 1
      let black = covers.map(\.area)
      let known = covers.flatMap { ($0.text ?? "").split(whereSeparator: \.isWhitespace).map(String.init) }
      let near = meant.map { printed[$0].bounds }
      for index in printed.indices {
        let part = printed[index].share(under: black)
        let isKnown = known.contains { Self.isSame($0, printed[index].text) }
        if meant.contains(index), part < 1 {
          verdict.open.append("\(how): \(printed[index].text) \(Int(part * 100)) %")
        }
        guard part > 0.6 else { continue }
        if !isKnown { verdict.unknown.append("\(how): \(printed[index].text)") }
        if isAllMeant, !meant.contains(index), !near.contains(where: printed[index].bounds.intersects) {
          verdict.beside.append("\(how): \(printed[index].text)")
        }
      }
    }
    func drag(_ from: Int, _ to: Int) -> [Cover] {
      let (start, end) = (printed[from].middle, printed[to].middle)
      guard let first = WordRange.word(at: start, in: words, within: WordRange.near) else { return [] }
      return CoveringDrag(from: first, on: start, among: words)?.covers(to: end) ?? []
    }
    for index in printed.indices {
      let name = printed[index].text
      expect([index], "a click on \(name)", drag(index, index))
      for step in steps where index + step < printed.count {
        let last = index + step
        let meant = isText ? Set(index...last) : [index, last]
        expect(meant, "from \(name) to \(printed[last].text)", drag(index, last), isAllMeant: isText)
        expect(meant, "from \(printed[last].text) to \(name)", drag(last, index), isAllMeant: isText)
      }
      // As it is offered when the same was covered on another page.
      let hidden = try hidden(name)
      let places = hidden.places(on: page.id, in: words).filter { Self.isSame($0.said, name) }
      guard !places.isEmpty else { continue }
      expect([index], "\(name) elsewhere", places.flatMap(\.areas).map { Cover.over($0, text: name) })
    }
    return verdict
  }

  /// What is looked for because of some words that are black on a page of their own.
  private func hidden(_ words: String) throws -> Hidden {
    var packet = Packet(
      try SourceFile(contents: CoverDesk.pdf([[("Nothing", 72, 700)]]), from: URL(filePath: "/other.pdf")))
    try packet.add(.blackout(CGRect(x: 72, y: 500, width: 90, height: 12), text: words), to: packet.pages[0].id)
    return Hidden(in: packet)
  }

  private func hold(_ verdict: Verdict, _ sheet: String, besides most: Int = 0) {
    #expect(
      verdict.open.isEmpty, "\(sheet): \(verdict.open.count) open in \(verdict.tries) tries, \(verdict.open.prefix(4))")
    #expect(
      verdict.unknown.isEmpty, "\(sheet): \(verdict.unknown.count) hidden and unknown, \(verdict.unknown.prefix(4))")
    #expect(verdict.beside.count <= most, "\(sheet): \(verdict.beside.count) beside, \(verdict.beside.prefix(4))")
  }

  // MARK: The sheets

  @Test("What is said about the letters of a word is where its ink is", arguments: fonts, spacings)
  func places(_ font: String, _ spacing: CGFloat) async throws {
    let (page, printed) = try page(Self.letter(font, spacing))
    let words = try await PDFKitReader().words(on: page)
    for word in printed {
      let same = words.filter { Self.isSame($0.text, word.text) }
      let letters = try #require(same.first?.letters, "\(word.text)")
      let ink = word.bounds
      #expect(
        same.count == 1 && letters.insetBy(dx: -0.3, dy: -0.3).contains(ink), "\(word.text): \(letters), ink \(ink)")
      // Between two words there is a space, and PDFKit says the middle of that.
      #expect(ink.insetBy(dx: -2.5, dy: -1).contains(letters), "\(word.text): \(letters), ink \(ink)")
    }
  }

  @Test("Where lines touch", arguments: fonts, spacings)
  func touching(_ font: String, _ spacing: CGFloat) async throws {
    // Where the ink of two lines lies over each other, black over one of them now and then takes a word of the other one with
    // it, because it couldn't be read any more. That is seen before the hand lets go.
    hold(try await judge(Self.letter(font, spacing)), "\(font) \(spacing)", besides: spacing < 0.7 ? 4 : 0)
  }

  @Test("The same on a page that lies on its side", arguments: ["Helvetica", "Georgia"], [1, 2, 3])
  func onItsSide(_ font: String, _ turn: Int) async throws {
    hold(try await judge(Self.letter(font, 0.75), turn: turn), "\(font), turned \(turn) times")
  }

  /// Words of two sizes on a line, small print right under a heading, and a table with tight rows, written row by row and
  /// column by column.
  nonisolated static let sheets = ["two sizes", "under a heading", "rows", "columns"]

  nonisolated static func sheet(_ name: String, _ font: String) -> [Line] {
    switch name {
    case "two sizes":
      return [("Whitlock", "let the flat"), ("Moreno", "pays by June"), ("Ågypj", "has two keys")].enumerated()
        .flatMap { row, words -> [Line] in
          let y = 700 - CGFloat(row) * 15
          return [
            Line(text: words.0, x: 72, y: y, size: 18, font: font),
            Line(text: words.1, x: 190, y: y, size: 9, font: font),
          ]
        }
    case "under a heading":
      return [Line(text: "Whitlock Agency", x: 72, y: 700, size: 28, font: font)]
        + ["14 Alder Lane, Ottawa", "Tel. 5550104728", "Mrs Young of Leeds signs", "and nobody else"].enumerated().map {
          Line(text: $1, x: 72, y: 690 - CGFloat($0) * 7, size: 8, font: font)
        }
    default:
      let rows = [
        ["03.06.", "Rent Alder", "-950.00"], ["04.06.", "Gym Harbour", "-20.40"], ["05.06.", "Refund Ågypj", "14.10"],
        ["06.06.", "Salary June", "2100.00"], ["07.06.", "Quigley Shop", "-7.35"],
      ]
      let cells = rows.enumerated().flatMap { row, cells in
        cells.enumerated().map { column, text in
          (column, Line(text: text, x: [72, 150, 320][column], y: 700 - CGFloat(row) * 8.5, size: 10, font: font))
        }
      }
      return name == "rows"
        ? cells.map(\.1) : (0..<3).flatMap { column in cells.filter { $0.0 == column }.map(\.1) }
    }
  }

  @Test("Two sizes on a line, small print under a heading, and tables with tight rows", arguments: sheets, fonts)
  func sheet(_ name: String, _ font: String) async throws {
    hold(try await judge(Self.sheet(name, font), isText: false), "\(name) in \(font)")
  }

  // MARK: Tables

  /// Where a date and a sum stand beside a cell of several lines. A browser puts them in the middle, if nobody says
  /// otherwise.
  enum Beside: String, CaseIterable, Sendable { case top, middle, foot }

  /// Three bookings, row by row as a browser writes them. The second one is the one that is covered, and `count` lines long.
  nonisolated static func bookings(_ count: Int, _ spacing: CGFloat, _ beside: Beside, _ font: String) -> [Line] {
    let texts = [
      ["Card payment", "Bakery at the quay"],
      ["Transfer to Whitlock Ellis", "DE89 3704 0044 0532", "Rent of June, Ågypj"],
      ["Standing order", "Gym and pool"],
    ]
    let (days, sums) = (["02.06.", "03.06.", "05.06."], ["-4.20", "-950.00", "-61.10"])
    let size: CGFloat = 12
    var (lines, top): ([Line], CGFloat) = ([], 700)
    for row in 0..<3 {
      let text = row == 1 ? Array(texts[row].prefix(count)) : texts[row]
      let step = size * spacing
      let last = CGFloat(text.count - 1) * step
      let down: CGFloat = beside == .top ? 0 : beside == .middle ? last / 2 : last
      lines.append(Line(text: days[row], x: 72, y: top - down, size: size, font: font))
      for (index, words) in text.enumerated() {
        lines.append(Line(text: words, x: 140, y: top - CGFloat(index) * step, size: size, font: font))
      }
      lines.append(Line(text: sums[row], x: 420, y: top - down, size: size, font: font))
      top -= last + step + 12
    }
    return lines
  }

  /// Drags from each word to each other one, and along the second row at the height of each of its lines.
  func judgeTable(_ lines: [Line]) async throws -> (tries: Int, half: [String], open: [String], unknown: [String]) {
    let (page, printed) = try page(lines)
    let words = try await PDFKitReader().words(on: page)
    let row = printed.indices.filter { ["03.06.", "-950.00"].contains(printed[$0].text) }
    let heights = Set((row[0]...row[1]).map { printed[$0].middle.y }).sorted(by: >)
    let beside = [66, printed[row[1]].bounds.maxX + 8].flatMap { x in heights.map { CGPoint(x: x, y: $0) } }
    var (tries, half, open, unknown): (Int, [String], [String], [String]) = (0, [], [], [])
    func drag(_ from: Int, _ end: CGPoint, _ held: Set<Int>, _ way: String) {
      let start = printed[from].middle
      let covers = WordRange.word(at: start, in: words, within: WordRange.near)
        .flatMap { CoveringDrag(from: $0, on: start, among: words)?.covers(to: end) }
      let black = (covers ?? []).map(\.area)
      let known = (covers ?? []).flatMap { ($0.text ?? "").split(whereSeparator: \.isWhitespace).map(String.init) }
      let how = "from \(printed[from].text) to \(way)"
      tries += 1
      for (index, word) in printed.enumerated() {
        let part = black.contains(where: word.bounds.intersects) ? word.share(under: black) : 0
        if part > 0.03, part < 0.97 { half.append("\(how): \(word.text) \(Int(part * 100)) %") }
        // The words under the hand where it goes down and where it lets go are meant, whatever else is.
        if held.contains(index), part < 1 { open.append("\(how): \(word.text) \(Int(part * 100)) %") }
        if part > 0.03, !known.contains(where: { Self.isSame($0, word.text) }) {
          unknown.append("\(how): \(word.text) \(Int(part * 100)) %")
        }
      }
    }
    for from in printed.indices {
      for to in printed.indices { drag(from, printed[to].middle, [from, to], printed[to].text) }
      guard (row[0]...row[1]).contains(from) else { continue }
      for end in beside { drag(from, end, [from], "\(Int(end.x)), line \((heights.firstIndex(of: end.y) ?? 0) + 1)") }
    }
    return (tries, half, open, unknown)
  }

  @Test(
    "A drag over a table covers each word wholly or not at all, and those at both its ends", arguments: Beside.allCases,
    Stress.isAsked ? [1, 1.1, 1.2, 1.3, 1.4, 1.5, 1.6] : [1.2] as [CGFloat])
  func tables(_ beside: Beside, _ spacing: CGFloat) async throws {
    for font in Stress.isAsked ? Self.tableFonts : ["Helvetica"] {
      for count in Stress.isAsked ? [1, 2, 3] : [2] {
        let (tries, half, open, unknown) = try await judgeTable(Self.bookings(count, spacing, beside, font))
        let sheet = "\(font), \(count) lines \(spacing) apart, sums at the \(beside.rawValue)"
        #expect(half.isEmpty, "\(sheet): \(half.count) half covered in \(tries) drags, \(half.prefix(4))")
        #expect(open.isEmpty, "\(sheet): \(open.count) open in \(tries) drags, \(open.prefix(4))")
        #expect(unknown.isEmpty, "\(sheet): \(unknown.count) unknown in \(tries) drags, \(unknown.prefix(4))")
      }
    }
  }
  nonisolated static let tableFonts = ["Helvetica", "Times-Roman", "ArialMT"]

  /// What Find private marks there.
  nonisolated static let details = [
    "Tenant: Nora Ellis", "Born on 9 June 1994", "Phone: 5550104728", "Card 4417 1234 5678 9113",
    "nora.ellis@example.com", "Landlord: Mark Whitlock", "Signed in Leeds",
  ]

  @Test("What Find private covers on lines that touch", arguments: fonts, spacings)
  func privateDetails(_ font: String, _ spacing: CGFloat) async throws {
    let lines = Self.details.enumerated().map {
      Line(text: $1, x: 72, y: 700 - CGFloat($0) * 12 * spacing, size: 12, font: font)
    }
    let (page, printed) = try page(lines)
    let places = try await PrivateFinder.details(in: [page], with: PDFKitReader()).places(on: [page.id])
    var (said, open): (Set<String>, [String]) = ([], [])
    for place in places.map(\.place) {
      let black = place.areas.enumerated().map { index, area in
        let letters = place.letters.indices.contains(index) ? [place.letters[index]].filter { !$0.isNull } : []
        return WordRange.black(over: area, letters: letters, runsUp: place.runsUp)
      }
      for text in place.text.split(whereSeparator: \.isWhitespace).map(String.init) {
        said.insert(text)
        guard let word = printed.first(where: { $0.text.withoutLoosePunctuation == text.withoutLoosePunctuation })
        else {
          continue
        }
        let part = word.share(under: black)
        if part < 1 { open.append("\(place.text): \(text) \(Int(part * 100)) %") }
      }
    }
    #expect(open.isEmpty, "\(open)")
    for text in ["Nora", "Ellis", "5550104728", "4417", "9113", "nora.ellis@example.com", "Whitlock"] {
      #expect(said.contains(text), "\(text) isn't found among \(said.sorted())")
    }
  }

  @Test(
    "Black out there too, and the last look, on another page whose lines touch", arguments: ["Helvetica", "Georgia"],
    [0.6, 0.75, 0.9] as [CGFloat])
  func elsewhere(_ font: String, _ spacing: CGFloat) async throws {
    let lines = [
      "This is about the flat of", "Whitlock Ellis who left it", "in June and wrote to Ågypj", "but never to Mrs Young",
    ].enumerated().map { Line(text: $1, x: 72, y: 700 - CGFloat($0) * 12 * spacing, size: 12, font: font) }
    let desk = try CoverDesk(
      Self.papers([[Line(text: "Let to Whitlock Ellis in spring", x: 72, y: 700, size: 12, font: font)], lines]))
    let words = try await desk.words().map(\.area)
    try await desk.drag(
      from: CGPoint(x: words[2].midX, y: words[2].midY), to: CGPoint(x: words[3].midX, y: words[3].midY))
    #expect(desk.black == ["Whitlock Ellis"])
    // The second page by itself has no black, so the words of the copy are read by PDFKit too. It asks, and stops nothing.
    #expect(try await desk.question(only: 1)?.contains("“Whitlock Ellis”") == true)
    try await desk.coverWhatIsOffered()
    let black = desk.page(1).blackoutAreas
    for word in try Self.printed(lines) where ["Whitlock", "Ellis"].contains(word.text) {
      #expect(word.share(under: black) == 1, "\(word.text) under \(black)")
    }
    #expect(try await desk.question(only: 1) == nil)
    await desk.close()
  }
}
