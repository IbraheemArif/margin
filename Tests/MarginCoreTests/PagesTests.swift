import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import MarginCore

/// Reordering, turning, adding and taking out pages, and putting back what was held back.
struct PagesTests {
  let folder: TemporaryFolder
  var packet: Packet
  let ids: [Page.ID]

  init() throws {
    folder = try TemporaryFolder()
    packet = Packet(try folder.open(RawPDF.pages(["A", "B", "C", "D", "E"]).data))
    ids = packet.pages.map(\.id)
  }

  /// The pages that would be sent, by their place in the original.
  private var order: String { letters(packet) }

  private func letters(_ packet: Packet) -> String {
    packet.pages.map { page in
      ids.firstIndex(of: page.id).map { String("ABCDE".dropFirst($0).prefix(1)) } ?? "+"
    }.joined()
  }

  // MARK: Order

  @Test(arguments: [
    ([0], 4, "BCDEA"), ([4], 0, "EABCD"), ([1, 3], 0, "BDACE"), ([3, 1], 3, "ACEBD"),
    ([0, 1], 1, "CABDE"), ([0, 2, 4], 2, "BDACE"), ([0, 1, 2, 3, 4], 0, "ABCDE"),
  ])
  mutating func movesSeveralPagesTogether(_ chosen: [Int], _ target: Int, _ result: String) {
    packet.move(chosen.map { ids[$0] }, to: target)
    #expect(order == result)
    #expect(packet.canUndo == (result != "ABCDE"))
    packet.undo()
    #expect(order == "ABCDE")
  }

  @Test mutating func ignoresAMoveToNowhere() {
    packet.move([ids[0], ids[1]], to: 4)
    packet.move([ids[0]], to: -1)
    packet.move([UUID()], to: 0)
    packet.move([], to: 0)
    #expect(order == "ABCDE" && !packet.canUndo)
  }

  // MARK: Holding back

  @Test(arguments: [(0, "CABE"), (1, "ACBE"), (2, "ABCE"), (3, "ABEC")])
  mutating func aPageIsPutBackBetweenOthers(_ gap: Int, _ result: String) throws {
    try packet.takeOut([ids[2], ids[3]])
    packet.putBack(ids[2], at: gap)
    #expect(order == result && packet.heldBack.map(\.id) == [ids[3]])
    #expect(packet.undoName == "Put Back Page")
    packet.undo()
    #expect(order == "ABE" && packet.heldBack.map(\.id) == [ids[2], ids[3]], "in one step, and where they were")
    packet.redo()
    #expect(order == result)
    for wrong in [-1, 6] { packet.putBack(ids[3], at: wrong) }
    packet.putBack(ids[0], at: 0)
    #expect(order == result, "there is no such place, and that one isn't held back")
  }

  @Test mutating func aPageTakenOutIsHeldAndNotSent() throws {
    try packet.add(.box(CGRect(x: 10, y: 10, width: 90, height: 90)), to: ids[2])
    try packet.takeOut(ids[2])
    #expect(order == "ABDE" && packet.undoName == "Leave Out Page")
    #expect(packet.heldBack.map(\.id) == [ids[2]])
    guard case .page(let page, let gap)? = packet.heldBack.first?.kind else {
      Issue.record("It isn't held as a page.")
      return
    }
    #expect(gap == 2 && page.marks.count == 1)
    #expect(
      try text(of: Export.data(for: packet.pages)).split(separator: "\n") == ["A", "B", "D", "E"])
    packet.putBack(ids[2])
    #expect(order == "ABCDE" && packet.heldBack.isEmpty && packet.pages[2].marks.count == 1)
    #expect(packet.undoName == "Put Back Page")
  }

  /// It goes back beside its neighbours, wherever those are by then.
  @Test mutating func aPageGoesBackWhereItWasAfterOtherChanges() throws {
    try packet.takeOut(ids[2])
    packet.move(ids[4], to: 0)
    try packet.takeOut(ids[0])
    packet.turn([ids[1]])
    try packet.insert(folder.open(RawPDF.pages(["X"]).data, as: "x.pdf"), at: 0)
    #expect(order == "+EBD")
    packet.putBack(ids[2])
    #expect(order == "+EBCD")
    packet.putBack(ids[0])
    #expect(order == "+EABCD" && packet.heldBack.isEmpty)
  }

  @Test mutating func takesOutSeveralPagesInOneStep() throws {
    try packet.takeOut([ids[4], ids[0]])
    #expect(order == "BCD" && packet.heldBack.map(\.id) == [ids[0], ids[4]])
    packet.undo()
    #expect(order == "ABCDE" && !packet.canUndo)
    #expect(throws: Problem.lastPage) { try packet.takeOut(ids) }
    #expect(order == "ABCDE" && !packet.canUndo)
  }

  @Test mutating func aCoveredAreaSaysWhatItHidesAndCanBePutBack() throws {
    let area = CGRect(x: 60, y: 690, width: 80, height: 30)
    let mark = Mark.blackout(area, text: "555-0104", reason: "The same number as on page 1")
    try packet.add(mark, to: ids[1])
    try packet.takeOut(ids[0])
    #expect(packet.heldBack.map(\.id) == [ids[0], mark.id])
    guard case .area(let blackout, let page)? = packet.heldBack.last?.kind else {
      Issue.record("It isn't held as an area.")
      return
    }
    #expect(page == ids[1] && blackout.text == "555-0104")
    #expect(blackout.reason == "The same number as on page 1" && blackout.area == area)

    // Other work in between doesn't matter, and neither does putting back something twice.
    try packet.add(.box(CGRect(x: 10, y: 10, width: 90, height: 90)), to: ids[1])
    packet.putBack(mark.id)
    packet.putBack(mark.id)
    #expect(packet.heldBack.map(\.id) == [ids[0]] && !packet.pages[0].hasBlackout)
    #expect(packet.pages[0].marks.count == 1 && packet.undoName == "Put Back")
    #expect(try text(of: Export.data(for: packet.pages)).contains("B"))
    packet.undo()
    #expect(packet.pages[0][mark.id] == mark)
  }

  /// Nobody could see what they were putting back on a page that isn't there.
  @Test mutating func whatIsOnAHeldPageStaysAsItIs() throws {
    let mark = Mark.blackout(CGRect(x: 60, y: 690, width: 80, height: 30))
    try packet.add(mark, to: ids[1])
    try packet.takeOut(ids[1])
    packet.putBack(mark.id)
    packet.delete(marks: [mark.id])
    #expect(throws: Problem.unusableMark) { try packet.move(mark: mark.id, by: .zero) }
    packet.turn([ids[1]])
    packet.putBack(ids[1])
    #expect(packet.pages[1][mark.id] == mark && packet.pages[1].turn == .none)
  }

  // MARK: Turning

  /// Finds coloured areas in a drawn page, which says where things really are.
  private func place(of colour: [UInt8], on page: Page) throws -> CGRect {
    let picture = try Pixels(width: Int(page.size.width), height: Int(page.size.height)) {
      page.draw(in: $0)
    }
    var found = CGRect.null
    for row in 0..<picture.height {
      for column in 0..<picture.width where picture[column, row] == colour {
        found = found.union(CGRect(x: column, y: row, width: 1, height: 1))
      }
    }
    return found
  }

  @Test(arguments: [0, 90, 180, 270], 1...4)
  func turnsMarksWithThePage(_ rotation: Int, _ turns: Int) throws {
    let pdf = RawPDF.page(
      "/MediaBox [0 0 300 400] /Rotate \(rotation)", content: "1 0 1 rg 40 50 60 30 re f")
    var packet = Packet(try folder.open(pdf.data, as: "turn.pdf"))
    let page = packet.firstPage
    let before = try place(of: [255, 0, 255], on: packet.pages[0])
    let cover = Mark.blackout(before)
    try packet.add(cover, to: page)
    for _ in 0..<turns { packet.turn([page]) }

    let seen = packet.pages[0]
    let expected = QuarterTurn(turns).size(
      rotation % 180 == 0 ? CGSize(width: 300, height: 400) : CGSize(width: 400, height: 300))
    #expect(seen.size == expected && seen.turn == QuarterTurn(turns))
    // The mark still covers the magenta, so none of it is left, and it covers nothing else.
    #expect(try place(of: [255, 0, 255], on: seen) == .null)
    let mark = try #require(seen[cover.id])
    #expect(try place(of: [0, 0, 0], on: seen) == mark.frame)
    #expect(
      packet.pages[0].size == expected && packet.undoName == "Turn Page")
    for _ in 0..<turns { packet.undo() }
    #expect(packet.pages[0][cover.id] == cover && packet.pages[0].turn == .none)
  }

  /// Words put on a page lie on their side when it is turned, and new ones are upright.
  @Test func turnsWordsAndSignaturesWithThePage() throws {
    for mark in OrdinaryExportTests.oneOfEach {
      var packet = packet
      try packet.add(mark, to: ids[0])
      let size = packet.pages[0].size
      let upright = try Pixels(width: 612, height: 792) { packet.pages[0].drawMarks(in: $0) }
      packet.turn([ids[0]])
      let page = packet.pages[0]
      let turned = try Pixels(width: 792, height: 612) { page.drawMarks(in: $0) }
      var (same, all) = (0, 0)
      for row in stride(from: 0, to: 300, by: 1) {
        for column in 0..<300 where upright[column, row][1] < 100 {
          all += 1
          // A quarter turn clockwise takes (x, y) to (y, width - x).
          if turned[row, Int(size.width) - 1 - column][1] < 160 { same += 1 }
        }
      }
      #expect(all > 20 || mark.ink == .yellow, "\(mark.kind)")
      // Small letters are softened a little differently on their side.
      #expect(same >= all * 3 / 4, "\(mark.kind): \(same) of \(all)")
      for _ in 0..<3 { packet.turn([ids[0]]) }
      let back = try #require(packet.pages[0][mark.id])
      #expect(back.turn == mark.turn && abs(back.frame.minX - mark.frame.minX) < 1e-6)
      #expect(abs(back.frame.maxY - mark.frame.maxY) < 1e-6)
    }
  }

  @Test mutating func textCanStillBeWidenedAfterTurning() throws {
    let mark = Mark.text(
      String(repeating: "word ", count: 30), at: CGPoint(x: 100, y: 500), on: packet.pages[0])
    try packet.add(mark, to: ids[0])
    packet.turn([ids[0]])
    let turned = try #require(packet.pages[0][mark.id])
    #expect(Set(turned.handles.keys) == [.top, .bottom])
    try packet.resize(mark: mark.id, .bottom, to: CGPoint(x: 0, y: turned.frame.maxY - 100))
    let narrow = try #require(packet.pages[0][mark.id]).frame
    #expect(abs(narrow.height - 100) < 1e-6 && narrow.width > turned.frame.width * 1.8)
    #expect(abs(narrow.maxX - turned.frame.maxX) < 1e-6)
  }

  // MARK: Pages from elsewhere

  @Test mutating func insertsChosenPagesAtAPlace() throws {
    let other = try folder.open(RawPDF.pages(["X", "Y", "Z"]).data, as: "other.pdf")
    try packet.insert(other, pages: [2, 0, 7], at: 1)
    #expect(order == "A++BCDE" && packet.undoName == "Insert Pages")
    #expect(
      try text(of: Export.data(for: packet.pages)).split(separator: "\n").prefix(4)
        == ["A", "Z", "X", "B"])
    packet.undo()
    #expect(order == "ABCDE" && packet.sources.count == 2)
    packet.redo()
    #expect(order == "A++BCDE")
    try packet.insert(other, pages: [1], at: 99)
    #expect(order == "A++BCDE+")
  }

  @Test mutating func heldPagesCountTowardsTheLimit() throws {
    try packet.takeOut([ids[0], ids[1]])
    let many = RawPDF.pages(Array(repeating: "X", count: Limits.pages - 4)).data
    #expect(throws: Problem.tooManyPages) {
      try packet.append(folder.open(many, as: "many.pdf"))
    }
  }

  static func picture(_ width: Int, _ height: Int) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0, green: 0.5, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height / 4))
    return try #require(context.makeImage())
  }

  @Test mutating func insertsAPhotoAsAPage() throws {
    let photo = try PagePicture(Self.picture(400, 300))
    try packet.insert(photo, at: 2)
    let page = packet.pages[2]
    #expect(page.size == CGSize(width: 792, height: 594) && packet.pages.count == 6)
    #expect(packet.undoName == "Insert Picture" && packet.pictures.map(\.digest) == [photo.digest])
    let copy = try #require(PDFDocument(data: Export.data(for: packet.pages)))
    let copied = try #require(copy.page(at: 2))
    let drawn = try Pixels(width: 792, height: 594) { copied.draw(with: .mediaBox, to: $0) }
    #expect(drawn[100, 50][0] > 200 && drawn[100, 50][1] < 60)
    #expect(drawn[700, 500][0] < 60 && drawn[700, 500][1] > 90)
    packet.undo()
    #expect(packet.pages.count == 5 && packet.pictures.isEmpty)
  }

  /// Cameras write down where they were, and this app shouldn't pass that on.
  @Test func leavesOutWhatACameraWroteIntoAPhoto() throws {
    let file = NSMutableData()
    let target = try #require(
      CGImageDestinationCreateWithData(file, UTType.jpeg.identifier as CFString, 1, nil))
    let details: [CFString: Any] = [
      kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "CAMERA-MODEL"],
      kCGImagePropertyGPSDictionary: [
        kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N",
      ],
      // Taken with the camera on its side.
      kCGImagePropertyOrientation: 6,
    ]
    CGImageDestinationAddImage(target, try Self.picture(400, 300), details as CFDictionary)
    try #require(CGImageDestinationFinalize(target))
    #expect((file as Data).range(of: Data("CAMERA-MODEL".utf8)) != nil)

    let picture = try PagePicture(reading: file as Data)
    #expect(picture.data.range(of: Data("CAMERA-MODEL".utf8)) == nil)
    let source = try #require(CGImageSourceCreateWithData(picture.data as CFData, nil))
    let facts = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(facts[kCGImagePropertyGPSDictionary] == nil)
    // Upright now, for good.
    #expect(picture.image.width == 300 && picture.image.height == 400)
    #expect(picture.pageSize == CGSize(width: 594, height: 792))
  }

  @Test func refusesWhatIsNotAPicture() {
    for data in [Data(), Data("text".utf8), RawPDF.pages(["A"]).data.prefix(40)] {
      #expect(throws: Problem.unreadablePicture) { try PagePicture(reading: data) }
      #expect(throws: Problem.unreadablePicture) { try PagePicture(stored: data) }
    }
  }

  // MARK: Cropping

  @Test mutating func aCroppedPageKeepsItsMarksAndCanBeShownWhole() throws {
    let page = packet.pages[0]
    let size = page.size
    let inside = Mark.box(CGRect(x: 120, y: 220, width: 60, height: 40))
    let outside = Mark.box(CGRect(x: 10, y: 10, width: 40, height: 30))
    for mark in [inside, outside] { try packet.add(mark, to: page.id) }
    let area = CGRect(x: 100, y: 200, width: 300, height: 250)
    try packet.crop([page.id: area])
    #expect(packet.pages[0].size == area.size && packet.pages[0].isTrimmed && packet.undoName == "Crop Page")
    #expect(packet.pages[0].marks.map(\.frame) == [CGRect(x: 20, y: 20, width: 60, height: 40)])
    #expect(packet.pages[0].look != page.look)
    // Cropped once more, turned, kept and brought back, it is still the same part.
    try packet.crop([page.id: CGRect(x: 10, y: 10, width: 200, height: 100)])
    packet.turn([page.id])
    #expect(packet.pages[0].size == CGSize(width: 100, height: 200))
    let work = try SavedWork(reading: SavedWork(packet).data())
    #expect(work.version == 4, "a mark is cut off")
    let back = try Packet(restoring: work, files: packet.sources)
    #expect(back.pages[0].size == CGSize(width: 100, height: 200) && back.pages[0].look == packet.pages[0].look)
    #expect(back.pages[0].marks == packet.pages[0].marks)
    packet.uncrop([page.id])
    #expect(packet.pages[0].size == CGSize(width: size.height, height: size.width) && !packet.pages[0].isTrimmed)
    packet.turn([page.id], by: QuarterTurn(3))
    #expect(abs(packet.pages[0].marks[0].frame.minX - inside.frame.minX) < 0.01)
    #expect(abs(packet.pages[0].marks[0].frame.minY - inside.frame.minY) < 0.01)
    for _ in 0..<5 { packet.undo() }
    #expect(packet.pages[0].look == page.look && packet.pages[0].marks == [inside, outside])
  }

  @Test mutating func whatIsCutOffIsNotInTheCopy() throws {
    let page = packet.pages[0]
    let all = try #require(PDFDocument(data: Export.data(for: packet.pages)))
    let words = try #require(all.page(at: 0)?.string)
    #expect(!words.isEmpty)
    try packet.crop([page.id: CGRect(x: 0, y: 0, width: 40, height: 40)])
    let copy = try Export.data(for: packet.pages)
    let pages = try #require(PDFDocument(data: copy))
    #expect(pages.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 40, height: 40))
    #expect(pages.page(at: 0)?.string?.isEmpty != false)
    // The others are as they were, with their words.
    #expect(pages.page(at: 1)?.string == all.page(at: 1)?.string)
    _ = try LastLook.report(on: copy, for: LastLook.Request(pages: packet.pages, hidden: Hidden(in: packet)))
  }

  // MARK: Straightening

  @Test mutating func aStraightenedPageCanBeUndoneAndRestored() throws {
    let scan = try PagePicture(Self.picture(306, 396))
    let size = CGSize(width: 600, height: 780)
    try packet.replace(ids[1], with: scan, size: size)
    #expect(order == "ABCDE" && packet.pages[1].size == size && packet.pages[1].hasOriginal)
    #expect(packet.pages[1].picture?.digest == scan.digest && packet.pages[1].source == nil)
    #expect(packet.undoName == "Straighten Page")
    packet.undo()
    #expect(packet.pages[1].source?.index == 1 && !packet.pages[1].hasOriginal)
    packet.redo()
    // A second try still goes back to the page itself.
    try packet.replace(ids[1], with: PagePicture(Self.picture(612, 792)), size: size)
    packet.turn([ids[1]])
    try packet.restoreOriginal(of: ids[1])
    #expect(packet.pages[1].source?.index == 1 && !packet.pages[1].hasOriginal)
    #expect(packet.pages[1].turn == QuarterTurn(1) && packet.pages[1].size.width == 792)
  }

  /// A black area that stayed put while the words under it moved would be sent beside them.
  @Test mutating func marksFollowAStraightenedPage() throws {
    let scan = try PagePicture(Self.picture(306, 396))
    let size = CGSize(width: 612, height: 792)
    let cover = Mark.blackout(CGRect(x: 100, y: 100, width: 80, height: 20))
    let note = Mark.text("note", at: CGPoint(x: 100, y: 300), on: packet.pages[0])
    try packet.add(cover, to: ids[0])
    try packet.add(note, to: ids[0])
    #expect(throws: Problem.marksWouldShift) {
      try packet.replace(ids[0], with: scan, size: size)
    }
    #expect(packet.pages[0].source != nil)

    let turn = CGAffineTransform(rotationAngle: 0.05)
    try packet.replace(ids[0], with: scan, size: size) { $0.applying(turn) }
    let area = try #require(packet.pages[0][cover.id]).frame
    for corner in [(100, 100), (180, 100), (180, 120), (100, 120)] {
      let moved = CGPoint(x: corner.0, y: corner.1).applying(turn)
      #expect(area.insetBy(dx: -1e-9, dy: -1e-9).contains(moved))
    }
    #expect(abs(try #require(packet.pages[0][note.id]).frame.height - note.frame.height) < 1e-9)
    packet.undo()
    #expect(packet.pages[0].marks == [cover, note])
    // Nor may one be lost because its new place is off the page.
    #expect(throws: Problem.marksWouldShift) {
      try packet.replace(ids[0], with: scan, size: size) { CGPoint(x: $0.x + 5_000, y: $0.y) }
    }
  }

  // MARK: Threads

  /// The window, the small pages and an export all draw from the same file at once.
  @Test func canBeDrawnByManyThreadsAtOnce() async throws {
    let packet = Packet(try folder.open(LeakyPacket.data, as: "leaky.pdf"))
    func drawn(_ page: Page) -> Data? {
      guard
        let context = CGContext(
          data: nil, width: 300, height: 400, bitsPerComponent: 8, bytesPerRow: 1200,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return nil }
      guard page.draw(in: context), let memory = context.data else { return nil }
      return Data(bytes: memory, count: 400 * 1200)
    }
    let alone = packet.pages.map(drawn)
    await withTaskGroup(of: Bool.self) { group in
      for round in 0..<200 {
        group.addTask { drawn(packet.pages[round % 2]) == alone[round % 2] }
      }
      for await isSame in group { #expect(isSame) }
    }
    #expect(alone[0] != nil && alone[0] != alone[1])
  }
}
