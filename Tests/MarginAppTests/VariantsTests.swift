import AppKit
import DeskKit
import ImageIO
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

/// What a copy can be saved as: smaller, closed with a password, or as pictures.
@Suite("Other files of a copy")
struct VariantsTests {
  private func folder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "variants-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  /// A page with a photo that is full of details, and one with words only.
  @MainActor private static func photos() throws -> Data {
    let (width, height) = (1_800, 1_400)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    var seed: UInt32 = 7
    for index in pixels.indices {
      seed = seed &* 1_664_525 &+ 1_013_904_223
      pixels[index] = UInt8((index / 4 % width * 160 / width) + Int(seed >> 24) / 3)
    }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let image = try #require(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    for text in ["A photo of the harbour", "Only words here"] {
      context.beginPDFPage(nil)
      if text.hasPrefix("A") { context.draw(image, in: CGRect(x: 72, y: 300, width: 468, height: 364)) }
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
      context.textPosition = CGPoint(x: 72, y: 200)
      CTLineDraw(line, context)
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  private func copy(of data: Data) throws -> CheckedCopy {
    let file = try SourceFile(contents: data, from: URL(filePath: "/nowhere/Photos.pdf"))
    return try CheckedCopy.make(of: Packet(file).pages, hidden: Hidden(in: Packet(file)))
  }

  @Test("Smaller files keep their words, and one that can't get smaller says so")
  func smaller() async throws {
    let copy = try copy(of: await Self.photos())
    let smaller = try #require(copy.made(.smaller))
    let smallest = try #require(copy.made(.smallest))
    #expect(smaller.count < copy.data.count * 2 / 3 && smallest.count < smaller.count)
    #expect(PDFDocument(data: smallest)?.string == PDFDocument(data: copy.data)?.string)
    #expect(try self.copy(of: Papers.statement()).made(.smallest) == nil)
    // Asked for all the same, it is the copy as it is.
    let plain = try self.copy(of: Papers.statement())
    #expect(try plain.pdf(SaveChoice(size: .smallest)) == plain.data)
  }

  @Test("With a password nobody opens it without, and nothing in the file can be read")
  func password() throws {
    let copy = try copy(of: Papers.statement())
    let closed = try copy.pdf(SaveChoice(password: "seven quiet harbours"))
    let read = try #require(PDFDocument(data: closed))
    #expect(read.isLocked && !read.unlock(withPassword: "") && !read.unlock(withPassword: "Seven quiet harbours"))
    #expect(read.string?.isEmpty != false)
    #expect(read.unlock(withPassword: "seven quiet harbours") && read.string?.isEmpty == false)
    #expect(closed.range(of: Data("seven quiet harbours".utf8)) == nil)
  }

  @Test(
    "Pictures are as sharp as asked, one for each page", arguments: SaveChoice.Format.allCases.filter { $0 != .pdf })
  func pictures(format: SaveChoice.Format) async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = try copy(of: await Self.photos())
    let place = folder.appending(path: "Harbour")
    try copy.writePictures(SaveChoice(format: format, sharpness: 120), to: place)
    let files = try FileManager.default.contentsOfDirectory(atPath: place.path).sorted()
    #expect(files.count == 2 && files[0].hasPrefix("Harbour 1.") && files[1].hasPrefix("Harbour 2."))
    let source = try #require(CGImageSourceCreateWithURL(place.appending(path: files[0]) as CFURL, nil))
    let facts = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(facts[kCGImagePropertyPixelWidth] as? Int == 1_020 && facts[kCGImagePropertyPixelHeight] as? Int == 1_320)
    #expect(CGImageSourceGetType(source) as String? == format.type.identifier)
  }

  @Test("Pictures are made where nobody else can look, and where the app clears up after itself")
  func picturesInTheMaking() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let outbox = folder.appending(path: "Copies", directoryHint: .isDirectory)
    let copy = try copy(of: await Self.photos())
    try copy.writePictures(SaveChoice(format: .jpeg), to: folder.appending(path: "Trip"), by: outbox)
    #expect(try FileManager.default.contentsOfDirectory(atPath: outbox.path).isEmpty)
    let made = try Outbox.newFolder(in: outbox)
    #expect(try FileManager.default.attributesOfItem(atPath: made.path)[.posixPermissions] as? Int == 0o700)
  }

  @Test("A folder that is there already keeps everything in it")
  func folderStays() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let copy = try copy(of: await Self.photos())
    let place = folder.appending(path: "Trip")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    let diary = place.appending(path: "Diary.txt")
    try Data("Dear diary".utf8).write(to: diary)
    try copy.writePictures(SaveChoice(format: .jpeg), to: place)
    #expect(try Data(contentsOf: diary) == Data("Dear diary".utf8))
    #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).count == 3)
    // The same once more would write over the pictures, so it doesn't.
    #expect(throws: CocoaError.self) { try copy.writePictures(SaveChoice(format: .jpeg), to: place) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).count == 3)
  }
}

@Suite("Tables")
struct TableTests {
  private func word(_ text: String, _ x: CGFloat, _ y: CGFloat) -> PageWord {
    PageWord(text, in: CGRect(x: x, y: y, width: CGFloat(text.count) * 5.5, height: 12), line: 0)
  }

  @Test("Words in rows and columns become cells, also where one is empty or has two words")
  func cells() {
    let words = [
      word("Date", 50, 700), word("What", 130, 700), word("Amount", 300, 700), word("3 March", 50, 680),
      word("Bread", 130, 680), word("and", 161, 680), word("milk", 181, 680), word("12.40", 310, 680),
      word("9 March", 50, 660), word("88.00", 310, 660), word("Rent", 130, 641), word("1,250.00", 296, 640),
    ]
    #expect(
      TableText.rows(of: words.shuffled()) == [
        ["Date", "What", "Amount"], ["3 March", "Bread and milk", "12.40"], ["9 March", "", "88.00"],
        ["", "Rent", "1,250.00"],
      ])
  }
}

extension WindowTests {
  @Test("A document is split into files that can be opened, and nothing in the folder is written over")
  func splitting() async throws {
    try await Desk.report(7) { desk in
      let model = desk.model
      let folder = FileManager.default.temporaryDirectory.appending(path: "split-\(UUID().uuidString)")
      defer { try? FileManager.default.removeItem(at: folder) }
      #expect(model.splitWays.contains(.every(5)) && !model.splitWays.contains(.every(10)))
      #expect(model.parts(by: .every(5)).map(\.pages.count) == [5, 2])
      model.split(.every(5), to: folder)
      #expect(desk.hand.wait(30) { model.message?.title == "Split into 2 files." })
      let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      #expect(files.compactMap { PDFDocument(url: $0)?.pageCount }.sorted() == [2, 5])
      model.split(.every(5), to: folder)
      #expect(desk.hand.wait(30) { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) == 4 })
    }
  }

  @Test("A document with a very long name is split like any other")
  func splittingALongName() async throws {
    try await Desk.onRunLoop {
      let folder = FileManager.default.temporaryDirectory.appending(path: "split-\(UUID().uuidString)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: folder) }
      let file = folder.appending(path: String(repeating: "Long ", count: 40) + "name.pdf")
      try Papers.report(3).write(to: file)
      let hand = Hand()
      defer { hand.close() }
      #expect(hand.open(file))
      let parts = folder.appending(path: "Parts")
      hand.model.split(.every(1), to: parts)
      #expect(hand.wait(30) { hand.model.message?.title == "Split into 3 files." })
      #expect(try FileManager.default.contentsOfDirectory(atPath: parts.path).count == 3)
    }
  }
}
