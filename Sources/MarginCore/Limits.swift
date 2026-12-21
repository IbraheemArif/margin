import CoreGraphics

/// Every file is treated as hostile, also the one the app's own saved work comes back from, so each
/// number here is a ceiling on what one can ask for.
public enum Limits {
  public static let fileBytes = 500_000_000
  /// Pages altogether, with the ones that were taken out. Long manuals and minutes have a few thousand. Opening ten
  /// thousand takes seconds, and the cost of each page is in docs/PERFORMANCE.md.
  public static let pages = 10_000
  /// The PDF format's own ceiling for a page side, in points: 200 inches.
  public static let pageSide: CGFloat = 14_400
  public static let pageOffset: CGFloat = 1_000_000

  // MARK: Copies with something blacked out

  public static let blackoutPages = 300
  /// 300 dots an inch, where the edge of a small letter looks as sharp as in print.
  public static let picturePixelsPerPoint: CGFloat = 300 / 72
  /// 144 dots an inch. A page that would have to be drawn coarser than this is refused.
  public static let leastPicturePixelsPerPoint: CGFloat = 2
  /// 200 dots an inch, for photos and scans. More would only describe their grain.
  static let photoPixelsPerPoint: CGFloat = 200 / 72
  public static let pictureSidePixels: CGFloat = 12_000
  public static let picturePagePixels: CGFloat = 20_000_000
  /// What someone may recognize on one page.
  static let wordsPerPage = 20_000
  static let wordLength = 200

  // MARK: Marks

  public static let marksPerPage = 5_000
  public static let pointsPerMark = 20_000
  static let linesPerHighlight = 2_000
  public static let textLength = 20_000
  /// What was under a black area can be a whole page of small print.
  public static let coveredTextLength = 100_000
  public static let nameLength = 1_000
  public static let lineWidth: ClosedRange<CGFloat> = 0.25...100
  public static let textSize: ClosedRange<CGFloat> = 2...500

  // MARK: Pictures put in as pages

  /// What a picture file may claim to be before it is decoded.
  static let pictureFilePixels = 200_000_000
  /// What is kept of it: enough for a letter-size page at 400 dots an inch.
  static let keptPictureSide = 4_400

  // MARK: Saved work

  // Each page and each mark has its ceiling, and thousands of pages full of them would still keep
  // someone waiting for minutes. So there are some for a document as a whole: ten times what a very
  // thorough reader leaves behind, and what is restored in a few seconds.
  public static let savedWorkBytes = 200_000_000
  public static let savedMarks = 200_000
  public static let savedPoints = 5_000_000
  /// In bytes, and all words together: typed, filled in, and covered.
  public static let savedText = 5_000_000
}
