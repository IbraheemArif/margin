import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What was blacked out and then cut off, in the window.
extension WindowTests {
  /// Cuts everything off page 1 but a part of it, measured from the top as it is seen.
  private func crop(_ desk: Desk, to area: CGRect) {
    let page = desk.pages[0]
    let frame = CGRect(x: area.minX, y: page.size.height - area.maxY, width: area.width, height: area.height)
    desk.model.cropping = CropFrame(page: page.id, box: .box(frame))
    desk.model.crop(isEverywhere: false)
  }

  private func lastLook(_ desk: Desk) throws -> CheckedCopy {
    desk.hand.command("s")
    #expect(desk.hand.wait(40) { desk.model.sheet != .lastLook(.working) })
    return try #require(desk.model.copyToSend)
  }

  /// The first page as somebody sees it who gets the copy, twice as large.
  private func picture(of copy: Data) throws -> (pixels: [UInt8], width: Int, height: Int) {
    let page = try #require(PDFDocument(data: copy)?.page(at: 0))
    let size = page.bounds(for: .cropBox).size
    let (width, height) = (Int((size.width * 2).rounded()), Int((size.height * 2).rounded()))
    var pixels = [UInt8](repeating: 255, count: width * height)
    let context = try #require(
      CGContext(
        data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: 2, y: 2)
    page.draw(with: .cropBox, to: context)
    return (pixels, width, height)
  }

  /// Where the edges are cut, in points: at the top, at the foot, at both, at all of them.
  @Test(
    "A copy of a cropped page shows just what the whole one shows there, with the black in its place",
    arguments: [(72, 0, 0, 0), (0, 0, 72, 0), (100, 0, 50, 0), (0, 40, 0, 0), (90, 30, 60, 50)])
  func croppedCopyIsAPartOfTheWhole(_ top: Int, _ left: Int, _ foot: Int, _ right: Int) async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      let area = try #require(desk.marks().first?.blackout?.area)
      let whole = try picture(of: try lastLook(desk).data)
      desk.model.closeSheet()
      let size = desk.pages[0].size
      desk.model.cropping = CropFrame(
        page: desk.pages[0].id,
        box: .box(
          CGRect(
            x: CGFloat(left), y: CGFloat(foot), width: size.width - CGFloat(left + right),
            height: size.height - CGFloat(top + foot))))
      desk.model.crop(isEverywhere: false)
      let copy = try lastLook(desk).data
      let part = try picture(of: copy)
      #expect(part.width == whole.width - 2 * (left + right) && part.height == whole.height - 2 * (top + foot))
      var (others, black) = (0, 0)
      for y in 0..<part.height {
        for x in 0..<part.width {
          let there = whole.pixels[(y + 2 * top) * whole.width + x + 2 * left]
          let here = part.pixels[y * part.width + x]
          if abs(Int(there) - Int(here)) > 90 { others += 1 }
          let point = CGPoint(x: Double(x) / 2 + Double(left), y: size.height - Double(y) / 2 - Double(top))
          if area.insetBy(dx: 1, dy: 1).contains(point), here < 40 { black += 1 }
        }
      }
      let all = Int((area.width - 2) * (area.height - 2) * 4)
      #expect(others < part.width * part.height / 2_000, "\(others) points differ")
      #expect(Double(black) > Double(all) * 0.97, "\(black) of \(all)")
      let text = try #require(PDFDocument(data: copy)?.string)
      #expect(!text.contains("5550104728") && !text.contains("Passport") && text.contains("Born"), "\(text)")
    }
  }

  @Test("What was blacked out, cropped away and shown again is still black, and not in the copy")
  func blackComesBackAfterACrop() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.marks().first?.blackout?.text == "Passport 5550104728")
      let id = desk.marks()[0].id
      crop(desk, to: CGRect(x: 40, y: 250, width: 530, height: 200))
      #expect(desk.pages[0].isTrimmed && desk.marks().isEmpty && desk.model.heldDetailCount == 0)
      #expect(!desk.desk.margin.notes.contains { $0.kind == .heldDetail }, "nobody sees it there")
      #expect(desk.model.hasWork && desk.model.packet.savedWork.version == 4)
      desk.model.showWhole([desk.pages[0].id])
      #expect(desk.marks().map(\.id) == [id])
      #expect(desk.hand.wait { desk.desk.margin.notes.contains { $0.detail == "Passport 5550104728" } })
      let copy = try lastLook(desk)
      #expect(copy.report.blackAreas == 1 && copy.report.alsoWritten.isEmpty)
      #expect(copy.data.range(of: Data("5550104728".utf8)) == nil)
      let text = try #require(PDFDocument(data: copy.data)?.string)
      #expect(!text.contains("5550104728") && !text.contains("Passport") && text.contains("Born"), "\(text)")
    }
  }

  @Test("A name that was cropped away with its black is still looked for, and still offered")
  func cutOffNamesAreStillHeld() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      let offer = "The same is written on page 2."
      #expect(desk.hand.wait { desk.model.message?.title == offer })
      crop(desk, to: CGRect(x: 40, y: 250, width: 530, height: 200))
      #expect(desk.model.isSaid(SameElsewhere.id), "the name on page 2 is as much of a secret as before")
      let copy = try lastLook(desk)
      #expect(copy.report.alsoWritten.map(\.page) == [2] && copy.report.blackAreas == 0)
      desk.model.leaveSheet()
      #expect(desk.model.message?.title == offer)
      desk.model.messages.endShown(.action)
      #expect(desk.marks(1).first?.blackout?.text == "Nora Ellis")
    }
  }
}
