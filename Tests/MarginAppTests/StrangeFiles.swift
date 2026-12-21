import AppKit
import CoreText
import DeskKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Made-up PDFs that are very large or strange, made here with Core Graphics and PDFKit. Nobody in
/// them exists, and nothing comes from anywhere else.
enum StrangeFiles {
  static let letter = CGSize(width: 612, height: 792)

  // MARK: Large

  /// Full pages of text that say which one they are. Every page has the word "premises", and a
  /// line at its foot with a name, a phone number and an email address.
  static func text(_ pages: Int) -> Data {
    let words = """
      the tenant agrees to pay the sum of one thousand two hundred dollars on the first day of each \
      month and to keep the premises in good repair except for ordinary wear while the owner shall \
      give notice in writing before entering
      """.split(separator: " ")
    return pdf(pages) { context, number in
      write("Part \(number)", size: 28, at: CGPoint(x: 72, y: 700), in: context)
      var text = ""
      var next = number * 7
      while text.count < 3_000 {
        text += words[(next * 17 + next / 5) % words.count] + (next % 13 == 0 ? ". " : " ")
        next += 1
      }
      paragraph(text, size: 11, in: CGRect(x: 72, y: 90, width: 468, height: 590), context: context)
      write(
        "Questions to Nora Ellis, 555-01\(String(format: "%02d", number % 100)) or nora.ellis@example.com",
        size: 9, at: CGPoint(x: 72, y: 50), in: context)
    }
  }

  /// Pages that are only pictures, as a scanner makes them: a JPEG of about `bytes` for each,
  /// with a line of print on it and the grain of paper.
  static func scans(_ pages: Int, bytes: Int) -> Data {
    let (width, height) = (2_480, 3_208)
    let grain = noise(side: 509)
    var quality = 0.8
    return pdf(pages) { context, number in
      guard
        let picture = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return }
      picture.setFillColor(CGColor(srgbRed: 0.95, green: 0.94, blue: 0.9, alpha: 1))
      picture.fill(CGRect(x: 0, y: 0, width: width, height: height))
      // The grain lies differently on each page, so no two pictures are the same.
      picture.setAlpha(0.35)
      let shift = CGFloat((number * 97) % 509)
      for x in stride(from: -shift, to: CGFloat(width), by: 509) {
        for y in stride(from: -shift / 2, to: CGFloat(height), by: 509) {
          if let grain { picture.draw(grain, in: CGRect(x: x, y: y, width: 509, height: 509)) }
        }
      }
      picture.setAlpha(1)
      picture.scaleBy(x: CGFloat(width) / letter.width, y: CGFloat(height) / letter.height)
      for line in 0..<6 {
        write(
          line == 0 ? "Scanned page \(number)" : "Received with thanks on the premises, line \(line)",
          size: line == 0 ? 28 : 14, at: CGPoint(x: 72, y: 690 - CGFloat(line) * 40), in: picture)
      }
      guard let image = picture.makeImage() else { return }
      var jpeg = self.jpeg(image, quality: quality)
      // The first page finds how much it may be squeezed to come near the size asked for.
      if number == 1 {
        for _ in 0..<6 where abs(jpeg.count - bytes) > bytes / 8 {
          quality = min(max(quality * (jpeg.count > bytes ? 0.8 : 1.15), 0.05), 1)
          jpeg = self.jpeg(image, quality: quality)
        }
      }
      guard let provider = CGDataProvider(data: jpeg as CFData),
        let embedded = CGImage(
          jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
      else { return }
      context.draw(embedded, in: CGRect(origin: .zero, size: letter))
    }
  }

  /// One page of five by five metres, a plan with a grid and words all over it.
  static func huge() -> Data {
    let side: CGFloat = 500 / 2.54 * 72
    return pdf(1, size: CGSize(width: side, height: side)) { context, _ in
      context.setStrokeColor(gray: 0.6, alpha: 1)
      context.setLineWidth(2)
      for step in stride(from: CGFloat(0), through: side, by: 200) {
        context.strokeLineSegments(between: [
          CGPoint(x: step, y: 0), CGPoint(x: step, y: side), CGPoint(x: 0, y: step), CGPoint(x: side, y: step),
        ])
      }
      for row in 0..<14 {
        for column in 0..<14 {
          write(
            "Room \(row)-\(column) on the premises", size: 40,
            at: CGPoint(x: 60 + CGFloat(column) * 1_000, y: 120 + CGFloat(row) * 1_000), in: context)
        }
      }
    }
  }

  /// Pages of many sizes, some lying on their side in the file, some turned by the file.
  static func mixed() -> Data {
    let sizes: [CGSize] = [
      CGSize(width: 298, height: 420), letter, CGSize(width: 792, height: 612), CGSize(width: 2_384, height: 3_370),
      CGSize(width: 3_370, height: 2_384), CGSize(width: 200, height: 2_000), CGSize(width: 2_000, height: 200),
      CGSize(width: 612, height: 1_008), CGSize(width: 14_400, height: 72),
    ]
    let data = pdf(sizes.count * 4, sizes: { sizes[($0 - 1) % sizes.count] }) { context, number in
      let size = sizes[(number - 1) % sizes.count]
      write(
        "Page \(number) of the premises, \(Int(size.width)) by \(Int(size.height))", size: 12,
        at: CGPoint(x: 20, y: size.height - 40), in: context)
      context.stroke(CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4))
    }
    // The file says how each is turned, the way scanners and other apps save it.
    guard let document = PDFDocument(data: data) else { return data }
    for index in 0..<document.pageCount { document.page(at: index)?.rotation = (index % 4) * 90 }
    return document.dataRepresentation() ?? data
  }

  /// Pages of one point and a few points.
  static func tiny() -> Data {
    let sizes = [
      CGSize(width: 1, height: 1), CGSize(width: 3, height: 2), CGSize(width: 1, height: 400),
      CGSize(width: 12, height: 12),
    ]
    return pdf(sizes.count, sizes: { sizes[$0 - 1] }) { context, number in
      context.setFillColor(gray: 0.2, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: sizes[number - 1].width / 2, height: sizes[number - 1].height / 2))
    }
  }

  // MARK: Forms, comments and links

  /// A form of `pages` pages with `fields` text fields in all, spread evenly.
  static func form(pages: Int, fields: Int) -> Data {
    let blank = pdf(pages) { context, number in
      write("Application, page \(number)", size: 20, at: CGPoint(x: 54, y: 740), in: context)
    }
    guard let document = PDFDocument(data: blank) else { return blank }
    let each = (fields + pages - 1) / pages
    var made = 0
    for index in 0..<pages {
      guard let page = document.page(at: index) else { continue }
      for slot in 0..<each where made < fields {
        let (column, row) = (slot % 3, slot / 3)
        let place = CGRect(
          x: 54 + CGFloat(column) * 180, y: 700 - CGFloat(row + 1) * 26, width: 160, height: 18)
        let field = PDFAnnotation(bounds: place, forType: .widget, withProperties: nil)
        field.widgetFieldType = .text
        field.fieldName = "Field \(made + 1)"
        page.addAnnotation(field)
        made += 1
      }
    }
    return document.dataRepresentation() ?? blank
  }

  /// Comments that are in the file: `each` boxes on each of `pages` pages.
  static func comments(pages: Int, each: Int) -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    var kids: [Int] = []
    let parent = raw.reserve()
    for number in 1...pages {
      let content = raw.add(RawFile.stream("BT /F1 18 Tf 72 720 Td (Comments on the premises, page \(number)) Tj ET"))
      let page = raw.reserve()
      let notes = (0..<each).map { index in
        let (x, y) = (20 + Double(index % 100) * 5.7, 20 + Double(index / 100 % 120) * 6)
        return raw.add(
          "<< /Type /Annot /Subtype /Square /Rect [\(x) \(y) \(x + 5) \(y + 5)] /C [0.9 0.2 0.1] /P \(page) 0 R /Contents (Note \(index)) >>"
        )
      }
      raw.set(
        page,
        "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> /Annots [\(notes.map { "\($0) 0 R" }.joined(separator: " "))] >>"
      )
      kids.append(page)
    }
    raw.set(parent, "<< /Type /Pages /Kids [\(kids.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(pages) >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw.data
  }

  /// `pages` pages with `links` links between them in all, and a table of contents of `entries`
  /// entries, `depth` deep along its first branch.
  static func links(pages: Int, links: Int, entries: Int, depth: Int) -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let parent = raw.reserve()
    let pageIDs = (0..<pages).map { _ in raw.reserve() }
    let each = (links + pages - 1) / pages
    for (index, id) in pageIDs.enumerated() {
      let content = raw.add(RawFile.stream("BT /F1 14 Tf 72 740 Td (Chapter \(index + 1) of the premises) Tj ET"))
      let annots = (0..<each).map { slot in
        let (x, y) = (40 + Double(slot % 10) * 55, 60 + Double(slot / 10) * 30)
        return raw.add(
          "<< /Type /Annot /Subtype /Link /Rect [\(x) \(y) \(x + 50) \(y + 20)] /Border [0 0 1] /Dest [\(pageIDs[(index + slot + 1) % pages]) 0 R /Fit] >>"
        )
      }
      raw.set(
        id,
        "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> /Annots [\(annots.map { "\($0) 0 R" }.joined(separator: " "))] >>"
      )
    }
    raw.set(parent, "<< /Type /Pages /Kids [\(pageIDs.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(pages) >>")
    // A chain `depth` deep, and the rest of the entries side by side at the top.
    let outlines = raw.reserve()
    let chain = (0..<depth).map { _ in raw.reserve() }
    let flat = (0..<max(entries - depth, 0)).map { _ in raw.reserve() }
    for (level, id) in chain.enumerated() {
      let up = level == 0 ? outlines : chain[level - 1]
      let child = level + 1 < chain.count ? "/First \(chain[level + 1]) 0 R /Last \(chain[level + 1]) 0 R /Count 1" : ""
      let next = level == 0 && !flat.isEmpty ? "/Next \(flat[0]) 0 R" : ""
      raw.set(
        id,
        "<< /Title (Level \(level + 1)) /Parent \(up) 0 R \(child) \(next) /Dest [\(pageIDs[level % pages]) 0 R /Fit] >>"
      )
    }
    for (index, id) in flat.enumerated() {
      let previous = index == 0 ? chain.first : flat[index - 1]
      let next = index + 1 < flat.count ? "/Next \(flat[index + 1]) 0 R" : ""
      raw.set(
        id,
        "<< /Title (Section \(index + 1)) /Parent \(outlines) 0 R \(previous.map { "/Prev \($0) 0 R" } ?? "") \(next) /Dest [\(pageIDs[index % pages]) 0 R /Fit] >>"
      )
    }
    let first = chain.first ?? flat.first
    let last = flat.last ?? chain.first
    raw.set(
      outlines,
      "<< /Type /Outlines \(first.map { "/First \($0) 0 R" } ?? "") \(last.map { "/Last \($0) 0 R" } ?? "") /Count \(entries) >>"
    )
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R /Outlines \(outlines) 0 R /PageMode /UseOutlines >>")
    return raw.data
  }

  // MARK: Broken

  /// Each of them is wrong in its own way. The name says how.
  static func broken() -> [(name: String, data: Data)] {
    let text = Self.text(20)
    var wrongTable = String(decoding: Self.rawPages(4).data, as: UTF8.self)
    // Every place in the table points a few bytes too far.
    wrongTable = wrongTable.replacing(/(\d{10}) 00000 n/) { match in
      let shifted = (Int(match.output.1) ?? 0) + 7
      let digits = String(shifted)
      return String(repeating: "0", count: 10 - digits.count) + digits + " 00000 n"
    }
    return [
      ("Cut off.pdf", text.prefix(text.count / 2)),
      ("Wrong table.pdf", Data(wrongTable.utf8)),
      (
        "No table.pdf",
        Data(String(decoding: Self.rawPages(4).data, as: UTF8.self).components(separatedBy: "xref")[0].utf8)
      ),
      ("Drawing that calls itself.pdf", selfCalling()),
      ("Nonsense to draw.pdf", nonsense()),
      ("Missing font.pdf", missingFont()),
      ("Broken picture.pdf", brokenPicture()),
      ("Empty.pdf", Data()),
      ("Picture.pdf", png()),
      ("Locked.pdf", locked(text, password: "secret", owner: "owner", printing: true, copying: true)),
      ("Restricted.pdf", locked(text, password: nil, owner: "owner", printing: true, copying: true)),
      ("Only printing.pdf", locked(text, password: nil, owner: "owner", printing: true, copying: false)),
      (
        "Locked and only printing.pdf", locked(text, password: "secret", owner: "owner", printing: true, copying: false)
      ),
    ]
  }

  static func rawPages(_ count: Int) -> RawFile {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let parent = raw.reserve()
    let pages = (1...count).map { number in
      let content = raw.add(RawFile.stream("BT /F1 18 Tf 72 700 Td (Page \(number) of the premises) Tj ET"))
      return raw.add(
        "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> >>"
      )
    }
    raw.set(parent, "<< /Type /Pages /Kids [\(pages.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(count) >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw
  }

  /// Pages with "premises" `times` times in all, four hundred on each.
  static func repeated(_ times: Int) -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let parent = raw.reserve()
    let count = (times + 399) / 400
    let pages = (0..<count).map { index in
      let lines = stride(from: 0, to: min(400, times - index * 400), by: 10).map { first in
        let words = Array(repeating: "premises", count: min(10, times - index * 400 - first)).joined(separator: " ")
        return "1 0 0 1 72 \(740 - first / 10 * 16) Tm (\(words)) Tj"
      }
      let content = raw.add(RawFile.stream("BT /F1 10 Tf \(lines.joined(separator: " ")) ET"))
      return raw.add(
        "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> >>"
      )
    }
    raw.set(parent, "<< /Type /Pages /Kids [\(pages.map { "\($0) 0 R" }.joined(separator: " "))] /Count \(count) >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw.data
  }

  /// A drawing that draws itself, so drawing it never ends unless something stops it.
  private static func selfCalling() -> Data {
    one(
      content: "BT /F1 18 Tf 72 700 Td (Above the loop on the premises) Tj ET q /Loop Do Q",
      resources: { raw in
        let loop = raw.reserve()
        raw.set(
          loop,
          RawFile.stream(
            "q 0.9 0 0 0.9 10 10 cm 0 0 100 100 re S /Loop Do Q",
            "/Type /XObject /Subtype /Form /BBox [0 0 612 792] /Resources << /XObject << /Loop \(loop) 0 R >> >>"))
        return "/XObject << /Loop \(loop) 0 R >>"
      })
  }

  /// Operators that don't exist, numbers where names belong, and a stream that claims to be
  /// compressed and isn't.
  private static func nonsense() -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let parent = raw.reserve()
    let good = raw.add(RawFile.stream("BT /F1 18 Tf 72 700 Td (A good page on the premises) Tj ET"))
    let bad = raw.add(
      RawFile.stream("BT /F1 18 Tf zz 1 2 3 4 5 6 7 Tj ]]]] /Nope Do ET q q q q 1e999 0 0 1 0 0 cm (x) Tj"))
    let squeezed = raw.add(RawFile.stream("this was never compressed at all", "/Filter /FlateDecode"))
    let kids = [good, bad, squeezed].map { content in
      raw.add(
        "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(content) 0 R /Resources << /Font << /F1 \(font) 0 R >> >> >>"
      )
    }
    raw.set(parent, "<< /Type /Pages /Kids [\(kids.map { "\($0) 0 R" }.joined(separator: " "))] /Count 3 >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw.data
  }

  /// Text in a font that the file names and doesn't have, and that no Mac has.
  private static func missingFont() -> Data {
    one(
      content: "BT /Gone 18 Tf 72 700 Td (Written in a font that is gone, on the premises) Tj ET",
      resources: { raw in
        let descriptor = raw.add(
          "<< /Type /FontDescriptor /FontName /NoSuchFontAnywhere /Flags 32 /FontBBox [0 0 1000 1000] /ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 /FontFile2 9999 0 R >>"
        )
        let gone = raw.add(
          "<< /Type /Font /Subtype /TrueType /BaseFont /NoSuchFontAnywhere /FirstChar 32 /LastChar 126 /FontDescriptor \(descriptor) 0 R >>"
        )
        return "/Font << /Gone \(gone) 0 R >>"
      })
  }

  /// A JPEG that isn't one, and a picture whose bytes are too few.
  private static func brokenPicture() -> Data {
    one(
      content:
        "BT /F1 18 Tf 72 700 Td (Two pictures that can't be read, on the premises) Tj ET q 400 0 0 300 72 300 cm /Bad Do Q q 100 0 0 100 72 100 cm /Short Do Q",
      resources: { raw in
        let bad = raw.add(
          RawFile.stream(
            String(repeating: "not a jpeg ", count: 300),
            "/Type /XObject /Subtype /Image /Width 4000 /Height 3000 /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter /DCTDecode"
          ))
        let short = raw.add(
          RawFile.stream(
            "abc",
            "/Type /XObject /Subtype /Image /Width 60000 /Height 60000 /BitsPerComponent 8 /ColorSpace /DeviceRGB"))
        return "/XObject << /Bad \(bad) 0 R /Short \(short) 0 R >>"
      })
  }

  private static func one(content: String, resources: (inout RawFile) -> String) -> Data {
    var raw = RawFile()
    let font = raw.add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
    let parent = raw.reserve()
    let stream = raw.add(RawFile.stream(content))
    let more = resources(&raw)
    let page = raw.add(
      "<< /Type /Page /Parent \(parent) 0 R /MediaBox [0 0 612 792] /Contents \(stream) 0 R /Resources << /Font << /F1 \(font) 0 R >> \(more) >> >>"
    )
    raw.set(parent, "<< /Type /Pages /Kids [\(page) 0 R] /Count 1 >>")
    raw.root = raw.add("<< /Type /Catalog /Pages \(parent) 0 R >>")
    return raw.data
  }

  private static func png() -> Data {
    let context = CGContext(
      data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    context?.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.3, alpha: 1))
    context?.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
    guard let image = context?.makeImage() else { return Data() }
    return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) ?? Data()
  }

  /// The same pages, encrypted. Without `password` anybody can open it, and the owner's password
  /// only says what may be done with it.
  static func locked(_ data: Data, password: String?, owner: String, printing: Bool, copying: Bool) -> Data {
    guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else {
      return data
    }
    var options: [CFString: Any] = [
      kCGPDFContextOwnerPassword: owner, kCGPDFContextAllowsPrinting: printing,
      kCGPDFContextAllowsCopying: copying,
    ]
    if let password { options[kCGPDFContextUserPassword] = password }
    let out = NSMutableData()
    var box = CGRect(origin: .zero, size: letter)
    guard let consumer = CGDataConsumer(data: out),
      let context = CGContext(consumer: consumer, mediaBox: &box, options as CFDictionary)
    else { return data }
    for number in 1...max(document.numberOfPages, 1) {
      context.beginPDFPage(nil)
      if let page = document.page(at: number) { context.drawPDFPage(page) }
      context.endPDFPage()
    }
    context.closePDF()
    return out as Data
  }

  // MARK: Writing

  /// Right to left, Chinese and Japanese, emoji, ligatures, a very long word, and text at angles.
  /// Each page says one of them, and has "premises" in Latin letters as well.
  static func scripts() -> Data {
    let lines: [(String, String)] = [
      ("Right to left", "العقد يغطي المبنى كله والحديقة. השוכר משלם בראשון לכל חודש. premises"),
      ("Chinese", "租户应在每月第一天支付租金，并保持房屋整洁。 premises"),
      ("Japanese", "賃借人は毎月一日に家賃を支払い、建物を良好な状態に保つものとします。カタカナ premises"),
      ("Emoji", "The keys 🔑 are under the mat 🏠 and the cat 🐈‍⬛ stays 👍🏽 premises"),
      ("Ligatures", "office affluent fjord efficient waffle shuffle ﬁnal ﬂoor premises"),
      ("A long word", String(repeating: "Donaudampfschifffahrtsgesellschaft", count: 30) + " premises"),
    ]
    return pdf(lines.count + 1) { context, number in
      guard number <= lines.count else {
        // Turned at angles.
        for (index, angle) in [15.0, 30, 45, 90, 135, 180, 270, 333].enumerated() {
          context.saveGState()
          context.translateBy(x: 306, y: 396)
          context.rotate(by: angle * .pi / 180)
          write(
            "Turned \(Int(angle)) degrees on the premises", size: 14, at: CGPoint(x: 20, y: CGFloat(index) * 3),
            in: context)
          context.restoreGState()
        }
        return
      }
      let (name, line) = lines[number - 1]
      write(name, size: 24, at: CGPoint(x: 54, y: 720), in: context)
      paragraph(line, size: 16, in: CGRect(x: 54, y: 300, width: 504, height: 380), context: context)
    }
  }

  // MARK: Helpers

  private static func pdf(
    _ count: Int, size: CGSize = letter, sizes: ((Int) -> CGSize)? = nil, _ draw: (CGContext, Int) -> Void
  ) -> Data {
    let data = NSMutableData()
    var box = CGRect(origin: .zero, size: size)
    guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil)
    else { return Data() }
    for number in 1...count {
      var page = CGRect(origin: .zero, size: sizes?(number) ?? size)
      let info = [kCGPDFContextMediaBox: Data(bytes: &page, count: MemoryLayout<CGRect>.size)] as CFDictionary
      context.beginPDFPage(info)
      autoreleasepool { draw(context, number) }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  static func write(_ text: String, size: CGFloat, at place: CGPoint, in context: CGContext) {
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(
        string: text, attributes: [.font: NSFont(name: "Helvetica", size: size) ?? NSFont.systemFont(ofSize: size)]))
    context.textPosition = place
    CTLineDraw(line, context)
  }

  private static func paragraph(_ text: String, size: CGFloat, in area: CGRect, context: CGContext) {
    let setter = CTFramesetterCreateWithAttributedString(
      NSAttributedString(
        string: text, attributes: [.font: NSFont(name: "Helvetica", size: size) ?? NSFont.systemFont(ofSize: size)]))
    let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: area, transform: nil), nil)
    CTFrameDraw(frame, context)
  }

  private static func noise(side: Int) -> CGImage? {
    var state: UInt32 = 2_463_534_242
    var bytes = [UInt8](repeating: 0, count: side * side)
    for index in bytes.indices {
      state ^= state << 13
      state ^= state >> 17
      state ^= state << 5
      bytes[index] = UInt8(truncatingIfNeeded: state)
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
    return CGImage(
      width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(), provider: provider, decode: nil,
      shouldInterpolate: false, intent: .defaultIntent)
  }

  private static func jpeg(_ image: CGImage, quality: Double) -> Data {
    let data = NSMutableData()
    guard let to = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
      return Data()
    }
    CGImageDestinationAddImage(to, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    CGImageDestinationFinalize(to)
    return data as Data
  }
}

/// A PDF written object by object, so that it can be as large or as wrong as a test needs.
struct RawFile {
  private var objects: [String?] = []
  var root = 0

  /// Its number, for an object that is written later.
  mutating func reserve() -> Int {
    objects.append(nil)
    return objects.count
  }

  mutating func add(_ object: String) -> Int {
    objects.append(object)
    return objects.count
  }

  mutating func set(_ number: Int, _ object: String) { objects[number - 1] = object }

  var data: Data {
    var out = Data("%PDF-1.7\n".utf8)
    var offsets: [Int] = []
    for (index, object) in objects.enumerated() {
      offsets.append(out.count)
      out += Data("\(index + 1) 0 obj\n\(object ?? "null")\nendobj\n".utf8)
    }
    let start = out.count
    var table = "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
    for offset in offsets {
      let digits = String(offset)
      table += String(repeating: "0", count: 10 - digits.count) + digits + " 00000 n \n"
    }
    table += "trailer\n<< /Size \(objects.count + 1) /Root \(root) 0 R >>\nstartxref\n\(start)\n%%EOF\n"
    return out + Data(table.utf8)
  }

  static func stream(_ content: String, _ entries: String = "") -> String {
    "<< \(entries) /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
  }
}
