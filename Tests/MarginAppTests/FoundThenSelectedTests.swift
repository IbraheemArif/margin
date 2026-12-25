import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What was found is selected once Find is closed. It has to be the same letters, wherever they stand.
struct FoundThenSelectedTests {
  /// Why the place of some letters on the page doesn't say which ones they are.
  private enum Cause: String, CaseIterable, Sendable {
    case unread = "their word isn't among the ones that can be selected"
    case line = "another line or column reaches over them"
    case alone = "a letter alone on its line, taken for a line that runs up"
    case together = "letters that are drawn as one"
    case scan = "a part of a word on a scan, where only whole words have a place"
    case unknown = "something else"
  }

  private struct Count: Sendable {
    var places = 0
    var wholeWords = 0
    var wrong: [Cause: [(isWhole: Bool, what: String)]] = [:]

    mutating func add(_ other: Count) {
      places += other.places
      wholeWords += other.wholeWords
      wrong.merge(other.wrong, uniquingKeysWith: +)
    }
  }

  /// In one line, as Find looks for it. A word that goes on in the next line is copied without the end of its line.
  private static func even(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacing("- ", with: "-")
  }

  /// Compares what would be copied with what was found. Without the model, which has no part in it but to wait for the
  /// words: thirty thousand places would keep the main thread from all other tests.
  private func check(
    _ texts: some Sequence<String>, on page: Page, _ printed: PrintedText, _ words: [PageWord], _ name: String
  ) async throws -> Count {
    var count = Count()
    let reader = PDFKitReader()
    let whole = Set(words.compactMap(\.source?.range))
    for text in texts {
      for place in try await reader.search(for: text, in: [page]).places {
        let isWhole = place.source.map { whole.contains($0.range) } ?? false
        count.places += 1
        if isWhole { count.wholeWords += 1 }
        let letters = place.source.flatMap(printed.letters) ?? 0..<0
        let isSeen = !printed.areas(of: letters, except: []).isEmpty
        let selected = isSeen ? printed.text(of: letters, except: []) : ""
        guard Self.even(selected) != Self.even(place.text) else { continue }
        count.wrong[cause(of: place, selected, on: page, printed), default: []].append(
          (isWhole, "\(name): found “\(Self.even(place.text))”, selected “\(Self.even(selected))”"))
      }
    }
    return count
  }

  /// What stands in the way of whoever looks for the letters at their place on the page.
  private func cause(of place: FoundPlace, _ selected: String, on page: Page, _ printed: PrintedText) -> Cause {
    guard let letters = place.source.flatMap(printed.letters), let first = place.areas.first,
      let last = place.areas.last
    else { return .unread }
    let ends = [(first.minX, first.midY, letters.lowerBound), (last.maxX, last.midY, letters.upperBound - 1)]
    let isOnItsLine = ends.allSatisfy { x, y, letter in
      let line = printed.line(around: letter)
      return (line.lowerBound...line.upperBound).contains(printed.index(at: CGPoint(x: x, y: y)))
    }
    if !isOnItsLine { return .line }
    if ends.contains(where: { printed.line(around: $0.2).count == 1 }) { return .alone }
    guard selected.contains(place.text) else { return .unknown }
    return PDFKitReader().isScan(page) ? .scan : .together
  }

  private func check(_ papers: [String]) async throws -> Count {
    var count = Count()
    for name in papers {
      let url = TestPaper.folder.appending(path: "\(name).pdf")
      let file = try SourceFile(contents: Data(contentsOf: url), from: url)
      for (number, page) in Packet(file).pages.enumerated() {
        let words = try await PDFKitReader().words(on: page)
        let printed = await PageTexts.text(of: words, on: page)
        let said = words.map(\.text)
        // Three in a row go on in the next line sooner or later.
        let rows = stride(from: 0, to: max(said.count - 2, 0), by: 7).map { said[$0..<$0 + 3].joined(separator: " ") }
        count.add(
          try await check(Set(said + rows).sorted(), on: page, printed, words, "\(name), page \(number + 1)"))
      }
    }
    return count
  }

  @Test("Every word that is found on the practice papers is selected as it was found")
  func everyWord() async throws {
    let papers = try TestPaper.names(in: TestPaper.folder, areScans: false)
    async let scans = check(try TestPaper.names(in: TestPaper.folder, areScans: true) + papers.prefix(papers.count / 2))
    async let others = check(Array(papers.dropFirst(papers.count / 2)))
    var count = try await scans
    count.add(try await others)
    let wrong = Cause.allCases.compactMap { cause in count.wrong[cause].map { (cause, $0) } }
    print("Found then selected: \(count.places) places, \(count.wholeWords) of them whole words")
    for (cause, places) in wrong {
      print("  \(places.count) wrong, \(places.count { $0.isWhole }) of them whole words: \(cause.rawValue)")
      Issue.record("\(cause.rawValue): \(places.count)\n\(places.prefix(8).map(\.what).joined(separator: "\n"))")
    }
    #expect(count.wholeWords > 6_000, "the papers were read")
  }

  /// Types a word into Find, closes it, and says what is selected then.
  @MainActor private func find(_ text: String, in desk: CoverDesk) async throws -> String? {
    let model = desk.model
    model.select(words: nil)
    model.setFind(FindState(isOpen: true))
    model.setFind(FindState(isOpen: true, text: text))
    try await desk.until("\(text) is found") { model.currentFound != nil }
    model.closeFind()
    try await desk.until("\(text) is selected") { model.wordSelection != nil }
    return model.selectedText
  }

  @MainActor private func paper(_ name: String) throws -> CoverDesk {
    try CoverDesk(Data(contentsOf: TestPaper.folder.appending(path: "\(name).pdf")), name: name)
  }

  @Test("Closing Find selects what was found, also on a page that was turned")
  @MainActor func closingFind() async throws {
    for turns in 0..<4 {
      let desk = try paper("passport")
      if turns > 0 { desk.model.turnPages([desk.page(0).id], by: QuarterTurn(turns)) }
      #expect(try await find("Beatriz", in: desk) == "Beatriz")
      #expect(try await find("woodside  cottage", in: desk) == "Woodside Cottage")
      await desk.close()
    }
    let desk = try paper("utility-bill")
    #expect(try await find("Bill 26/09", in: desk) == "Bill 26/09")
    await desk.close()
  }

  @Test("What is marked after that lies on what was found")
  @MainActor func marking() async throws {
    let desk = try paper("passport")
    _ = try await find("Beatriz", in: desk)
    let place = try #require(desk.model.lastFind?.place?.areas.first)
    desk.model.highlightSelectedWords()
    let mark = try #require(desk.page(0).marks.first?.highlight?.areas)
    #expect(mark.count == 1 && mark[0].insetBy(dx: -2, dy: -2).contains(place.insetBy(dx: 1, dy: 1)))
    await desk.close()
  }

  @Test("A word in a field is selected there, and not the same letters of the print")
  @MainActor func inFields() async throws {
    let paper = try #require(PDFDocument(data: CoverDesk.pdf([[("Tenant Nora Ellis signs here", 72, 700)]])))
    let field = PDFAnnotation(
      bounds: CGRect(x: 72, y: 400, width: 300, height: 22), forType: .widget, withProperties: nil)
    (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (.text, "who", "Passport 5550104728 of Ellis")
    try #require(paper.page(at: 0)).addAnnotation(field)
    let desk = try CoverDesk(try #require(paper.dataRepresentation()))
    #expect(try await find("5550104728 of", in: desk) == "5550104728 of")
    let text = await desk.model.texts.text(of: desk.page(0))
    let places = try await PDFKitReader().search(for: "Ellis", in: [desk.page(0)]).places
    let letters = places.compactMap { $0.source.flatMap(text.letters) }
    #expect(places.count == 2 && letters.count == 2 && letters[0].upperBound < letters[1].lowerBound)
    await desk.close()
  }

  @Test("Nothing under black is selected with what was found")
  @MainActor func underBlack() async throws {
    let desk = try CoverDesk("Passport 5550104728 of Nora Ellis")
    let page = desk.page(0)
    let search = { (text: String) in try await PDFKitReader().search(for: text, in: [page]).places.first }
    let (row, number) = (
      try #require(try await search("Passport 5550104728 of")), try #require(try await search("0104"))
    )
    try await desk.click("5550104728")
    desk.model.select(words: nil)
    // As if it was covered between finding it and closing Find.
    desk.model.select(number)
    for _ in 0..<50 { await Task.yield() }
    #expect(desk.model.wordSelection == nil, "nobody could see what is selected")
    desk.model.select(row)
    try await desk.until("the rest is selected") { desk.model.wordSelection != nil }
    #expect(desk.model.selectedText == "Passport of")
    await desk.close()
  }
}
