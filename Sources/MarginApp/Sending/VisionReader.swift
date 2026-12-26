import CoreGraphics
import MarginCore
import Vision

/// Reads words with the text recognition that is part of macOS. It works without a network.
public struct VisionReader: WordReader {
  public init() {}

  public func words(in picture: FinishedPicture) throws -> [FoundWord] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // It guesses at letters that are hard to make out by the words of a language, and that takes most of the time. Print
    // has none of those, and names and numbers aren't in a dictionary.
    request.usesLanguageCorrection = !picture.isPrint
    request.progressHandler = { request, _, _ in if !picture.isWanted() { request.cancel() } }
    try VNImageRequestHandler(cgImage: picture.image).perform([request])
    return (request.results ?? []).flatMap { line -> [FoundWord] in
      guard let best = line.topCandidates(1).first else { return [] }
      let turn = Self.turn(of: line, on: picture.size)
      return best.string.split(whereSeparator: \.isWhitespace).compactMap { word in
        let range = word.startIndex..<word.endIndex
        guard let box = try? best.boundingBox(for: range)?.boundingBox else { return nil }
        // Vision measures in parts of the picture, also from the bottom left.
        return FoundWord(
          String(word),
          in: CGRect(
            x: box.minX * picture.size.width, y: box.minY * picture.size.height,
            width: box.width * picture.size.width, height: box.height * picture.size.height), turn: turn)
      }
    }
  }

  /// It reads print that lies on its side or upside down as well, and says where the top left of its letters is.
  private static func turn(of line: VNRectangleObservation, on size: CGSize) -> QuarterTurn {
    let across = (line.topRight.x - line.topLeft.x) * size.width
    let up = (line.topRight.y - line.topLeft.y) * size.height
    guard across != 0 || up != 0 else { return .none }
    return QuarterTurn(Int((-atan2(up, across) / (.pi / 2)).rounded()))
  }
}
