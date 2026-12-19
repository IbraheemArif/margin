import CoreGraphics

/// Every page is treated as hostile, so each number here is a ceiling on what one can ask for.
enum Limits {
  /// The PDF format's own ceiling for a page side, in points: 200 inches.
  static let pageSide: CGFloat = 14_400
  static let pageOffset: CGFloat = 1_000_000

  /// Twice as high as the tallest page.
  static let letterSize: CGFloat = 28_800
  static let textOffset: CGFloat = 10_000_000

  static let characters = 60_000
  /// Letters the page's instructions show, counted before PDFKit is asked for them. Some can lie outside the page.
  static let shownCharacters = 120_000
  static let operators = 1_000_000
  static let pathPoints = 1_000_000
  /// How deep drawings may lie inside each other.
  static let nesting = 28
  static let nestedDrawings = 50_000
  static let savedStates = 512
  static let shapes = 30_000
  static let cells = 8_000
  static let candidates = 4_000
  static let fields = 4_000
  static let functions = 4_096

  static let contentStreams = 10_000
  /// Bytes in the file for what a page draws. They unfold to a thousand times as much at most.
  static let contentBytes = 4_000_000
  static let smallStream = 256_000

  /// Time the system may need to draw a page and find its text, in nanoseconds, as ``Effort`` adds it up. Nothing
  /// can stop the system once it has begun.
  static let effort: Double = 2_000_000_000

  static let pixelsPerPoint: CGFloat = 3
  static let pixels: CGFloat = 12_000_000
  static let labelLength = 120
  static let looksAtLetters = 800
  /// Processor time for one page. No real page comes close, not even on a slow Mac.
  static let work = Duration.seconds(60)
  static let placedCharacters = 10_000
}

public enum FormReadingError: Error, Equatable {
  /// The page has no size, or one no PDF page can have.
  case unusablePage
  /// The page holds far more text or drawing than any page meant for a person.
  case tooComplex
  case couldNotDraw
  /// It is only a picture of a page, and those weren’t asked for.
  case isScan
}
