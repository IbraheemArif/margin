import CoreGraphics
import PDFKit

extension Page {
  /// How many dots of its picture there are for each point of the page, if nothing else than one picture is seen on it,
  /// as on a scan. Drawn with more pixels than that, it shows nothing more. Nil if there is anything else on it.
  public var dots: CGFloat? {
    switch sheet.content {
    case .picture(let picture): CGFloat(picture.image.width) / max(sheet.whole.size.width, 1)
    case .file(let file, let index): file.withPage(index, Self.dots) ?? nil
    }
  }

  private static func dots(of page: PDFPage) -> CGFloat? {
    // Nearly every page is ruled out here, and only then its drawing instructions are read.
    guard let drawing = page.pageRef, let width = PageLook.pictureWidth(drawing) else { return nil }
    let content = CopyContent(drawing)
    guard content.availablePictures == 1, content.pictures.count == 1, content.fills == 0, content.others == 0,
      content.texts.allSatisfy(\.isInvisible), page.annotations.isEmpty
    else { return nil }
    let place = content.pictures[0].place
    let across = hypot(place.a, place.b)
    return across > 1 ? CGFloat(width) / across : nil
  }
}
