import CoreGraphics
import CoreText
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// What was ticked can't be read after *Black out*: no letter of it, held against where Core Text drew them.
@MainActor
@Suite("Nothing that was ticked stays in sight")
struct NothingInSightTests {
  private struct Line {
    var text: String
    var x: CGFloat = 72
    var y: CGFloat
  }

  /// Draws the lines, blacks out everything that is ticked, and says which letters of some words can still be read, and
  /// which others can't.
  private func blackOut(
    _ lines: [Line], font: String = "Helvetica", size: CGFloat = 12, secrets: [String]
  ) async throws -> (open: [String], lost: String, places: Int) {
    let face = CTFontCreateWithName(font as CFString, size, nil)
    func line(_ text: String) -> CTLine {
      CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): face]))
    }
    let desk = try CoverDesk(
      CoverDesk.drawn([
        { context in
          for one in lines {
            context.textPosition = CGPoint(x: one.x, y: one.y)
            CTLineDraw(line(one.text), context)
          }
        }
      ]))
    desk.model.beginHiding()
    try await desk.until("the list") { desk.model.hiding == nil || desk.model.hiding?.choice != nil }
    desk.model.hideWhatWasFound()
    try await desk.settle()
    let black = desk.page(0).blackAreas
    var (open, lost): ([String], String) = ([], "")
    for one in lines {
      let set = line(one.text)
      let secret = secrets.compactMap { one.text.range(of: $0) }
      for index in one.text.indices where !one.text[index].isWhitespace {
        let place = index.utf16Offset(in: one.text)
        let (from, to) = (
          CTLineGetOffsetForStringIndex(set, place, nil), CTLineGetOffsetForStringIndex(set, place + 1, nil)
        )
        // Most of the letter, at half of its height: also a strip of it can be read.
        let middle = one.y + CTFontGetXHeight(face) / 2
        let parts = [0.15, 0.5, 0.85].map { CGPoint(x: one.x + from + (to - from) * $0, y: middle) }
        let covered = parts.count { point in black.contains { $0.contains(point) } }
        if secret.contains(where: { $0.contains(index) }) {
          if covered < 3 { open.append("\(one.text[index]) in \(one.text)") }
        } else if covered == 3 {
          lost.append(one.text[index])
        }
      }
    }
    await desk.close()
    return (open, lost, black.count)
  }

  @Test(
    "The black over a number begins before its first digit, also right behind a colon",
    arguments: [
      "Client:4471093", "File:44710932", "Tel:4165550134", "Account:4471093", "Policy:77310052", "Mitglied:44710932",
      "Client: 4471093",
    ], ["Helvetica", "Times New Roman", "Georgia", "Courier"])
  func behindAColon(_ text: String, font: String) async throws {
    let number = String(try #require(text.split(separator: ":").last)).trimmingCharacters(in: .whitespaces)
    let result = try await blackOut(
      [Line(text: "Dear Ms Nora Ellis,", y: 700), Line(text: text, y: 660)], font: font, secrets: [number])
    #expect(result.open.isEmpty, "\(result.open)")
    // The label says what it is, and stays.
    let label = String(text.prefix { $0 != ":" })
    #expect(!result.lost.contains(label), "\(result.lost)")
  }

  @Test(
    "The lines at the foot of a passport are parted where their letters are, in any type",
    arguments: ["Courier", "Helvetica", "Times New Roman"])
  func passport(font: String) async throws {
    let result = try await blackOut(
      [
        Line(text: "P<UTOZELBROD<<QVARN<MARIA<<<<<<<<<<<<<<<<<<<", x: 40, y: 120),
        Line(text: "L898902C36UTO7408122F1204159ZE184226B<<<<<10", x: 40, y: 100),
      ], font: font, secrets: ["ZELBROD", "QVARN<MARIA", "L898902C3", "740812", "ZE184226B"])
    #expect(result.open.isEmpty, "\(result.open)")
    // The country stays, because it stands beside what is private and not in it.
    #expect(result.lost.isEmpty || !result.lost.contains("UTO"), "\(result.lost)")
  }

  @Test("What is parted by a dash or by its script is covered to its edges as well")
  func otherCuts() async throws {
    let result = try await blackOut(
      [
        Line(text: "Signed by Ottilie Qvarn—Director", y: 700), Line(text: "Name:Ottilie Qvarn", y: 660),
        Line(text: "Illig:44710932", x: 200, y: 660),
      ], secrets: ["Ottilie Qvarn", "44710932"])
    #expect(result.open.isEmpty, "\(result.open)")
  }

  @Test(
    "Where lines touch each other, equal words in several of them are all covered",
    arguments: [7, 8, 9, 10, 10.8, 14], ["Helvetica", "Times New Roman"])
  func touchingLines(step: CGFloat, font: String) async throws {
    let secret = "Mrs Ottilie Qvarn owes 44710932 since last May"
    let others = ["The bins are out", "The gate is shut", "The lamp is lit"]
    let lines = others.flatMap { [secret, $0] }.enumerated().map { Line(text: $1, y: 700 - CGFloat($0) * step) }
    let result = try await blackOut(lines, font: font, secrets: ["Mrs Ottilie Qvarn", "44710932"])
    #expect(result.open.isEmpty, "\(result.open)")
  }

  @Test(
    "Of a name on a ticket both sides of the slash go with all that follows, as one place",
    arguments: ["Helvetica", "Times New Roman", "Courier"])
  func tickets(font: String) async throws {
    let names = ["ELLIS/NORA MAE MRS", "HART/OLIVEROSE", "QVARN/MAY MS", "FIELD/PAGE"]
    let others = ["AND/OR", "MR/MRS", "TENANT/OWNER", "KM/H"]
    let result = try await blackOut(
      [Line(text: "Dear Ms Field", y: 740)]
        + (names + others).enumerated().map { Line(text: $1, y: 700 - CGFloat($0) * 30) },
      font: font, secrets: names + ["Field"])
    #expect(result.open.isEmpty, "\(result.open)")
    #expect(["", "Ms"].contains(result.lost), "\(result.lost)")
    #expect(result.places == names.count + 1)
  }

  @Test("Of a word that says more than the number all goes")
  func scans() async throws {
    let reader = try LinesOfText([["Client:4471093 is yours"]])
    let place = try #require(try await reader.details().first?.places.first)
    let word = try #require(try await reader.words(on: reader.pages[0]).first)
    #expect(place.areas == [word.area])
  }

  // MARK: Whose place it is

  @Test(
    "A name in an address keeps its own place, however that is written, and stays black if the address isn't wanted",
    arguments: [
      ["Address: Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5"],
      ["Address:\tNora Ellis", "\t14 Alder Lane", "\tToronto ON M4C 1B5"],
      ["Address:", "Nora Ellis", "14 Alder Lane", "Toronto ON M4C 1B5"],
      ["Deliver to: Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5"], ["Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5"],
      ["Property address: c/o Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5"],
      ["Address: Flat 2, Nora Ellis, 14 Alder Lane, Toronto ON M4C 1B5"],
      ["Address: Mrs N. Ellis, 14 Alder Lane, Toronto ON M4C 1B5"],
    ])
  func nameInAddress(_ lines: [String]) async throws {
    let reader = try LinesOfText([["Dear Ms Nora Ellis,", "Nora Ellis pays the rent."], lines])
    let details = try await reader.details()
    let name = try #require(details.first { $0.kind == .name })
    #expect(name.places.count { $0.page == reader.pages[1].id } == 1, "\(name.places.map(\.text))")
    let homes = details.filter { $0.kind == .address }
    #expect(homes.contains { $0.text.hasPrefix("14 Alder Lane") }, "\(homes.map(\.text))")
    #expect(!homes.contains { $0.text.contains("Ellis") }, "\(homes.map(\.text))")
    // Nothing of the address is lost by that.
    let covered = homes.flatMap(\.places).map(\.text).joined(separator: " ")
    for word in ["14", "Alder", "Lane", "Toronto", "M4C", "1B5"] { #expect(covered.contains(word), "\(word)") }
  }

  @Test("A town or a street that is called like somebody stays in the address")
  func townsLikePeople() async throws {
    for line in [
      "Address: 14 Nora Ellis Road, Toronto ON M4C 1B5", "Address: 14 Alder Lane, Ellis, KS 67637",
      "Address: Charlotte Harbour, FL 33980",
    ] {
      let reader = try LinesOfText([["Dear Ms Nora Ellis,", "Charlotte Penn lives here."], [line]])
      let homes = try await reader.details().filter { $0.kind == .address }
      let said = line.replacing("Address: ", with: "")
      #expect(homes.map(\.text) == [said], "\(homes.map(\.text))")
    }
  }

  // MARK: All of it, or nothing

  /// Three pages that say a name, and a field of a form that says it as well, wherever that lies.
  private func withField(at x: CGFloat, more: Int = 0, first: String? = nil) throws -> CoverDesk {
    let name = "Ottilie Qvarn"
    let data = try CoverDesk.pdf(
      [
        [(first ?? "Dear Ms \(name),", 72, 700)], [("\(name) has signed this page.", 72, 700)],
        [("The copy goes to \(name) too.", 72, 700)],
      ]
        + (0..<more).map { _ in (0..<20).map { ("\(name) has signed here.", 72, 700 - CGFloat($0) * 30) } })
    let paper = try #require(PDFDocument(data: data))
    let field = PDFAnnotation(
      bounds: CGRect(x: x, y: 400, width: 200, height: 22), forType: .widget, withProperties: nil)
    (field.widgetFieldType, field.fieldName, field.widgetStringValue) = (.text, "who", name)
    try #require(paper.page(at: 0)).addAnnotation(field)
    return try CoverDesk(try #require(paper.dataRepresentation()))
  }

  @Test(
    "A field beside its page is no place, and keeps nothing else from being covered", arguments: [60, -100, -300, 700],
    [0, 30])
  func besideThePage(x: CGFloat, more: Int) async throws {
    let desk = try withField(at: x, more: more)
    let model = desk.model
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    let choice = try #require(model.hiding?.choice)
    let isSeen = x > -200 && x < 612
    #expect(choice.findings.places(ofPage: desk.page(0).id) == (isSeen ? 2 : 1))
    model.hideWhatWasFound()
    try await desk.until("it is done") { model.hiding == nil }
    let black = model.packet.pages.map(\.blackoutCount)
    #expect(black == [isSeen ? 2 : 1, 1, 1] + Array(repeating: 20, count: more), "\(black)")
    #expect(model.message?.title != Words.current.hiding.failed)
    await desk.close()
  }

  @Test("What lies beside a page is in no copy, so nobody offers to cover it either")
  func besideThePageInACopy() async throws {
    let desk = try withField(at: -300, first: "The heating was mended")
    try await desk.click("Ottilie", on: 1)
    try await desk.coverWhatIsOffered()
    #expect(desk.model.packet.pages.map { $0.blackoutCount > 0 } == [false, true, true])
    #expect(try await desk.question(only: nil) == nil)
    desk.model.send(aim: .save)
    try await desk.until("the copy") { desk.model.copyToSend != nil }
    let copy = try #require(desk.model.copyToSend.flatMap { PDFDocument(data: $0.data) })
    for index in 0..<copy.pageCount {
      let page = try #require(copy.page(at: index))
      let said = [page.string ?? ""] + page.annotations.flatMap { [$0.contents ?? "", $0.widgetStringValue ?? ""] }
      #expect(!said.contains { $0.contains("Ottilie") }, "\(said)")
    }
    desk.model.leaveSheet()
    await desk.close()
  }

  @Test("If one place can't be covered nothing is, a message says it, and the list is there again", arguments: [0, 30])
  func allOrNothing(more: Int) async throws {
    let desk = try withField(at: 60, more: more)
    let (model, last) = (desk.model, desk.page(2).id)
    // The last page is full.
    _ = model.change { packet in
      for _ in 0..<Limits.marksPerPage {
        try packet.add(.box(CGRect(x: 300, y: 300, width: 40, height: 40)), to: last)
      }
    }
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    model.toggleHiding(at: 0)
    let (before, choice) = (model.packet.pages.map(\.marks), try #require(model.hiding?.choice))
    model.hideWhatWasFound()
    try await desk.until("it is said") { model.message?.title == Words.current.hiding.failed }
    #expect(model.message?.detail == Words.current.hiding.areFull([3]))
    #expect(
      Words.current.hiding.areFull([3, 7])
        == "Pages 3 and 7 have no room for so many marks. Untick some details on them, or remove some marks.")
    #expect(model.packet.pages.map(\.marks) == before)
    #expect(model.hiding?.choice == choice && model.hiding?.isGoing == false)
    #expect(model.blackedOut == nil)
    // Without that page all the rest goes.
    let there = try #require(model.hiding).places(on: last)
    for place in there { model.toggleHiding(at: place) }
    model.hideWhatWasFound()
    try await desk.until("it is done") { model.hiding == nil }
    #expect(model.packet.pages.map(\.blackoutCount) == [1, 1, 0] + Array(repeating: 20, count: more))
    // Undo takes back that one step.
    model.undo()
    try await desk.until("it is undone") { model.largeStep == nil }
    #expect(model.packet.pages.map(\.marks) == before)
    await desk.close()
  }
}

extension PrivateFindings {
  fileprivate func places(ofPage id: Page.ID) -> Int { onPage[id]?.count ?? 0 }
}
