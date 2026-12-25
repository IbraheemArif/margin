import CoreGraphics
import CoreText
import Foundation
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Whoever covers a word, whoever looks what is under black, and whoever looks where else the same is written get the same
/// words. If one of them cut a page in another way, something could be covered and never be looked for.
@MainActor
@Suite("The same words for everybody", .serialized)
struct SameWordsTests {
  nonisolated static let papers = DragOverPapersTests.papers.keys.sorted()

  private func sameWords(on page: Page) async throws -> [PageWord] {
    let (styled, bare) = (try await PDFKitReader().words(on: page), try await PDFKitReader().bareWords(on: page))
    #expect(bare.allSatisfy { $0.style == nil })
    let plain = styled.map { word in
      var word = word
      word.style = nil
      return word
    }
    #expect(
      plain == bare,
      "\(zip(plain, bare).first { $0 != $1 }.map { "\($0.0) \($0.1)" } ?? "\(plain.count) \(bare.count)")")
    return bare
  }

  @Test(
    "The words of a page are cut and measured in the same way, whether or not somebody asks for their style",
    arguments: papers)
  func alike(_ name: String) async throws {
    let prints = try #require(DragOverPapersTests.papers[name])
    for turn in 0..<4 {
      let file = try SourceFile(contents: DragOverPapersTests.paper(prints), from: URL(filePath: "/\(name).pdf"))
      var packet = Packet(file)
      packet.turn([packet.pages[0].id], by: QuarterTurn(turn))
      let words = try await sameWords(on: packet.pages[0])
      #expect(!words.contains { ["Ellis14", "BankAccount"].contains($0.text) }, "\(words.map(\.text))")
    }
  }

  @Test("They are the same in a form with fields, a table, a font that lies about its height, and the sample")
  func otherPapers() async throws {
    let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().appending(path: "Samples")
    var files = try FileManager.default.contentsOfDirectory(at: sample, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "pdf" }.map { try Data(contentsOf: $0) }
    files.append(LettersUnderBlackTests.lying(500, -100, "0 -100 1000 500"))
    files.append(
      try CoverDesk.pdf([
        [
          ("03.06.", 48, 690), ("Transfer to Whitlock Ellis", 130, 697), ("DE89 3704 0044", 130, 683),
          ("-950.00", 520, 690),
        ]
      ]))
    #expect(files.count > 2)
    for data in files {
      for page in try SourceFile(contents: data, from: URL(filePath: "/paper.pdf")).pages.prefix(6) {
        _ = try await sameWords(on: page)
      }
    }
  }

  @Test("A name beside small print is covered, known, found on a letterhead, and told")
  func nameOnALetterhead() async throws {
    let letterhead = try #require(DragOverPapersTests.papers["letterhead"])
    let desk = try CoverDesk(
      DragOverPapersTests.paper(letterhead, [("The flat is let to Whitlock Ellis in spring", 72, 700, 12)]))
    // On the letterhead first, where PDFKit takes *Ellis* and *14* for one word.
    try await desk.drag(from: CGPoint(x: 80, y: 728), to: CGPoint(x: 230, y: 728))
    #expect(desk.black == ["Whitlock Ellis"])
    #expect(try await desk.question()?.contains("“Whitlock Ellis”") == true)
    await desk.close()

    // Then the other way: covered in the letter, and offered on the letterhead, where only the name goes black.
    let other = try CoverDesk(
      DragOverPapersTests.paper(letterhead, [("The flat is let to Whitlock Ellis in spring", 72, 700, 12)]))
    try await other.drag(on: 1, from: CGPoint(x: 175, y: 704), to: CGPoint(x: 225, y: 704))
    #expect(other.black == ["Whitlock Ellis"])
    #expect(try await other.question(only: 0)?.contains("“Whitlock Ellis”") == true)
    try await other.coverWhatIsOffered()
    let bars = other.page(0).blackoutAreas
    #expect(!bars.isEmpty && bars.allSatisfy { $0.maxX < 300 || $0.minY > 700 && $0.height < 14 }, "\(bars)")
    await other.close()
  }

  @Test("A name with a large first letter is covered where it is offered, and nothing of the lines beside the letter")
  func offeredWithALargeLetter() async throws {
    let desk = try CoverDesk(
      DragOverPapersTests.paper(
        [("The flat is let to Whitlock Ellis in spring", 72, 700, 12)],
        try #require(DragOverPapersTests.papers["large first letter"])))
    try await desk.drag(from: CGPoint(x: 175, y: 704), to: CGPoint(x: 225, y: 704))
    #expect(desk.black == ["Whitlock Ellis"])
    #expect(try await desk.question()?.contains("“Whitlock Ellis”") == true)
    try await desk.coverWhatIsOffered()
    let words = try await PDFKitReader().words(on: desk.page(1))
    let covered = words.filter { word in
      desk.page(1).blackoutAreas.contains { word.found.isHidden(under: $0, with: desk.page(1).blackoutAreas) }
    }
    #expect(covered.map(\.text) == ["Whitlock", "Ellis"], "\(desk.page(1).blackoutAreas)")
    #expect(try await desk.question() == nil)
    await desk.close()
  }

  @Test("Black that nobody had read says the same words as the drag that made it", arguments: papers)
  func readLater(_ name: String) async throws {
    let prints = try #require(DragOverPapersTests.papers[name])
    for (first, last) in [(0, 1), (0, 9), (2, 4), (5, 12)] {
      let desk = try CoverDesk(DragOverPapersTests.paper(prints))
      let words = try await desk.words()
      let (one, other) = (words[first].area, words[last].area)
      try await desk.drag(from: CGPoint(x: one.midX, y: one.midY), to: CGPoint(x: other.midX, y: other.midY))
      let known = desk.page(0).marks.compactMap(\.blackout?.text)
      var packet = desk.model.packet
      for var mark in packet.pages[0].marks {
        mark.kind = .blackout(Blackout(try #require(mark.blackout).area))
        try packet.replace(mark)
      }
      let read = try await PDFKitReader().hidden(in: packet, leaving: []).texts.map(\.text)
      #expect(Set(read.flatMap(HeldText.words)) == Set(known.flatMap(HeldText.words)), "\(read) and not \(known)")
      await desk.close()
    }
  }
}
