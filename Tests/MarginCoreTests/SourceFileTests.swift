import CoreGraphics
import ExceptionGuard
import Foundation
import PDFKit
import Testing

@testable import MarginCore

struct SourceFileTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  @Test func opensAnOrdinaryFile() throws {
    let source = try folder.open(RawPDF.pages(["ONE", "TWO"]).data)
    #expect(source.pages.map(\.size) == Array(repeating: CGSize(width: 612, height: 792), count: 2))
  }

  @Test(arguments: [
    "", "Not a PDF.", "%PDF-1.7\n", "%PDF-1.7\ntrailer\n<< /Root 1 0 R >>\n%%EOF",
  ])
  func refusesWhatIsNotAPDF(_ content: String) {
    #expect(throws: Problem.unreadable) { try folder.open(Data(content.utf8)) }
  }

  @Test func refusesAFileCutShortBeforeItsPages() {
    let whole = RawPDF.pages(["ONE"]).data
    #expect(throws: Problem.unreadable) { try folder.open(whole.prefix(60)) }
  }

  @Test func refusesAFolderAndReportsAMissingFile() {
    #expect(throws: Problem.unreadable) { try SourceFile(opening: folder.url) }
    #expect(throws: (any Error).self) {
      try SourceFile(opening: folder.url.appending(path: "nothing.pdf"))
    }
  }

  @Test func refusesATooLargeFileWithoutReadingIt() throws {
    let file = try folder.write(Data())
    let handle = try FileHandle(forWritingTo: file)
    // Sparse: it claims the size without taking up the disk.
    try handle.truncate(atOffset: UInt64(Limits.fileBytes) + 1)
    try handle.close()
    #expect(throws: Problem.fileTooLarge) { try SourceFile(opening: file) }
  }

  @Test func refusesTooManyPages() {
    let many = RawPDF.pages(Array(repeating: "X", count: Limits.pages + 1)).data
    #expect(throws: Problem.tooManyPages) { try folder.open(many) }
  }

  @Test(arguments: [-1, 0, 2_000_000_000])
  func survivesAFalsePageCount(_ count: Int) throws {
    var pdf = RawPDF.pages(["ONE"])
    pdf.objects[1] = "<< /Type /Pages /Kids [4 0 R] /Count \(count) /MediaBox [0 0 612 792] >>"
    let pages = try? folder.open(pdf.data).pages.count
    #expect(pages == nil || pages == 1)
  }

  @Test func survivesAPageTreeThatContainsItself() throws {
    var pdf = RawPDF.pages(["ONE"])
    pdf.objects[1] =
      "<< /Type /Pages /Parent 2 0 R /Kids [2 0 R 4 0 R] /Count 2 /MediaBox [0 0 612 792] >>"
    let pages = try? folder.open(pdf.data).pages.count
    #expect(pages == nil || pages.map { $0 <= 2 } == true)
  }

  @Test(arguments: [
    "[0 0 0 0]", "[0 0 0 100]", "[0 0 0.5 100]", "[0 0 14401 100]", "[0 0 100 1e9]",
    "[0 0 1e30 1e30]", "[1e9 1e9 1000000100 1000000100]",
  ])
  func refusesAnUnusablePageSize(_ box: String) {
    #expect(throws: Problem.self) { try folder.open(RawPDF.page("/MediaBox \(box)").data) }
  }

  /// PDF allows a box to be given from any two opposite corners.
  @Test func readsABoxWrittenBackwards() throws {
    let source = try folder.open(RawPDF.page("/MediaBox [100 200 -200 -200]").data)
    #expect(source.pages[0].size == CGSize(width: 300, height: 400))
  }

  @Test(arguments: [0, 90, 180, 270, -90, 450])
  func measuresATurnedPageTheWayItIsSeen(_ rotation: Int) throws {
    let page = try folder.open(
      RawPDF.page("/MediaBox [100 50 400 450] /Rotate \(rotation)").data
    ).pages[0]
    let onItsSide = rotation % 180 != 0
    #expect(
      page.size
        == (onItsSide ? CGSize(width: 400, height: 300) : CGSize(width: 300, height: 400)))
    // The corner the page begins at in its file goes where the turn puts it.
    let corner = CGPoint(x: 100, y: 50).applying(page.fromFile)
    let expected = [
      0: CGPoint.zero, 90: CGPoint(x: 0, y: 300), 180: CGPoint(x: 300, y: 400),
      270: CGPoint(x: 400, y: 0),
    ][((rotation % 360) + 360) % 360]
    #expect(corner == expected)
  }

  // MARK: Protected files

  private func protected(_ options: [CFString: Any]) throws -> Data {
    let data = NSMutableData()
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(
      CGContext(consumer: consumer, mediaBox: nil, options as CFDictionary))
    context.beginPDFPage(nil)
    context.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  @Test func refusesALockedFile() throws {
    let data = try protected([
      kCGPDFContextUserPassword: "open", kCGPDFContextOwnerPassword: "owner",
    ])
    #expect(throws: Problem.locked) { try folder.open(data) }
  }

  @Test func opensALockedFileWithItsPassword() throws {
    let data = try protected([
      kCGPDFContextUserPassword: "open", kCGPDFContextOwnerPassword: "owner",
    ])
    let file = try folder.write(data)
    for password in ["", "Open", "wrong"] {
      #expect(throws: Problem.wrongPassword) { try SourceFile(opening: file, password: password) }
    }
    for password in ["open", "owner"] {
      let source = try SourceFile(opening: file, password: password)
      let copy = try Export.data(for: source.pages)
      // The copy is a new file, and nobody needs a password for it.
      #expect(PDFDocument(data: copy)?.isEncrypted == false)
      #expect(source.digest == ContentDigest(of: data))
    }
  }

  /// Several threads need several readers, and each of those has to get past the lock.
  @Test func drawsALockedFileOnSeveralThreads() async throws {
    let data = try protected([
      kCGPDFContextUserPassword: "open", kCGPDFContextOwnerPassword: "owner",
    ])
    let source = try SourceFile(opening: folder.write(data), password: "open")
    let page = source.pages[0]
    await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<40 {
        group.addTask {
          (try? Pixels(width: 100, height: 100) { page.draw(in: $0) }.isBlack(20, 20)) ?? false
        }
      }
      for await isDrawn in group { #expect(isDrawn) }
    }
  }

  /// A password that opens a file doesn't make its maker's other wishes go away.
  @Test func aPasswordDoesNotLiftOtherRestrictions() throws {
    let allowed: CGPDFAccessPermissions = [.allowsHighQualityPrinting]
    let file = try folder.write(
      protected([
        kCGPDFContextUserPassword: "open", kCGPDFContextOwnerPassword: "owner",
        kCGPDFContextAccessPermissions: allowed.rawValue,
      ]))
    #expect(throws: Problem.locked) { try SourceFile(opening: file) }
    #expect(throws: Problem.restricted) { try SourceFile(opening: file, password: "open") }

    let open = try folder.write(
      protected([
        kCGPDFContextOwnerPassword: "owner", kCGPDFContextAccessPermissions: allowed.rawValue,
      ]))
    #expect(throws: Problem.restricted) { try SourceFile(opening: open, password: "owner") }
  }

  @Test func ignoresAPasswordNobodyAskedFor() throws {
    let file = try folder.write(RawPDF.pages(["ONE"]).data)
    #expect(try SourceFile(opening: file, password: "x").pageCount == 1)
  }

  /// macOS reads these permissions as a group, since in a PDF some of them include others.
  @Test(
    arguments: [
      [.allowsHighQualityPrinting],
      [.allowsHighQualityPrinting, .allowsContentCopying],
      [.allowsHighQualityPrinting, .allowsContentCopying, .allowsCommenting],
      [.allowsDocumentChanges, .allowsDocumentAssembly, .allowsCommenting],
    ] as [CGPDFAccessPermissions])
  func refusesAFileThatForbidsSomethingTheAppDoes(_ allowed: CGPDFAccessPermissions) throws {
    let data = try protected([
      kCGPDFContextOwnerPassword: "owner", kCGPDFContextAccessPermissions: allowed.rawValue,
    ])
    #expect(throws: Problem.restricted) { try folder.open(data) }
  }

  @Test func opensAnEncryptedFileThatForbidsNothing() throws {
    #expect(try folder.open(protected([kCGPDFContextOwnerPassword: "owner"])).pages.count == 1)
  }

  // MARK: Exceptions

  private static func fail() { NSException(name: .genericException, reason: "Made up.").raise() }

  @Test func catchesAnExceptionAndSaysWhichItWas() {
    #expect(exceptionThrown { Self.fail() }?.reason == "Made up.")
    var isDone = false
    #expect(exceptionThrown { isDone = true } == nil)
    #expect(isDone)
  }

  @Test func neverLendsOutADocumentAgainThatFailed() throws {
    let source = try folder.open(RawPDF.pages(["ONE"]).data)
    // Kept here, so that a new one can't be at the same address.
    let first = try #require(source.withPage(0) { $0.document } ?? nil)
    #expect(source.withPage(0) { $0.document === first } == true)
    source.withLentPage(0) { lent in
      #expect(lent.attempt { $0.document === first } == true)
      #expect(lent.attempt { _ in Self.fail() } == nil)
      var isAsked = false
      #expect(lent.attempt { _ in isAsked = true } == nil)
      #expect(!isAsked && lent.earlierFailures == 0)
    }
    let second = try #require(source.withPage(0) { $0.document } ?? nil)
    #expect(second !== first && second.page(at: 0)?.string?.contains("ONE") == true)
    #expect(source.withLentPage(0) { $0.earlierFailures } == 1)
    #expect(source.withPage(0) { $0.document === second } == true)
  }

  @Test func givesUpADocumentThatFailedAlsoIfTheWorkThrowsAfterwards() throws {
    let source = try folder.open(RawPDF.pages(["ONE"]).data)
    let first = try #require(source.withPage(0) { $0.document } ?? nil)
    #expect(throws: Problem.unreadable) {
      try source.withLentPage(0) { lent in
        _ = lent.attempt { _ in Self.fail() }
        throw Problem.unreadable
      }
    }
    #expect(source.withPage(0) { $0.document !== first } == true)
  }

  @Test("The same page can be drawn over and over from one open document, and of many pages it doesn't remember all")
  func keepsADocumentOpenForThePageInUse() throws {
    let source = try folder.open(RawPDF.pages((0..<40).map { "PAGE \($0)" }).data)
    let first = try #require(source.withPage(3) { $0.document } ?? nil)
    for number in 0..<200 {
      // Somebody changes the size of two pages at once.
      #expect(source.withPage(3 + number % 2) { $0.document === first } == true, "\(number)")
    }
    for page in 0..<40 { _ = source.withPage(page) { $0.string } }
    #expect(source.withPage(3) { $0.document !== first } == true, "it was let go with all that it remembered")
  }

  @Test("Whoever draws a page gets the document that has drawn it before")
  func givesOutTheDocumentThatKnowsThePage() throws {
    let source = try folder.open(RawPDF.pages(["ONE", "TWO"]).data)
    // Two at once need two documents.
    let (first, second) = try #require(
      source.withPage(0) { one in source.withPage(1) { two in (one.document, two.document) } } ?? nil)
    #expect(first !== second)
    for _ in 0..<5 {
      #expect(source.withPage(0) { $0.document === first } == true)
      #expect(source.withPage(1) { $0.document === second } == true)
    }
  }

  @Test func readsOnFromManyThreadsWhileDocumentsFail() throws {
    let source = try folder.open(RawPDF.pages(["ONE", "TWO"]).data)
    DispatchQueue.concurrentPerform(iterations: 400) { index in
      let isRight = source.withLentPage(index % 2) { lent in
        let isRight = lent.page.string?.contains(index % 2 == 0 ? "ONE" : "TWO") == true
        if index % 5 == 0 { _ = lent.attempt { _ in Self.fail() } }
        return isRight
      }
      #expect(isRight == true)
    }
    #expect(source.withLentPage(0) { $0.earlierFailures } == 80)
  }

  /// PDFKit throws while it draws a place to be removed that has two corners and not four.
  @Test(arguments: [0, 1, 2, 3])
  func survivesARemarkThatPDFKitCannotDraw(_ turns: Int) throws {
    var pdf = RawPDF.page(
      "/MediaBox [0 0 300 400] /Annots [6 0 R]",
      extra: ["<< /Type /Annot /Subtype /Redact /Rect [50 50 250 90] /QuadPoints [50 50 250 90] >>"])
    pdf.objects[3] = RawPDF.stream("0 0 0 rg 0 0 40 40 re f")
    var packet = Packet(try folder.open(pdf.data))
    for _ in 0..<turns { packet.turn([packet.pages[0].id]) }
    let page = packet.pages[0]
    let context = try #require(
      CGContext(
        data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.scaleBy(x: 0.9, y: 0.9)
    let (place, clip) = (context.ctm, context.boundingBoxOfClipPath)
    let isDrawn = page.draw(in: context)
    #expect(context.ctm == place && context.boundingBoxOfClipPath == clip)
    // A copy without the page would be worse than none.
    if !isDrawn { #expect(throws: Problem.pageFailed(1)) { try Export.data(for: [page]) } }
  }

  // MARK: Damage

  /// Not a search for bugs in macOS: it checks that our own code answers damage with an error.
  @Test func answersDamageWithAnErrorAndNotACrash() throws {
    let original = [UInt8](LeakyPacket.data)
    var random = SeededRandom(seed: 7_319)
    for _ in 0..<150 {
      var bytes = original
      for _ in 0..<Int.random(in: 1...12, using: &random) {
        bytes[Int.random(in: 9..<bytes.count, using: &random)] = UInt8.random(
          in: 0...255, using: &random)
      }
      guard let source = try? folder.open(Data(bytes)) else { continue }
      var packet = Packet(source)
      _ = try? Export.data(for: packet.pages)
      let mark = Mark.blackout(CGRect(x: 10, y: 10, width: 100, height: 100))
      try? packet.add(mark, to: packet.pages[0].id)
      _ = try? Export.data(for: packet.pages)
    }
  }
}

/// The same numbers every time, so a failure can be repeated.
struct SeededRandom: RandomNumberGenerator {
  private var state: UInt64
  init(seed: UInt64) { state = seed }
  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return state ^ (state >> 33)
  }
}
