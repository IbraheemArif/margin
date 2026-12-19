import DeskKit
import Foundation
import MarginCore
import Testing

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

  @Test("The same number is found however it is written")
  func sameElsewhere() async throws {
    let pages = try packet(Papers.statement()).pages
    let reader = PDFKitReader()
    #expect(
      try await reader.places(sameAs: "4471-0092-8835", in: pages).map(\.text) == ["4471 0092 8835"]
    )
    #expect(try await reader.places(sameAs: "44", in: pages).isEmpty, "too short to mean anything")
    #expect(try await reader.places(of: "", in: pages).isEmpty)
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
    #expect(forms.placement(of: "  ", in: blank, on: page).place == nil)
  }

  @Test("Every letter has a caret before it, also in a block and in squares")
  func carets() async throws {
    let page = try packet(Papers.form()).pages[0]
    let forms = SampleForms()
    for blank in try await forms.blanks(on: page) where blank.kind != .tick {
      for text in ["", "a", "PE4 7LN", "é🙂x"] {
        let placed = forms.placement(of: text, in: blank, on: page)
        guard placed.remainder.isEmpty else { continue }
        #expect(placed.carets.count == text.utf16.count + 1, "\(blank.id): \(text)")
      }
    }
  }

  @Test("Nothing is found on a document that isn't a sample")
  func otherDocuments() async throws {
    let page = try packet(Papers.statement()).pages[0]
    #expect(try await SampleForms().blanks(on: page).isEmpty)
  }

  @Test("The keeper forgets what it is told to forget")
  func memory() async throws {
    let keeper = WorkInMemory(details: [.name: "Nora Ellis"], signatures: [Writing.signature])
    #expect(!keeper.lastsAfterQuitting)
    let packet = try packet(Papers.form())
    let digest = packet.sources[0].digest
    await keeper.keep(
      KeptWork(
        digest: digest, name: "Form", url: URL(filePath: "/a"), work: packet.savedWork, added: [],
        blanks: .init(), waiting: 0, heldDetails: 0, heldPages: 0, sentAt: nil, changedAt: .now,
        cover: nil, aspect: 1.3))
    #expect(await keeper.documents().count == 1)
    await keeper.forget(digest)
    #expect(await keeper.work(on: digest) == nil)
    await keeper.forgetEverything()
    #expect(await keeper.details().isEmpty)
    #expect(await keeper.signatures().isEmpty)
  }

  @Test("A copy with black areas can be searched with what macOS reads in its pictures")
  func searchable() throws {
    var packet = try packet(Papers.agreement())
    try packet.add(
      .blackout(CGRect(x: 66, y: 108, width: 280, height: 24), text: "Passport 5550104728"),
      to: packet.pages[0].id)
    let copy = try CheckedCopy.make(of: [packet.pages[0]])
    #expect(copy.report.isPictures && copy.report.searchablePages == [1])
    #expect(copy.report.blackAreas == 1)
  }
}
