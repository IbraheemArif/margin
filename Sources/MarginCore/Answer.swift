import CoreGraphics

/// What someone filled in: the value, and where it goes on the page.
///
/// The core doesn't look for blanks and doesn't work out where letters go. Both come from whoever
/// reads the form. It keeps them, draws them and lets them be changed and cleared.
public struct Answer: Equatable, Sendable, Codable {
  /// Letters that stand next to each other. A line has one run, a comb one for each square.
  public struct Run: Equatable, Sendable, Codable {
    public var text: String
    /// Where the first letter stands on its baseline.
    public var origin: CGPoint

    public init(_ text: String, at origin: CGPoint) {
      self.text = text
      self.origin = origin
    }
  }

  public enum Place: Equatable, Sendable, Codable {
    /// `angle` is how far the baseline rises, in radians, for a page that was scanned crooked.
    /// Letters are measured with `Lettering.font` and the look of the answer.
    case letters([Run], size: CGFloat, angle: CGFloat)
    /// A check mark in this box.
    case tick(CGRect)
  }

  /// What was answered, as one piece: *1990-05-14*, also if each digit has its own square.
  public var value: String
  public var place: Place
  /// The whole blank. A click anywhere in it finds the answer.
  public var area: CGRect
  /// Which way the letters lie, if the page was turned under them.
  public internal(set) var turn = QuarterTurn.none
  /// Whatever the caller calls the blank, to find it again after the work is restored.
  public var blank: String?
  /// Like the form it was written in.
  public var look: PrintLook?

  public init(_ value: String, place: Place, area: CGRect, blank: String? = nil, look: PrintLook? = nil) {
    self.value = value
    self.place = place
    self.area = area
    self.blank = blank
    self.look = look
  }

  var isUsable: Bool {
    guard value.utf8.count <= Limits.textLength, (blank?.utf8.count ?? 0) <= Limits.nameLength,
      look?.isUsable != false
    else { return false }
    switch place {
    case .letters(let runs, let size, let angle):
      let length = runs.reduce(0) { $0 + $1.text.utf8.count }
      return !runs.isEmpty && runs.allSatisfy { !$0.text.isEmpty } && length <= Limits.textLength
        && Limits.textSize.contains(size) && angle.isFinite
    case .tick(let box):
      return !box.isEmpty && box.width.isFinite && box.height.isFinite
    }
  }

  /// Every place in it, for checking and moving.
  var places: [CGPoint] {
    switch place {
    case .letters(let runs, _, _): runs.map(\.origin)
    case .tick(let box):
      [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)]
    }
  }
}
