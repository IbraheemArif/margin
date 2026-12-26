import CoreGraphics
import Foundation
import PDFKit
import Testing

@testable import MarginCore

/// Selecting what is printed on a page.
struct PrintedTextTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  /// Lines of 12 pt print, each at its place.
  private func page(_ lines: [(String, x: CGFloat, y: CGFloat)], _ entries: String = "") throws
    -> Page
  {
    let content = lines.map { "BT /F1 12 Tf \($0.x) \($0.y) Td (\($0.0)) Tj ET" }
    let pdf = RawPDF.page(
      "/MediaBox [0 0 612 792] \(entries)", content: content.joined(separator: " "))
    return Packet(try folder.open(pdf.data, as: "lines.pdf")).pages[0]
  }

  /// Reads a page the way the app's own reader does.
  static func words(on page: Page) -> [PrintedText.Word] {
    guard let (file, index) = page.source else { return [] }
    return file.withPage(index) { content in
      let text = (content.string ?? "") as NSString
      var (words, last, line, start) = ([PrintedText.Word](), CGRect.null, 0, 0)
      while start < text.length {
        let space = text.rangeOfCharacter(
          from: .whitespacesAndNewlines,
          range: NSRange(location: start, length: text.length - start))
        let end = space.location == NSNotFound ? text.length : space.location
        let range = NSRange(location: start, length: end - start)
        if let box = content.selection(for: range)?.bounds(for: content), !box.isEmpty {
          if !last.isNull, box.midY < last.minY || box.midY > last.maxY || box.minX < last.minX {
            line += 1
          }
          last = box
          words.append(
            .init(text.substring(with: range), in: box.applying(page.fromFile), line: line))
        }
        start = end + 1
      }
      return words
    } ?? []
  }

  private func text(_ page: Page) -> PrintedText { PrintedText(Self.words(on: page), on: page) }

  private static let paragraph: [(String, x: CGFloat, y: CGFloat)] = [
    ("Edith lets the home to Nora Ellis, who will live there as", 72, 700),
    ("though it were her own. The deposit equals the rent of one", 72, 685),
    ("month.", 72, 670), ("Music may be played until nine.", 72, 640),
  ]

  @Test("Letters that were found in the text of the page are the same ones here, wherever they stand")
  func lettersOfTheSource() throws {
    // Two words in one place, one that has no place, and one in a field.
    let area = CGRect(x: 50, y: 100, width: 40, height: 12)
    let words: [PrintedText.Word] = [
      .init("Nora", in: area, line: 0, source: SourceLetters(3..<7)),
      .init("lost", in: .zero, line: 0, source: SourceLetters(8..<12)),
      .init("Ellis", in: area, line: 1, source: SourceLetters(14..<19)),
      .init("Olive", in: area, line: 2, source: SourceLetters(0..<5, isInField: true)),
    ]
    let text = PrintedText(words, on: try page([]))
    func said(_ range: Range<Int>, isInField: Bool = false) -> String? {
      text.letters(of: SourceLetters(range, isInField: isInField)).map { text.text(of: $0, except: []) }
    }
    #expect(said(3..<7) == "Nora" && said(4..<6) == "or" && said(14..<19) == "Ellis")
    #expect(said(5..<16)?.split(whereSeparator: \.isWhitespace) == ["ra", "El"])
    #expect(said(8..<12) == nil && said(0..<3) == nil && said(19..<30) == nil)
    #expect(said(0..<5, isInField: true) == "Olive" && said(14..<19, isInField: true) == nil)
  }

  @Test func lettersAreWhereThePageHasThem() throws {
    let page = try page(Self.paragraph)
    let text = text(page)
    let (file, _) = try #require(page.source)
    let all = text.text as NSString
    for (word, count) in [("Nora", 4), ("deposit", 7)] {
      let range = all.range(of: word)
      for letter in 0..<count {
        let caret = text.caret(before: range.location + letter)
        let real = try #require(
          file.withPage(0) { content in
            let place = (content.string ?? "" as String) as NSString
            return content.selection(
              for: NSRange(location: place.range(of: word).location + letter, length: 1))?
              .bounds(for: content)
          } ?? nil)
        #expect(abs(caret.midX - real.minX) < 0.01 && abs(caret.midY - real.midY) < 0.01)
        // A click on the left half of a letter is before it, and on the right half after it.
        let left = CGPoint(x: real.minX + real.width * 0.3, y: real.midY)
        let right = CGPoint(x: real.minX + real.width * 0.7, y: real.midY)
        #expect(text.index(at: left) == range.location + letter)
        #expect(text.index(at: right) == range.location + letter + 1)
      }
    }
  }

  @Test func aParagraphIsCopiedAsOnePiece() throws {
    let text = text(try page(Self.paragraph))
    #expect(
      text.text
        == "Edith lets the home to Nora Ellis, who will live there as though it were her own. "
        + "The deposit equals the rent of one month.\nMusic may be played until nine.")
  }

  @Test(arguments: [
    (["Nora Ellis", "22 Quill Street, Floor 2", "Port Ellery", "PE4 7LN"], "\n"),
    (["1. The rent is due on the first day of each month, also if", "2. The cat may stay."], "\n"),
    (
      ["• The rent is due on the first day of every month, always,", "and it is paid in one go."],
      " "
    ),
    (
      [
        "The rent is due on the first day of every month, in twenty-",
        "four parts, and never late.",
      ], ""
    ),
    (
      [
        "The rent is due on the first day.",
        "The storage room is the second on the left of the hall.",
      ], "\n"
    ),
  ]) func linesAreJoinedOnlyWhereASentenceGoesOn(_ lines: [String], _ joint: String) throws {
    let page = try page(lines.enumerated().map { ($1.latin, 72, 700 - CGFloat($0) * 14) })
    let words = Self.words(on: page).map { word in
      // A font without a list of its letters can't write this sign.
      PrintedText.Word(word.text == "*" ? "•" : word.text, in: word.area, line: word.line)
    }
    let text = PrintedText(words, on: page)
    #expect(text.text(of: 0..<text.count, except: []) == lines.joined(separator: joint))
  }

  @Test func columnsAreReadOneAfterTheOther() throws {
    let left = ["Edith lets the home to Nora", "who will live there and look", "after it."]
    let right = ["Music may be played until nine", "in the evening, and the door", "is locked."]
    let page = try page(
      left.enumerated().map { ($1, 72, 700 - CGFloat($0) * 14) }
        // A little lower, as columns often are.
        + right.enumerated().map { ($1, 320, 697 - CGFloat($0) * 14) })
    let text = text(page)
    let all = text.text as NSString
    let (end, start) = (all.range(of: "after it."), all.range(of: "Music"))
    #expect(end.upperBound + 1 == start.location)
    // Level with the last line of the left column, but in the right one.
    let place = text.index(at: CGPoint(x: 330, y: 672))
    #expect(place > start.location && all.substring(from: place).hasPrefix("locked.") == false)
    #expect(all.range(of: "is locked.").location <= place)
    let across = text.areas(of: end.location..<start.upperBound, except: [])
    #expect(across.count == 2 && across[0].maxX < 320 && across[1].minX >= 319)
  }

  @Test func theSelectionIsOneAreaForEachLine() throws {
    let text = text(try page(Self.paragraph))
    let areas = text.areas(of: 6..<70, except: [])
    #expect(areas.count == 2)
    #expect(
      areas[0].minX > 72 && abs(areas[1].minX - 72) < 0.5 && areas[0].minY > areas[1].maxY - 1)
    #expect(text.areas(of: 5..<5, except: []).isEmpty && text.areas(of: 0..<9_999, except: []).count == 4)
  }

  @Test func wordsAndLinesAreFoundAroundAPlace() throws {
    let text = text(try page([("Pay $1,940 to E. Whitlock (her), month's end.", 72, 700)]))
    let all = text.text as NSString
    func word(_ place: String, _ offset: Int = 0) -> String {
      let range = text.word(around: all.range(of: place).location + offset)
      return all.substring(with: NSRange(range))
    }
    #expect(word("Whitlock", 3) == "Whitlock" && word("her", 1) == "her")
    #expect(word("month", 2) == "month’s")
    #expect(word("Whitlock", 8) == "Whitlock", "after its last letter")
    #expect(word("(") == "(" && word("end.", 3) == ".")
    #expect(text.line(around: 12) == 0..<text.count)
    #expect(text.word(around: 9_999).upperBound == text.count)
  }

  @Test func theKeyboardGoesFromPlaceToPlace() throws {
    let text = text(try page(Self.paragraph))
    let all = text.text as NSString
    let nora = all.range(of: "Nora")
    #expect(text.index(from: nora.location, forward: true, byWord: false) == nora.location + 1)
    #expect(text.index(from: nora.location, forward: true, byWord: true) == nora.upperBound)
    #expect(text.index(from: nora.upperBound, forward: false, byWord: true) == nora.location)
    #expect(text.index(from: 0, forward: false, byWord: false) == 0)
    #expect(text.index(from: text.count, forward: true, byWord: true) == text.count)
    let below = text.index(from: nora.location, up: false)
    #expect(abs(text.caret(before: below).midX - text.caret(before: nora.location).midX) < 5)
    #expect(text.caret(before: below).midY < text.caret(before: nora.location).midY - 10)
    #expect(text.index(from: below, up: true) == nora.location)
    #expect(
      text.index(from: 3, up: true) == 0 && text.index(from: text.count, up: false) == text.count)
  }

  // MARK: Under black

  @Test func wordsUnderBlackAreNeitherMarkedNorCopied() throws {
    let text = text(try page(Self.paragraph))
    let range = (text.text as NSString).range(of: "Nora Ellis,")
    let words = text.areas(of: range.location..<range.upperBound, except: [])
    let black = [words[0].insetBy(dx: -1, dy: -1)]
    let copied = text.text(of: 0..<text.count, except: black)
    #expect(copied.hasPrefix("Edith lets the home to who will live there"))
    let areas = text.areas(of: 0..<40, except: black)
    #expect(areas.count == 2 && areas.allSatisfy { !$0.intersects(words[0].insetBy(dx: 1, dy: 1)) })
    // Nothing else is lost, also on the lines above and below, which come close.
    #expect(copied.count == text.count - "Nora Ellis, ".count)
    // A word that is covered in part is held back as a whole.
    let half = CGRect(x: words[0].minX, y: words[0].minY, width: 10, height: words[0].height)
    #expect(!text.text(of: 0..<text.count, except: [half]).contains("ora"))
    let place = CGPoint(x: half.midX, y: half.midY)
    #expect(text.word(at: place, within: 3, except: [half]) == nil)
    #expect(text.word(at: place, within: 3, except: []) == range.location..<range.location + 4)
    #expect(
      text.visible(0..<text.count, except: [CGRect(x: 0, y: 0, width: 612, height: 792)]) == [])
  }

  // MARK: Other ways to lie and to be written

  @Test(arguments: [0, 90, 180, 270]) func wordsLieAsThePageIsSeen(_ turn: Int) throws {
    let upright = text(try page(Self.paragraph))
    let page = try page(Self.paragraph, "/Rotate \(turn)")
    let text = text(page)
    #expect(text.text == upright.text)
    for index in [0, 5, 30, 70, text.count - 1] {
      let caret = text.caret(before: index)
      #expect(
        CGRect(origin: .zero, size: page.size).contains(CGPoint(x: caret.midX, y: caret.midY)))
      #expect(text.index(at: CGPoint(x: caret.midX, y: caret.midY)) == index)
      let isOnItsSide = turn % 180 != 0
      #expect(isOnItsSide ? caret.height < 0.01 : caret.width < 0.01)
    }
    #expect(text.areas(of: 6..<70, except: []).count == 2)
  }

  // MARK: Texts beside each other

  private static func width(_ text: String) -> CGFloat { FontWidths.width(of: text, in: "Helvetica") * 10 }

  /// Print of 10 points. Each text begins at its place and has usual spaces.
  private static func row(_ texts: [(String, x: CGFloat)], _ line: Int = 0) -> [PrintedText.Word] {
    texts.flatMap { text, x in
      var x = x
      return text.split(separator: " ").map { word in
        let area = CGRect(x: x, y: 700 - CGFloat(line) * 12, width: width(String(word)), height: 11.5)
        x = area.maxX + width(" ")
        return PrintedText.Word(String(word), in: area, line: line, font: "Helvetica", size: 10)
      }
    }
  }

  /// A line of a paragraph with straight edges, 150 wide.
  private static func stretched(_ words: String, _ line: Int) -> [PrintedText.Word] {
    let words = words.split(separator: " ").map(String.init)
    let gap = (150 - words.reduce(0) { $0 + width($1) }) / CGFloat(words.count - 1)
    var x: CGFloat = 54
    return row(
      words.map { word in
        defer { x += width(word) + gap }
        return (word, x)
      }, line)
  }

  private func pieces(_ words: [PrintedText.Word], on page: Page? = nil) throws -> [String] {
    let text = PrintedText(words, on: try page ?? self.page([]))
    return text.pieces(touching: 0..<text.count).map(text.written)
  }

  @Test(
    "A text ends before the next cell of a table, a price or a row of dots, and what is set apart in a text stays in it"
  )
  func textsBesideEachOther() throws {
    let rows: [([(String, x: CGFloat)], [String])] = [
      ([("For", 54), ("Twelve months", 182)], ["For", "Twelve months"]),
      ([("950.00", 54), ("1186", 97)], ["950.00", "1186"]),
      ([("Jan", 54), ("Feb", 94), ("Mar", 134)], ["Jan", "Feb", "Mar"]),
      ([("Total ........... $40.00", 54)], ["Total", "...........", "$40.00"]),
      ([("Total . . . . . . $40.00", 54)], ["Total", ". . . . . .", "$40.00"]),
      ([("Name: ______ Date: ______", 54)], ["Name:", "______", "Date:", "______"]),
      ([("And so on ... until – well – the end", 54)], ["And so on ... until – well – the end"]),
      ([("1.", 54), ("First point", 74)], ["1.    First point"]),
      ([("(a)", 54), ("First point", 102)], ["(a)", "First point"]),
      ([("One sentence.", 54), ("Another one.", 54 + Self.width("One sentence.  "))], ["One sentence.  Another one."]),
      (
        [("R", 54), ("E", 68), ("N", 82), ("T", 96), ("D", 120), ("U", 134), ("E", 148)].map { ($0, x: $1) },
        ["R E N T D U E"]
      ),
    ]
    for (row, wanted) in rows {
      let found = try pieces(Self.row(row))
      // How many spaces are written between spread letters is another matter.
      func said(_ text: String) -> String {
        wanted == ["R E N T D U E"] ? text.split(separator: " ").joined(separator: " ") : text
      }
      #expect(found.map(said) == wanted)
    }
  }

  @Test("The wide spaces of a paragraph with straight edges part nothing, and the gaps of a table as wide as them do")
  func stretchedLines() throws {
    let lines = ["administrative correspondence,", "of responsibilities and of", "notwithstanding as well"]
    let paragraph = lines.enumerated().flatMap { Self.stretched($1, $0) }
    #expect(paragraph[1].area.minX - paragraph[0].area.maxX > 13, "wider than between two cells")
    #expect(try pieces(paragraph) == lines)
    // The same first line over one with its cells in the same places.
    let table = Self.stretched(lines[0], 0) + Self.row([("Rent", 54), ("Twelve months", paragraph[1].area.minX)], 1)
    #expect(try pieces(table) == ["administrative", "correspondence,", "Rent", "Twelve months"])
  }

  @Test("Two cells with little room between them are two texts if a rule runs between them")
  func cellsWithARule() throws {
    let start = 54 + Self.width("Case 85") + 8
    let row = Self.row([("Case 85", 54), ("702.00", start)])
    let pdf = RawPDF.page(
      "/MediaBox [0 0 612 792]", content: "0.5 w 0.7 G \(start - 4) 690 m \(start - 4) 720 l S")
    let ruled = Packet(try folder.open(pdf.data, as: "ruled.pdf")).pages[0]
    #expect(try pieces(row, on: ruled) == ["Case 85", "702.00"])
    #expect(try pieces(row).count == 1)
  }

  @Test("One text can take the place of lines under one another, and never of cells beside each other")
  func onlyWhatStandsAlone() throws {
    let rows =
      Self.row([("From", 54), ("Monday, 1 March", 182)], 0) + Self.row([("For", 54), ("Twelve months", 182)], 1)
    let text = PrintedText(rows, on: try page([]))
    func canBeOne(from first: String, to last: String) throws -> Bool {
      let all = text.text as NSString
      return text.canBeOne(around: all.range(of: first).location..<all.range(of: last).upperBound)
    }
    #expect(try canBeOne(from: "Monday", to: "March") && canBeOne(from: "months", to: "months"))
    #expect(try !canBeOne(from: "For", to: "Twelve"), "beside each other")
    #expect(try !canBeOne(from: "March", to: "For"), "the first label lies between them")
    let lines = PrintedText(
      Self.row([("of all that we agreed on", 54)], 0) + Self.row([("as well", 54)], 1), on: try page([]))
    #expect(lines.canBeOne(around: 0..<lines.count))
  }

  /// Words that were read from a picture have no letters in the file.
  @Test func lettersOfAScanAreGuessedFromTheirWidth() throws {
    let page = Page(
      Sheet(try PagePicture(PagesTests.picture(400, 300)), size: CGSize(width: 400, height: 300)))
    let words = [
      PrintedText.Word("illuminate", in: CGRect(x: 50, y: 100, width: 80, height: 12), line: 0),
      PrintedText.Word("WWW", in: CGRect(x: 140, y: 100, width: 40, height: 12), line: 0),
    ]
    let text = PrintedText(words, on: page)
    #expect(text.text == "illuminate WWW")
    let carets = (0...text.count).map { text.caret(before: $0).minX }
    #expect(carets == carets.sorted() && carets[0] == 50 && abs(carets[11] - 140) < 0.01)
    #expect(carets[1] - carets[0] < carets[4] - carets[3], "an i is narrower than a u")
    #expect(abs((carets.last ?? 0) - 180) < 0.01)
  }

  @Test func nothingIsSelectedWhereNothingIsWritten() throws {
    let text = text(try page([]))
    #expect(text.isEmpty && text.count == 0 && text.index(at: .zero) == 0)
    #expect(text.areas(of: 0..<5, except: []).isEmpty && text.text(of: 0..<5, except: []).isEmpty)
    #expect(text.word(around: 3).isEmpty && text.line(around: 0).isEmpty)
    #expect(text.caret(before: 0).isNull && text.word(at: .zero, within: 100, except: []) == nil)
    #expect(
      text.index(from: 0, up: true) == 0 && text.index(from: 0, forward: true, byWord: true) == 0)
  }
}

extension String {
  /// Signs that a plain font in a hand-made PDF doesn't have.
  fileprivate var latin: String { replacing("•", with: "*") }
}
