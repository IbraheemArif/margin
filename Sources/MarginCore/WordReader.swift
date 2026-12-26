import CoreGraphics

/// Finds words in pictures, so that a copy made of pictures can be searched.
///
/// The core has none of its own. It is given only `FinishedPicture`s, which are made after the
/// black was written into them. So it can't give away what it was never shown.
public protocol WordReader: Sendable {
  /// Words one by one and not whole lines, with upright areas in points.
  func words(in picture: FinishedPicture) throws -> [FoundWord]
}

/// A page of a copy, as whoever receives it will see it. There is no way from here to the page it
/// was made from.
public struct FinishedPicture: Sendable {
  public let image: CGImage
  /// Of the page, in points. Areas are measured from its bottom left.
  public let size: CGSize
  /// Whether everything on it was drawn from letters and is as sharp as print. Otherwise something on it can be a picture
  /// of words, such as a scan or a signature, and is harder to read.
  public let isPrint: Bool
  /// Whether anybody still waits for the words. Reading takes a while, and shouldn't go on for nobody.
  public let isWanted: @Sendable () -> Bool
}

/// Some letters of a word that are of one size.
public struct WordPart: Equatable, Sendable {
  /// As high as their font.
  public var area: CGRect
  /// How far they reach, if somebody has measured that.
  public var letters: CGRect?

  public init(area: CGRect, letters: CGRect?) { (self.area, self.letters) = (area, letters) }
}

public struct FoundWord: Equatable, Sendable {
  public let text: String
  public let area: CGRect
  /// The other lines that a long word goes on in.
  public let more: [CGRect]
  /// How far its letters reach, if somebody has measured that. A file can say that a word is much higher than it is.
  public let letters: CGRect?
  /// Its letters where they are of several sizes. All of them together are `area`, and much in that isn't the word.
  public let sizes: [WordPart]
  /// How its print lies, if whoever read it in a picture can tell: turned once, it runs down the page.
  public let turn: QuarterTurn

  public init(
    _ text: String, in area: CGRect, and more: [CGRect] = [], letters: CGRect? = nil, sizes: [WordPart] = [],
    turn: QuarterTurn = .none
  ) {
    self.text = text
    self.area = area
    self.more = more
    self.letters = letters
    self.sizes = sizes
    self.turn = turn
  }

  public var areas: [CGRect] { [area] + more }
}
