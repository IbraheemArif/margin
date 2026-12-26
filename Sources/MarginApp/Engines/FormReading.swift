import CoreGraphics
import FormReading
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

  /// How what is written in it looks, so that it matches the form.
  public var look: PrintLook?
  /// How large it is written at most.
  public var size: CGFloat?

  /// The same each time the same page is read. Answers remember it, also between sittings.
  public internal(set) var id: String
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
  /// It asks for a date, and not for the day someone was born.
  public var date: DateAsked?
  /// Who is named at a line to sign. Nil if nobody is.
  public var signer: Blank.Signer?
  /// The same, without words that only a click asks for.
  var signerHoldingBack: Blank.Signer? { signer?.holdsBack == true ? signer : nil }
  /// Versions up to 0.9.4 didn't know that one signs here. Nil if they did.
  public var isNewToSign: Bool?
  /// Nobody has to fill it in, so it isn't counted.
  public var isOptional: Bool
  /// How writing goes in it, if the page itself says so.
  public var writing: Writing?
  /// How long it may become with what is written in it. Nil if its end is printed.
  public var longest: CGFloat?

  /// The lines to write on, measured the way the writing runs.
  public struct Writing: Equatable, Sendable, Codable {
    /// How large letters look right here. They only get smaller if there are many.
    public var size: CGFloat
    public var rows: Int
    /// From one line to the next.
    public var pitch: CGFloat
    /// How far the last line is over the lower edge.
    public var foot: CGFloat
    /// How high the box is, if nothing is printed in it to stand on. Letters of any size stand in its middle then.
    var room: CGFloat?

    public init(size: CGFloat, rows: Int = 1, pitch: CGFloat = 0, foot: CGFloat) {
      self.size = size
      self.rows = rows
      self.pitch = pitch
      self.foot = foot
    }

    /// One line of writing in an open box.
    init(inRoom height: CGFloat) {
      size = Self.largest(inRoom: height)
      (rows, pitch, room) = (1, 0, height)
      foot = Self.foot(of: size, inRoom: height)
    }

    /// Where letters of a size stand, which can be smaller than there is room for.
    func foot(of size: CGFloat) -> CGFloat { room.map { Self.foot(of: size, inRoom: $0) } ?? foot }

    // Capitals are 0.72 of the size of a font, one with an accent such as Ö is 0.92, and tails go 0.22 below the line.

    /// The largest letters whose ends stay clear of the box above and below.
    static func largest(inRoom height: CGFloat) -> CGFloat { min(max((height - 2 * clear) / 1.14, 5), most) }

    /// The same over a printed line, which tails may touch as they do in handwriting.
    static func largest(overLine height: CGFloat) -> CGFloat { min(max((height - 2.4 - clear) / 0.92, 5), most) }

    /// Capitals stand in the middle, unless the tails need the room.
    private static func foot(of size: CGFloat, inRoom height: CGFloat) -> CGFloat {
      max(height / 2 - size * 0.36, clear + size * 0.22)
    }

    private static let clear: CGFloat = 0.8
    private static let most: CGFloat = 16
  }

  public init(
    id: String, kind: Kind, area: CGRect, cells: [CGRect] = [], name: String,
    detail: DetailKind? = nil, choice: Choice? = nil, isOptional: Bool = false, writing: Writing? = nil,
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
    self.writing = writing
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

/// What was found on one page.
public struct FormPage: Equatable, Sendable {
  public var blanks: [FormBlank]
  /// Whether it is so clearly a form that its blanks may be shown before anybody asks for them.
  public var isClearlyForm: Bool
  /// It was left out, because it would take long and nobody has asked.
  public var isLeftOut: Bool

  public init(_ blanks: [FormBlank], isClearlyForm: Bool = false, isLeftOut: Bool = false) {
    self.blanks = blanks
    self.isClearlyForm = isClearlyForm
    self.isLeftOut = isLeftOut
  }
}

extension [FormBlank] {
  /// The line that somebody means who puts a signature down at a point. People click near a line, and often above it.
  func lineToSign(near point: CGPoint) -> FormBlank? {
    filter { $0.kind == .signature && $0.area.insetBy(dx: -8, dy: -14).contains(point) }
      .min { $0.area.distance(to: point) < $1.area.distance(to: point) }
  }
}

/// Finds blanks and works out where answers go. The window knows nothing about how.
public protocol FormReading: Sendable {
  /// The blanks on a page, in reading order.
  ///
  /// - Parameter isAsked: Someone wants to fill something in. Otherwise what would take long is left out.
  func read(_ page: Page, isAsked: Bool) async throws -> FormPage
  /// The blank someone means who clicks where none was found, or nil if nothing could go there.
  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank?
  /// Called for each letter typed, so it has to be quick.
  func placement(of text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer
}

extension FormReading {
  public func blanks(on page: Page) async throws -> [FormBlank] { try await read(page, isAsked: true).blanks }

  public func placement(of text: String, in blank: FormBlank, on page: Page) -> PlacedAnswer {
    AnswerSetting.placement(of: text, in: blank, on: page)
  }
}
