import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

struct PictureDotsTests {
  let folder: TemporaryFolder

  init() throws { folder = try TemporaryFolder() }

  private func picture(_ width: Int, _ height: Int) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue))
    context.setFillColor(gray: 0.8, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }

  private func page(_ draw: (CGContext) throws -> Void) throws -> Page {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 600, height: 800)
    let context = try #require(CGDataConsumer(data: data).flatMap { CGContext(consumer: $0, mediaBox: &box, nil) })
    context.beginPDFPage(nil)
    try draw(context)
    context.endPDFPage()
    context.closePDF()
    return try folder.open(data as Data).pages[0]
  }

  @Test("A scan says how fine it is, also if the picture is only a part of the page or lies on its side")
  func scan() throws {
    let fine = try picture(1_200, 1_600)
    let whole = try page { $0.draw(fine, in: CGRect(x: 0, y: 0, width: 600, height: 800)) }
    #expect(try abs(#require(whole.dots) - 2) < 0.001)
    let half = try page { $0.draw(fine, in: CGRect(x: 100, y: 100, width: 300, height: 400)) }
    #expect(try abs(#require(half.dots) - 4) < 0.001)
    let turned = try page { context in
      context.translateBy(x: 600, y: 0)
      context.rotate(by: .pi / 2)
      context.draw(try picture(1_600, 1_200), in: CGRect(x: 0, y: 0, width: 800, height: 600))
    }
    #expect(try abs(#require(turned.dots) - 2) < 0.001)
    let own = Page(Sheet(try PagePicture(fine), size: CGSize(width: 300, height: 400)))
    #expect(own.dots == 4)
  }

  @Test("A page with anything else on it doesn't say so, because print is as fine as it is drawn")
  func more() throws {
    let fine = try picture(1_200, 1_600)
    let withLines = try page { context in
      context.draw(fine, in: CGRect(x: 0, y: 0, width: 600, height: 800))
      context.fill(CGRect(x: 100, y: 100, width: 300, height: 1))
    }
    #expect(withLines.dots == nil)
    let twoPictures = try page { context in
      context.draw(fine, in: CGRect(x: 0, y: 0, width: 600, height: 800))
      context.draw(try picture(400, 300), in: CGRect(x: 0, y: 0, width: 400, height: 300))
    }
    #expect(twoPictures.dots == nil)
    #expect(try folder.open(RawPDF.pages(["ONE"]).data).pages[0].dots == nil)
  }
}
