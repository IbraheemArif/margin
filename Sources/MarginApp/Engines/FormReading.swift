import CoreGraphics
import MarginCore

/// A place on a page where the person is meant to write, tick or sign.
///
/// Everything is measured on the page as it is seen, like the marks.
public struct FormBlank: Identifiable, Equatable, Sendable, Codable {
  public enum Kind: String, Equatable, Sendable, Codable {
    /// Room for one line of writing.
    case line
    /// Room for several lines.
    case block
    /// A row of small squares for one letter each.
    case comb
    case tick
    case signature
  }

  /// Boxes of which the person ticks one, such as *Cat* and *Dog*.
  public struct Choice: Hashable, Sendable, Codable {
    public var id: String
    /// What is asked: *Cat or dog*.
    public var name: String

    public init(id: String, name: String) {
      self.id = id
      self.name = name
    }
  }

  /// The same each time the same page is read. Answers remember it, also between sittings.
  public let id: String
  public var kind: Kind
  /// Where the answer goes, without the line under it.
  public var area: CGRect
  /// The squares of a comb, in the order they are written in.
  public var cells: [CGRect]
  /// From the words printed beside it: *Date of birth*.
  public var name: String
  /// Which of the person's details would fit.
  public var detail: DetailKind?
  public var choice: Choice?
  /// Nobody has to fill it in, so it isn't counted.
  public var isOptional: Bool
  /// How long it may become with what is written in it. Nil if its end is printed.
  public var longest: CGFloat?

  public init(
    id: String, kind: Kind, area: CGRect, cells: [CGRect] = [], name: String,
    detail: DetailKind? = nil, choice: Choice? = nil, isOptional: Bool = false,
    longest: CGFloat? = nil
  ) {
    self.id = id
    self.kind = kind
    self.area = area
    self.cells = cells
    self.name = name
    self.detail = detail
    self.choice = choice
    self.isOptional = isOptional
    self.longest = longest
  }
}

/// Where the letters of an answer go.
public struct PlacedAnswer: Sendable {
  /// Nil if there is nothing to draw, such as a lone space.
  public var place: Answer.Place?
  /// Where the caret is before each letter and after the last one, in UTF-16 units. They are as high
  /// as the letters and have no width of their own.
  public var carets: [CGRect]
  /// What there was no room for. It is never drawn past the blank.
  public var remainder: String
  /// The whole blank, if it became longer with the words.
  public var area: CGRect?

  public init(
    place: Answer.Place?, carets: [CGRect], remainder: String = "", area: CGRect? = nil
  ) {
    self.place = place
    self.carets = carets
    self.remainder = remainder
    self.area = area
  }
}

/// Finds blanks and works out where answers go. The window knows nothing about how.
public protocol FormReading: Sendable {
  /// The blanks on a page, in reading order.
  func blanks(on page: Page) async throws -> [FormBlank]
  /// The blank someone means who clicks where none was found, or nil if nothing could go there.
  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank?
  /// Called for each letter typed, so it has to be quick.
  func placement(of text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer
}
