import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

@Suite("Where letters are")
struct LetterPlacesTests {
  private func note(_ text: String, width: CGFloat = 200) -> TextNote {
    TextNote(text, topLeft: CGPoint(x: 100, y: 700), width: width, size: 20)
  }

  @Test("There is a place before every letter and after the last one, from left to right")
  func carets() {
    let places = note("Willow").letterPlaces
    let carets = (0...6).map { places.caret(before: $0) }
    #expect(abs(carets[0].minX - 100) < 0.01)
    #expect(zip(carets, carets.dropFirst()).allSatisfy { $0.minX < $1.minX })
    #expect(Set(carets.map(\.minY)).count == 1 && carets.allSatisfy { $0.height > 18 })
    #expect(abs(carets[0].maxY - 700) < 5)
  }

  @Test("A caret after the last line break stands in a line of its own")
  func lastLine() {
    let places = note("one\n").letterPlaces
    let (first, second) = (places.caret(before: 3), places.caret(before: 4))
    #expect(second.minX == 100 && second.maxY < first.midY)
    #expect(note("").letterPlaces.caret(before: 0).minX == 100)
  }

  @Test("A selection covers each line it goes through")
  func selections() {
    let places = note("one two three four five six seven", width: 100).letterPlaces
    let areas = places.areas(of: 2..<30)
    #expect(areas.count > 2)
    #expect(zip(areas, areas.dropFirst()).allSatisfy { $0.midY > $1.midY })
    #expect(areas.allSatisfy { $0.minX >= 99.9 && $0.maxX < 206 })
    #expect(places.areas(of: 5..<5).isEmpty && places.areas(of: 90..<95).isEmpty)
  }

  @Test("A click finds the nearest place between two letters, and goes back to the same caret")
  func clicks() {
    let text = note("one two three four five six", width: 100)
    let places = text.letterPlaces
    for index in 0...27 {
      let caret = places.caret(before: index)
      let found = places.index(at: CGPoint(x: caret.midX, y: caret.midY))
      #expect(places.caret(before: found) == caret)
    }
    #expect(places.index(at: CGPoint(x: -500, y: 900)) == 0)
    #expect(places.index(at: CGPoint(x: 900, y: -900)) == 27)
  }

  @Test("On a page that was turned, the caret lies down with the words")
  func turned() {
    let mark = Mark(.text(note("Willow"))).turned(
      QuarterTurn(1), on: CGSize(width: 612, height: 792))
    guard case .text(let note) = mark.kind else { return }
    let places = note.letterPlaces
    let (first, last) = (places.caret(before: 0), places.caret(before: 6))
    #expect(first.height == 0 && first.width > 18)
    // Written downwards now.
    #expect(last.midY < first.midY && abs(last.midX - first.midX) < 0.01)
    #expect(note.frame.insetBy(dx: -1, dy: -1).contains(first))
    #expect(places.index(at: CGPoint(x: last.midX, y: last.midY)) == 6)
  }
}

@Suite("What the window needs to know")
struct WindowFactsTests {
  private func sample(_ pages: Int = 2) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 300, height: 400)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for page in 0..<pages {
      context.beginPDFPage(nil)
      context.fill(CGRect(x: 20, y: 20 + page * 30, width: 40, height: 40))
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  private var picture: PagePicture {
    get throws {
      let context = try #require(
        CGContext(
          data: nil, width: 60, height: 80, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
      context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 1))
      context.fill(CGRect(x: 0, y: 0, width: 60, height: 80))
      return try PagePicture(try #require(context.makeImage()))
    }
  }

  @Test("A page looks different after it was turned, and the same again when turned back")
  func looks() throws {
    let file = try SourceFile(contents: sample(), from: URL(filePath: "/nowhere.pdf"))
    var packet = Packet(file)
    let looks = packet.pages.map(\.look)
    #expect(looks[0] != looks[1])
    packet.turn([packet.pages[0].id])
    #expect(packet.pages[0].look != looks[0])
    packet.turn([packet.pages[0].id], by: QuarterTurn(3))
    #expect(packet.pages[0].look == looks[0])
    try packet.add(.box(CGRect(x: 10, y: 10, width: 50, height: 50)), to: packet.pages[0].id)
    #expect(packet.pages[0].look == looks[0], "marks aren't part of it")
    try packet.replace(
      packet.pages[1].id, with: picture, size: CGSize(width: 300, height: 400))
    #expect(packet.pages[1].look != looks[1])
  }

  @Test("Bytes that were read before open the same document, and are given back as they were")
  func contents() throws {
    let data = try sample()
    let file = try SourceFile(contents: data, from: URL(filePath: "/nowhere.pdf"))
    #expect(file.contents == data && file.pageCount == 2)
    #expect(file.digest == ContentDigest(of: data))
    #expect(throws: Problem.unreadable) {
      try SourceFile(contents: Data("no".utf8), from: URL(filePath: "/nowhere.pdf"))
    }
  }

  @Test("Photos alone make a document, which can be kept and brought back")
  func photos() throws {
    #expect(throws: Problem.unreadablePicture) { try Packet([]) }
    let packet = try Packet([picture])
    #expect(packet.pages.count == 1 && packet.sources.isEmpty)
    let pictures = Dictionary(uniqueKeysWithValues: packet.pictures.map { ($0.digest, $0.data) })
    let back = try Packet(restoring: packet.savedWork, files: [], pictures: pictures)
    #expect(back.savedWork == packet.savedWork)
    #expect(throws: Problem.missingPicture) {
      try Packet(restoring: packet.savedWork, files: [], pictures: [:])
    }
    let copy = try Export.data(for: packet.pages)
    #expect(try LastLook.report(on: copy, for: .init(pages: packet.pages, hidden: Hidden(in: packet))).pages == 1)
  }

  @Test("No copy goes over a photo that became a page, also not by way of a link")
  func photosAreOriginals() throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let photo = folder.appending(path: "Photo.jpg")
    try picture.data.write(to: photo)
    let link = folder.appending(path: "Link.pdf")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: photo)
    var packet = try Packet([picture])
    packet.protect(photo)
    let before = try Data(contentsOf: photo)
    for place in [photo, link] {
      #expect(throws: Problem.wouldReplaceSource) { try packet.save(Data([1, 2]), to: place) }
    }
    #expect(try Data(contentsOf: photo) == before)
    try packet.save(Data([1, 2]), to: folder.appending(path: "Copy.pdf"))
  }

  @Test("Reading a page many times over, from many threads, always gives the same")
  func manyReaders() throws {
    let file = try SourceFile(contents: sample(6), from: URL(filePath: "/nowhere.pdf"))
    let wanted = file.withPage(3) { $0.bounds(for: .mediaBox) }
    let failures = Counter()
    // More often than a document is lent out before it is opened anew.
    DispatchQueue.concurrentPerform(iterations: 400) { index in
      if file.withPage(3, { $0.bounds(for: .mediaBox) }) != wanted { failures.add() }
      if file.withPage(index % 6, { $0.pageRef != nil }) != true { failures.add() }
    }
    #expect(failures.count == 0)
  }

  private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    var count: Int { lock.withLock { total } }
    func add() { lock.withLock { total += 1 } }
  }

  @Test("Blue is an ink like the others, and survives being kept")
  func blue() throws {
    let mark = Mark(.box(CGRect(x: 0, y: 0, width: 9, height: 9)), ink: .blue)
    let back = try JSONDecoder().decode(Mark.self, from: JSONEncoder().encode(mark))
    #expect(back == mark)
    #expect(
      Set(Mark.Ink.allCases.map { $0.colour.components ?? [] }).count == Mark.Ink.allCases.count)
  }
}
