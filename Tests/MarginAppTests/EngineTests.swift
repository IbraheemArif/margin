import DeskKit
import Foundation
import MarginCore
import PDFKit
import TestSupport
import Testing
import os

@testable import MarginApp

@Suite("The stand-ins")
struct EngineTests {
  private func packet(_ data: Data) throws -> Packet {
    Packet(try SourceFile(contents: data, from: URL(filePath: "/nowhere/Sample.pdf")))
  }

  @Test("Words have their place and their line")
  func words() async throws {
    let packet = try packet(Papers.agreement())
    let words = try await PDFKitReader().words(on: packet.pages[0])
    let passport = try #require(words.first { $0.text == "5550104728" })
    #expect(passport.area.minX > 120 && passport.area.maxX < 220)
    #expect(abs(passport.area.midY - (792 - 675)) < 5)
    let line = words.filter { $0.line == passport.line }.map(\.text)
    #expect(line == ["Passport", "5550104728", "Born", "9", "June", "1994"])
  }

  @Test(
    "On the practice papers, each text of a row is taken by itself",
    arguments: [
      ("invoice", 0, ["Paid on 15 June 2026", "−1,000.00"]),
      ("invoice", 0, ["B-020", "Brass hinges, Mark II, 76 mm", "6", "7.85", "47.10"]),
      ("bank-statement", 1, ["1185", "02/23", "120.00", "1187", "03/19", "75.00"]),
      ("german-letter", 0, ["Hausmeister (H. Stark)", "3.600,00 €", "Wohnfläche", "461,18 €"]),
      ("w9", 0, ["5", "Address (number, street, and apt. or suite no.). See instructions."]),
      ("lab-result", 0, ["LDL cholesterol (Friedewald)", "129", "High", "0 to 99", "mg/dL"]),
      ("cv", 0, ["M A T T E O    R O S S E T T I - L A N E"]),
      ("lease", 0, ["Form BPH-R 14 (Rev. 01/2025)", "Tenant initials: D.O'R. S.O'R.", "Page 1 of 6"]),
    ])
  func textsOfARow(paper: String, number: Int, row: [String]) async throws {
    let url = TestPaper.folder.appending(path: "\(paper).pdf")
    let page = try packet(Data(contentsOf: url)).pages[number]
    let text = try await PageTexts.text(of: PDFKitReader().words(on: page), on: page)
    let all = text.pieces(touching: 0..<text.count).map(text.written)
    let starts = all.indices.filter { all[$0...].starts(with: row) }
    #expect(!starts.isEmpty, "\(all.filter { $0.contains(row[0].prefix(6)) })")
  }

  @Test("Words on a page that was turned are where they are seen")
  func turnedWords() async throws {
    var packet = try packet(Papers.agreement())
    let upright = try await PDFKitReader().words(on: packet.pages[0])
    packet.turn([packet.pages[0].id])
    let turned = try await PDFKitReader().words(on: packet.pages[0])
    #expect(turned.map(\.text) == upright.map(\.text) && turned.map(\.line) == upright.map(\.line))
    let (before, after) = (upright[0].area, turned[0].area)
    #expect(abs(after.minX - before.minY) < 0.01 && abs(after.maxY - (612 - before.minX)) < 0.01)
  }

  @Test("Words are read also if PDFKit fails on how they look, and it isn't asked for ever")
  func wordsWithoutStyles() async throws {
    let page = try packet(Papers.agreement()).pages[0]
    let usual = try await PDFKitReader().words(on: page)
    #expect(usual.contains { $0.style != nil })
    let asked = OSAllocatedUnfairLock(initialState: 0)
    var reader = PDFKitReader()
    reader.styled = { _ in
      asked.withLock { $0 += 1 }
      NSException(name: .invalidArgumentException, reason: "Made up.").raise()
      return nil
    }
    for _ in 0..<12 {
      let words = try await reader.words(on: page)
      #expect(words.map(\.text) == usual.map(\.text) && words.map(\.line) == usual.map(\.line))
      #expect(words.allSatisfy { (8...14).contains($0.style?.size ?? 0) }, "a guess is better than the Mac's own font")
    }
    #expect(asked.withLock { $0 } == 8)
  }

  /// PDFKit throws each time it is asked how such letters look.
  @Test("Words in a colour from a list are read")
  func wordsInListedColours() async throws {
    let content = "/S cs 1 sc BT /F 12 Tf 72 700 Td (Paid in full) Tj ET"
    let objects = [
      "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      """
      << /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources <<
      /Font << /F << /Type /Font /Subtype /Type1 /BaseFont /Helvetica >> >>
      /ColorSpace << /S [/Indexed /DeviceRGB 1 <000000C00000>] >> >> >>
      """,
      "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream",
    ]
    var pdf = "%PDF-1.7\n"
    for (index, object) in objects.enumerated() { pdf += "\(index + 1) 0 obj\n\(object)\nendobj\n" }
    // Without a list of its objects, which macOS then makes by itself.
    pdf += "trailer\n<< /Root 1 0 R /Size 5 >>\n%%EOF\n"
    let page = try packet(Data(pdf.utf8)).pages[0]
    for _ in 0..<3 {
      #expect(try await PDFKitReader().words(on: page).map(\.text) == ["Paid", "in", "full"])
    }
  }

  @Test("The same number is found however it is written")
  func sameElsewhere() async throws {
    let pages = try packet(Papers.statement()).pages
    let reader = PDFKitReader()
    #expect(
      try await reader.places(sameAs: "4471-0092-8835", in: pages).map(\.said) == ["4471 0092 8835"]
    )
    #expect(try await reader.places(sameAs: "44", in: pages).isEmpty, "too short to mean anything")
    #expect(try await reader.search(for: " ", in: pages) == FoundWords())
  }

  @Test(
    "What was covered has a name",
    arguments: [
      ("5550104728", "Number"), ("Passport 5550104728", "Passport"), ("9 June 1994", "Date"),
      ("nora@example.com", "Email address"), ("Nora Ellis", "Words"),
    ])
  func names(text: String, name: String) {
    #expect(PDFKitReader().name(for: text) == name)
  }

  @Test("What is too long for a line gets smaller, and then has no room")
  func shrinking() async throws {
    let page = try packet(Papers.form()).pages[0]
    let forms = SampleForms()
    let blank = try #require(try await forms.blanks(on: page).first { $0.id == "animal" })
    let short = forms.placement(of: "Olive", in: blank, on: page)
    let long = forms.placement(
      of: "Olive the Second of Port Ellery and Alder Lane", in: blank, on: page)
    guard case .letters(_, 13, 0) = short.place, case .letters(_, let size, _) = long.place else {
      return #expect(Bool(false), "nothing was placed")
    }
    #expect(size < 13 && size >= 7 && long.remainder.isEmpty)
    let endless = forms.placement(of: String(repeating: "Olive ", count: 40), in: blank, on: page)
    #expect(!endless.remainder.isEmpty)
    #expect(endless.carets.allSatisfy { $0.maxX <= blank.area.maxX + 0.5 })
    // Somebody may paste a whole book, and nobody should have to wait for that.
    var book = endless
    let time = Pace.work {
      book = forms.placement(of: String(repeating: "Olive ", count: 20_000), in: blank, on: page)
    }
    #expect(book.remainder.count > 100_000 && time < Pace.limit(.seconds(1)), "\(time)")
    #expect(book.place == endless.place, "and as many letters fit as before")
    #expect(forms.placement(of: "  ", in: blank, on: page).place == nil)
  }

  @Test("Every letter has a caret before it, also in a block and in squares")
  func carets() async throws {
    let page = try packet(Papers.form()).pages[0]
    let forms = SampleForms()
    for blank in try await forms.blanks(on: page) where blank.kind != .tick {
      for text in ["", "a", "PE4 7LN", "é🙂x", "a\nb", "a\n", "\n\r\nb"] {
        let placed = forms.placement(of: text, in: blank, on: page)
        guard placed.remainder.isEmpty else { continue }
        #expect(placed.carets.count == text.utf16.count + 1, "\(blank.id): \(text)")
      }
    }
  }

  @Test("A line break begins the next line of a large blank, as long as there is one")
  func lineBreaks() async throws {
    let page = try packet(Papers.form()).pages[0]
    let forms = SampleForms()
    let blank = try #require(try await forms.blanks(on: page).first { $0.kind == .block })
    let placed = forms.placement(of: "Allergic to nuts\nBites", in: blank, on: page)
    guard case .letters(let runs, _, _) = placed.place else {
      return #expect(Bool(false), "nothing was placed")
    }
    try #require(runs.map(\.text) == ["Allergic to nuts", "Bites"] && placed.remainder.isEmpty)
    #expect(runs[0].origin.x == runs[1].origin.x && runs[0].origin.y > runs[1].origin.y)
    // The caret goes down with Return, before the next letter.
    let waiting = forms.placement(of: "Allergic to nuts\n", in: blank, on: page).carets
    #expect(waiting.last?.midY ?? 0 < waiting[0].midY && waiting.last?.midX == waiting[0].midX)
    #expect(!forms.placement(of: "a\nb\n", in: blank, on: page).remainder.isEmpty)
  }

  @Test("Words are found across the end of a line, without their accents, and pictures are named")
  func searching() async throws {
    let pages = try packet(Papers.agreement()).pages
    let reader = PDFKitReader()
    let found = try await reader.search(for: "will  live THERE and look after ít", in: pages)
    #expect(found.places.count == 1 && found.places[0].areas.count == 2 && found.unread.isEmpty)
    #expect(found.places[0].areas.allSatisfy { $0.width > 5 && $0.minX > 50 && $0.maxX < 300 })
    // One that no other test has read before.
    let photo = try PagePicture(reading: try await Scans.picture(of: ["No. \(UUID().uuidString)"]))
    var mixed = Packet(
      try SourceFile(
        contents: Papers.statement(), from: URL(filePath: "/nowhere/Sample.pdf")))
    try mixed.insert(photo, at: 0)
    let other = try await reader.search(for: "rent", in: mixed.pages)
    #expect(other.places.map(\.page) == [mixed.pages[1].id])
    #expect(other.unread == [mixed.pages[0].id])
  }

  @Test("A blank someone made grows up to the next word before its letters get smaller")
  func growing() async throws {
    let page = try packet(Papers.statement()).pages[0]
    let forms = SampleForms()
    func blank(_ x: CGFloat, _ y: CGFloat) async throws -> FormBlank {
      try #require(try await forms.blank(at: CGPoint(x: x, y: 792 - y), on: page))
    }
    // On the row of the rent, before the sum at its right.
    let short = try await blank(180, 440)
    let longest = try #require(short.longest)
    #expect(short.area.width == 200 && longest > 300 && longest < 340, "\(longest)")
    let address = "14 Alder Lane, Apartment 3, second floor"
    let placed = forms.placement(of: address, in: short, on: page)
    guard case .letters(_, let size, _) = placed.place, let area = placed.area else {
      return #expect(Bool(false), "nothing was placed")
    }
    #expect(size == 13 && area.width > 200 && area.minX == 180)
    #expect(forms.placement(of: "14", in: short, on: page).area?.width == 200)
    let full = forms.placement(of: address + " " + address, in: short, on: page)
    guard case .letters(_, let small, _) = full.place else { return }
    #expect(small < 13 && abs((full.area?.maxX ?? 0) - (180 + longest)) < 0.01)
    // Nothing is in the way here but the edge of the paper.
    #expect(try await blank(100, 700).longest == 500)
  }

  @Test("Nothing is found on a document that isn't a sample")
  func otherDocuments() async throws {
    let page = try packet(Papers.statement()).pages[0]
    #expect(try await SampleForms().blanks(on: page).isEmpty)
  }

  @Test("A copy with black areas can be searched with what macOS reads in its pictures")
  @MainActor func searchable() throws {
    var packet = try packet(Papers.agreement())
    try packet.add(
      .blackout(CGRect(x: 66, y: 108, width: 280, height: 24), text: "Passport 5550104728"),
      to: packet.pages[0].id)
    let copy = try CheckedCopy.make(of: [packet.pages[0]], hidden: .now(in: packet))
    #expect(copy.report.isPictures && copy.report.searchablePages == [1])
    #expect(copy.report.blackAreas == 1)
  }
}
