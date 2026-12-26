import CoreGraphics

/// One place on a page where a person is meant to write.
///
/// Everything is measured in page points: the coordinates PDFKit uses for a page, before the page is
/// turned and without moving the origin to the crop box.
public struct Blank: Sendable, Equatable, Identifiable {
  public enum Kind: String, Sendable, Hashable, CaseIterable {
    /// Room for one line of writing: a printed line, dots, or a box about one line high.
    case line
    /// Room for several lines of writing.
    case block
    /// A row of small squares for one letter each.
    case comb
    /// A box or circle to tick.
    case tick
    case signature
  }

  public enum Side: String, Sendable, Hashable {
    case left, right, above, below, inside
  }

  /// What the words beside the blank ask for, when they make it clear.
  public enum Purpose: String, Sendable, Hashable, CaseIterable {
    case name, givenName, familyName, address, city, postcode, phone, email, date, dateOfBirth, signature
  }

  /// Where the feet of the letters go, from where writing starts to where it has to stop.
  public struct Baseline: Sendable, Equatable {
    public var start: CGPoint
    public var end: CGPoint

    public init(start: CGPoint, end: CGPoint) {
      self.start = start
      self.end = end
    }
  }

  /// A fillable field built into the PDF. Only its name and type are used, because these fields are
  /// often crooked.
  public struct Field: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable {
      case text, tick, choice, signature
    }

    public var name: String?
    public var kind: Kind
    /// Several of the same name answer one question, and only one of them can be chosen.
    public var isOneOfSeveral: Bool

    public init(name: String?, kind: Kind, isOneOfSeveral: Bool = false) {
      self.name = name
      self.kind = kind
      self.isOneOfSeveral = isOneOfSeveral
    }
  }

  /// What this blank was found from.
  public enum Evidence: String, Sendable, Hashable {
    case printed
    /// Printed on the page, and a form field says the same.
    case printedAndField
    /// Nothing is printed here. Only the form field says so, and the position is the field's own.
    case fieldOnly
  }

  /// The place in reading order, from 0.
  public var order: Int
  public var kind: Kind
  /// The area to write in. If the page was scanned crooked, this is the area turned straight about its
  /// own centre, and ``angle`` says how far.
  public var rect: CGRect
  /// The direction writing runs in, in radians counterclockwise from the page's own x axis. Not zero
  /// on a turned page or a crooked scan.
  public var angle: CGFloat
  /// One for each line of writing, from the top.
  public var baselines: [Baseline]
  /// Whether the baselines are lines printed on the page. If not, they are places inside an open box.
  public var isRuled: Bool
  /// The squares of a comb, in the groups they are printed in: a date has three. A line printed in parts,
  /// as `__/__/____` or `(___) ___-____`, has a group of one for each part.
  public var groups: [[CGRect]]
  /// A comfortable size for writing here, in points.
  public var textSize: CGFloat
  public var label: String?
  public var labelSide: Side?
  public var purpose: Purpose?
  /// Who signs here, if this is a place to sign and somebody is named there.
  public var signer: Signer?
  /// Whether margin. up to 0.9.4 didn't know that one signs here, such as in a wide cell or at one of three lines that only
  /// say *Tenant*. What was written on such a line then counts as it did.
  public internal(set) var isNewToSign = false
  /// How sure it is that someone is meant to write here, from 0 to 1. It counts the shape, the words beside it, the
  /// blanks like it and the rest of the page. Whoever wants to write or sign gets to see everything from 0.5 up. What
  /// an app may point out without being asked is in ``FormReader/Reading/canBeFilledIn`` and
  /// ``FormReader/Reading/placesToSign``. What is below ``FormReader/Options/minimumConfidence`` is left out.
  public var confidence: Double
  public var evidence: Evidence
  public var field: Field?

  public var id: Int { order }
  public var cells: [CGRect] { groups.flatMap { $0 } }

  public init(
    order: Int = 0, kind: Kind, rect: CGRect, angle: CGFloat = 0, baselines: [Baseline], isRuled: Bool = true,
    groups: [[CGRect]] = [], textSize: CGFloat, label: String? = nil, labelSide: Side? = nil, purpose: Purpose? = nil,
    confidence: Double = 1,
    evidence: Evidence = .printed, field: Field? = nil
  ) {
    self.order = order
    self.kind = kind
    self.rect = rect
    self.angle = angle
    self.baselines = baselines
    self.isRuled = isRuled
    self.groups = groups
    self.textSize = textSize
    self.label = label
    self.labelSide = labelSide
    self.purpose = purpose
    self.confidence = confidence
    self.evidence = evidence
    self.field = field
  }
}
