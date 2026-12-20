import CoreGraphics
import Foundation

extension SourceFile {
  /// A file with one empty page, to be put among others.
  public static func blank(_ size: CGSize) throws -> SourceFile {
    guard Sheet.isUsable(size) else { throw Problem.unusablePage(1) }
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { throw Problem.unusablePage(1) }
    context.beginPDFPage(nil)
    context.endPDFPage()
    context.closePDF()
    // It lies nowhere on this Mac, so no copy can ever be in its way.
    return try SourceFile(contents: data as Data, from: URL(filePath: "/dev/null/" + blankName))
  }

  private static let blankName = "Blank page.pdf"

  /// Whether it is one of those, also when it was kept with the work and read back from there.
  var isBlank: Bool {
    url.lastPathComponent == Self.blankName && ["/dev/null", "/added"].contains(url.deletingLastPathComponent().path)
  }
}
