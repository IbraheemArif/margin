import AppKit
import Vision

/// Finds words on a picture of the screen, for tests that have to press what a person would find by looking.
enum Eye {
  /// The middle of the words, in points of the screen. The last one from the top if they are there more than once.
  ///
  /// - Parameter under: Only what is higher up than this.
  static func find(_ words: String, in picture: Data, under most: CGFloat = 10_000) async throws -> CGPoint? {
    guard let image = NSBitmapImageRep(data: picture)?.cgImage else { return nil }
    let ask = VNRecognizeTextRequest()
    ask.usesLanguageCorrection = false
    try VNImageRequestHandler(cgImage: image).perform([ask])
    let size = CGSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2)
    func plain(_ text: String) -> String { text.lowercased().replacing("…", with: "").replacing("...", with: "") }
    let found = (ask.results ?? []).compactMap { line -> (place: CGPoint, isWhole: Bool)? in
      guard let read = line.topCandidates(1).first, plain(read.string).contains(plain(words)) else { return nil }
      let text = read.string
      // Things that stand close to each other are often read as one line.
      let range = text.range(of: words, options: .caseInsensitive)
      let box = range.flatMap { try? read.boundingBox(for: $0)?.boundingBox } ?? line.boundingBox
      let place = CGPoint(x: box.midX * size.width, y: (1 - box.midY) * size.height)
      return place.y < most ? (place, plain(text) == plain(words)) : nil
    }
    let whole = found.filter(\.isWhole)
    return (whole.isEmpty ? found : whole).max { $0.place.y < $1.place.y }?.place
  }
}
