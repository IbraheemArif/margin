import CoreGraphics
import Foundation
import Vision

/// Reads the words on a scan, on this Mac.
enum TextRecognizer {
  static func read(_ picture: Picture, languages: [String], watch: Watch) throws -> PageText {
    guard let image = picture.image else { throw FormReadingError.couldNotDraw }
    // Looking at a whole page at once, Vision leaves out some words that stand on their own, such as the
    // headings of a table. Looking at each quarter as well finds most of them.
    let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    let quarters = [(0, 0.48), (0.48, 0.48), (0, 0), (0.48, 0)].map { x, y in
      CGRect(x: x, y: y, width: 0.52, height: 0.52)
    }
    let handler = VNImageRequestHandler(cgImage: image)
    var words: [Word] = []
    for area in [whole] + quarters {
      let found = try self.words(in: area, by: handler, languages: languages, watch: watch)
      let place = Self.place(of: area, on: picture)
      let known = Bands(words) { $0.rect }
      let isPart = area != whole
      words += found.map { $0.moved(into: place) }.filter { word in
        // A word at the cut may be half a word.
        let inner = place.insetBy(dx: 3, dy: 3)
        return !isPart
          || inner.contains(word.rect)
            && !known.touching(word.rect).contains {
              $0.rect.overlap(with: word.rect) > 0.2 * min($0.rect.area, word.rect.area)
            }
      }
      guard words.count <= Limits.characters / 4 else { throw FormReadingError.tooComplex }
    }
    return PageText(recognized: words)
  }

  /// Reads small parts of a page again. A word on its own is found there that got lost on the whole page.
  ///
  /// The parts are laid out below each other on one sheet, twice as large, so that they cost only one look.
  static func read(
    _ picture: Picture, in places: [CGRect], languages: [String], watch: Watch
  ) throws -> PageText {
    let whole = CGRect(origin: .zero, size: picture.size)
    let parts = places.map { $0.intersection(whole) }.filter { !$0.isNull && $0.width > 8 && $0.height > 6 }
    let (scale, margin) = (picture.scale * 2, CGFloat(14))
    let size = CGSize(
      width: (parts.map(\.width).max() ?? 0) + margin * 2, height: parts.reduce(margin) { $0 + $1.height + margin })
    guard let image = picture.image, !parts.isEmpty, size.width * size.height * scale * scale < Limits.pixels,
      let sheet = CGContext(
        data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { return PageText() }
    sheet.scaleBy(x: scale, y: scale)
    sheet.interpolationQuality = .high
    var rows: [(from: CGRect, to: CGPoint)] = []
    var y = margin
    for part in parts {
      let paper = CGFloat(picture.look(at: part)?.ground ?? 255) / 255
      sheet.setFillColor(gray: paper, alpha: 1)
      sheet.fill(CGRect(x: 0, y: y - margin / 2, width: size.width, height: part.height + margin))
      let pixels = CGRect(
        x: part.minX * picture.scale, y: CGFloat(picture.height) - part.maxY * picture.scale,
        width: part.width * picture.scale, height: part.height * picture.scale)
      if let cut = image.cropping(to: pixels) {
        sheet.draw(cut, in: CGRect(origin: CGPoint(x: margin, y: y), size: part.size))
      }
      rows.append((part, CGPoint(x: margin, y: y)))
      y += part.height + margin
    }
    guard let laidOut = sheet.makeImage() else { return PageText() }
    let found = try words(
      in: CGRect(x: 0, y: 0, width: 1, height: 1), by: VNImageRequestHandler(cgImage: laidOut), languages: languages,
      watch: watch)
    return PageText(
      recognized: found.compactMap { word in
        let word = word.moved(into: CGRect(origin: .zero, size: size))
        guard let row = rows.first(where: { (0...$0.from.height).contains(word.rect.midY - $0.to.y) }) else {
          return nil
        }
        let place = word.rect.offsetBy(dx: row.from.minX - row.to.x, dy: row.from.minY - row.to.y)
        return Word(text: word.text, rect: place, baseline: place.minY + place.height * 0.22)
      })
  }

  private static func place(of area: CGRect, on picture: Picture) -> CGRect {
    CGRect(
      x: area.minX * picture.size.width, y: area.minY * picture.size.height, width: area.width * picture.size.width,
      height: area.height * picture.size.height)
  }

  /// Now and then a word comes back with a few Cyrillic letters among the Latin ones. They look the same
  /// and nothing would ever match them.
  static func oneAlphabet(_ word: Substring) -> String {
    let twins: [Character: Character] = [
      "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i", "А": "A", "В": "B", "Е": "E",
      "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C", "Т": "T", "Х": "X",
    ]
    guard word.contains(where: { twins[$0] != nil }), word.contains(where: { $0.isASCII && $0.isLetter }) else {
      return String(word)
    }
    return String(word.map { twins[$0] ?? $0 })
  }

  /// The words in part of the picture, measured in that part from 0 to 1.
  private static func words(
    in area: CGRect, by handler: VNImageRequestHandler, languages: [String], watch: Watch
  ) throws -> [Word] {
    let request = VNRecognizeTextRequest()
    request.regionOfInterest = area
    request.recognitionLevel = .accurate
    // Correction turns names and short labels into ordinary words.
    request.usesLanguageCorrection = false
    if languages.isEmpty {
      request.automaticallyDetectsLanguage = true
    } else {
      request.recognitionLanguages = languages
    }
    request.progressHandler = { request, _, _ in
      if watch.isCancelled() { request.cancel() }
    }
    do {
      try handler.perform([request])
    } catch {
      try watch.check()
      // The lines and boxes are still worth having without any words.
      return []
    }
    try watch.check()

    var words: [Word] = []
    for line in request.results ?? [] {
      guard let text = line.topCandidates(1).first, text.confidence > 0.2 else { continue }
      var last = CGRect.null
      for part in text.string.split(separator: " ") {
        guard let rect = try? text.boundingBox(for: part.startIndex..<part.endIndex)?.boundingBox else { continue }
        let part = oneAlphabet(part)
        // Parts it can't tell apart all report the same box.
        if rect == last, let previous = words.popLast() {
          words.append(Word(text: previous.text + " " + part, rect: rect, baseline: 0))
        } else {
          words.append(Word(text: part, rect: rect, baseline: 0))
        }
        last = rect
      }
    }
    return words
  }
}

extension Word {
  /// From parts of an area, 0 to 1, to the area itself.
  fileprivate func moved(into area: CGRect) -> Word {
    let place = CGRect(
      x: area.minX + rect.minX * area.width, y: area.minY + rect.minY * area.height, width: rect.width * area.width,
      height: rect.height * area.height)
    return Word(text: text, rect: place, baseline: place.minY + place.height * 0.22)
  }
}
