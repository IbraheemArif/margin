import CoreGraphics
import Foundation

/// Something put on a page: drawn, written, signed or blacked out.
///
/// Marks live here and not inside the PDF. A file can therefore never contain something that the
/// app mistakes for its own mark, and a blackout can't lose its meaning on the way to an export.
///
/// A mark is a plain value with an identity that stays the same however often it is changed, undone
/// and put back. Its places are in points on the page as it is seen, from the bottom left.
public struct Mark: Identifiable, Equatable, Sendable, Codable {
  public enum Kind: Equatable, Sendable, Codable {
    case pen(Stroke)
    case highlighter(Stroke)
    case highlight(Highlight)
    case line(from: CGPoint, to: CGPoint)
    case arrow(from: CGPoint, to: CGPoint)
    case box(CGRect)
    case circle(CGRect)
    /// A star, a hexagon or a speech bubble.
    case figure(Figure)
    case stamp(Stamp)
    case text(TextNote)
    case answer(Answer)
    case signature(PlacedSignature)
    /// Removed from the copy, not just covered. See `Export`.
    case blackout(Blackout)
    /// Nothing that can be seen: only the place beside which a remark stands in the margin.
    case place(CGRect)
  }

  public enum Ink: String, Sendable, Codable, CaseIterable {
    /// Marks people draw.
    case pencil
    /// Answers and signatures.
    case pen
    case blue
    case black
    case yellow
  }

  public let id: UUID
  public var kind: Kind
  public var ink: Ink
  /// Of the line, in points. It means nothing for highlighted words, text, answers, signatures and
  /// black areas.
  public var width: CGFloat
  /// What the person wrote beside it in the margin. It is theirs alone: nothing that draws, prints or exports a page
  /// knows about it.
  public var remark: String?
  /// What a closed shape is filled with.
  public var fill: PaperColour?
  /// Nil in work that was kept before there were dashes.
  public var isDashed: Bool?

  public init(_ kind: Kind, ink: Ink? = nil, width: CGFloat? = nil, id: UUID = UUID()) {
    self.id = id
    self.kind = kind
    switch kind {
    case .highlighter: (self.ink, self.width) = (ink ?? .yellow, width ?? 14)
    case .highlight: (self.ink, self.width) = (ink ?? .yellow, 1)
    case .answer, .signature: (self.ink, self.width) = (ink ?? .pen, width ?? 1)
    case .blackout: (self.ink, self.width) = (.black, 1)
    default: (self.ink, self.width) = (ink ?? .pencil, width ?? 2.6)
    }
  }
}

/// An area that is left out of every copy.
public struct Blackout: Equatable, Sendable, Codable {
  public var area: CGRect
  /// The words under it, as whoever reads the page found them. The core never guesses: nil means
  /// nobody said, and empty that somebody looked and found none. It is shown beside *Put back*, and `LastLook` searches the finished copy for it.
  public var text: String?
  /// Why it is held back, in words for the person, such as *The same number as on page 1*.
  public var reason: String?
  /// The colour of the paper around it, if it is whited out: what was there is gone from the copy just the same, but
  /// nobody is told that something was. Later marks lie on it. Nil for black.
  public var paper: PaperColour?

  public init(_ area: CGRect, text: String? = nil, reason: String? = nil, paper: PaperColour? = nil) {
    self.paper = paper
    self.area = area
    self.text = text
    self.reason = reason
  }
}

// MARK: - Making one

extension Mark {
  /// `points` as they came from the pointer.
  public static func pen(_ points: [CGPoint], ink: Ink = .pencil, width: CGFloat? = nil) -> Mark {
    Mark(.pen(Stroke(smoothing: points)), ink: ink, width: width)
  }

  public static func highlighter(_ points: [CGPoint], width: CGFloat? = nil) -> Mark {
    Mark(.highlighter(Stroke(smoothing: points)), width: width)
  }

  public static func arrow(from tail: CGPoint, to tip: CGPoint) -> Mark {
    Mark(.arrow(from: tail, to: tip))
  }

  public static func line(from start: CGPoint, to end: CGPoint) -> Mark {
    Mark(.line(from: start, to: end))
  }

  public static func box(_ rect: CGRect) -> Mark { Mark(.box(rect)) }
  public static func circle(_ rect: CGRect) -> Mark { Mark(.circle(rect)) }

  public static func blackout(_ area: CGRect, text: String? = nil, reason: String? = nil) -> Mark {
    Mark(.blackout(Blackout(area, text: text, reason: reason)))
  }

  /// Text that begins at `point`, with the top left corner of its first line. It is as wide as its
  /// words, and only as far from `point` as it has to be to lie on the paper.
  public static func text(
    _ text: String, at point: CGPoint, on page: Page, size: CGFloat = TextNote.usualSize,
    look: PrintLook? = nil
  ) -> Mark {
    var note = TextNote(text, topLeft: point, width: size, size: size, look: look)
    note.followsWords = true
    return Mark(.text(note)).whole(on: page.size)
  }
}

// MARK: - What it may be

extension Mark {
  public var isBlackout: Bool { blackout != nil }

  /// Only if it is black.
  public var blackout: Blackout? { cover.flatMap { $0.paper == nil ? $0 : nil } }

  /// An area that is left out of every copy, whether it is black or looks like the paper.
  public var cover: Blackout? {
    if case .blackout(let blackout) = kind { blackout } else { nil }
  }

  public var isPlace: Bool { if case .place = kind { true } else { false } }

  /// A remark beside a place where nothing is marked.
  public static func remark(_ text: String, beside area: CGRect) -> Mark {
    var mark = Mark(.place(area))
    mark.remark = text
    return mark
  }

  public var isWhiteOut: Bool { cover?.paper != nil }

  /// What is under it is gone from every copy, and `paper` is what it looks like there.
  public static func whiteOut(_ area: CGRect, paper: PaperColour) -> Mark {
    Mark(.blackout(Blackout(area, paper: paper)))
  }

  public var answer: Answer? {
    if case .answer(let answer) = kind { answer } else { nil }
  }

  /// The signature itself, if it is one.
  public var nameWritten: Signature? {
    if case .signature(let placed) = kind { placed.signature } else { nil }
  }
  public var isSignature: Bool {
    if case .signature = kind { true } else { false }
  }

  /// Which way words and signatures lie. They turn with the page they are on, so they are on their
  /// side or upside down if it was turned after they were put there.
  public var turn: QuarterTurn {
    switch kind {
    case .text(let note): note.turn
    case .answer(let answer): answer.turn
    case .signature(let placed): placed.turn
    default: .none
    }
  }

  /// False for a mark that would show nothing, or whose place on the page can't be known. Saved
  /// work is checked with this too, so it can't rely on how a mark was made.
  func isUsable(on size: CGSize) -> Bool { isSound(on: size, within: Limits.pageSide) && touches(size) }

  /// The same for a mark on a page that was cropped, which may lie beside what is left of it. A large page that was cut
  /// and turned can have them a good deal further away.
  func isUsable(besides size: CGSize) -> Bool { isSound(on: size, within: Limits.pageSide * 4) }

  /// Whether any of it is on a page of this size.
  func touches(_ size: CGSize) -> Bool { frame.intersects(CGRect(origin: .zero, size: size)) }

  private func isSound(on size: CGSize, within reach: CGFloat) -> Bool {
    guard Limits.lineWidth.contains(width), (remark?.utf8.count ?? 0) <= Limits.textLength else { return false }
    // Far more room than a page needs, and little enough that no sum below can overflow.
    let room = CGRect(origin: .zero, size: size)
      .insetBy(dx: -reach, dy: -reach)
    func isKnown(_ point: CGPoint) -> Bool {
      point.x.isFinite && point.y.isFinite && room.contains(point)
    }
    func isArea(_ rect: CGRect) -> Bool {
      let (low, high) = (CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY))
      return rect.size.width.isFinite && rect.size.height.isFinite && isKnown(low)
        && isKnown(high) && !rect.isEmpty
    }
    return switch kind {
    case .pen(let stroke), .highlighter(let stroke):
      (2...Limits.pointsPerMark).contains(stroke.points.count)
        && stroke.points.allSatisfy(isKnown)
    case .highlight(let words):
      (1...Limits.linesPerHighlight).contains(words.areas.count) && words.areas.allSatisfy(isArea)
    case .line(let a, let b), .arrow(let a, let b): a != b && isKnown(a) && isKnown(b)
    case .box(let rect), .circle(let rect): isArea(rect)
    case .figure(let figure): isArea(figure.rect)
    case .stamp(let stamp): isArea(stamp.rect) && stamp.isUsable
    case .text(let note): isArea(note.frame) && note.isUsable
    case .answer(let answer):
      isArea(answer.area) && answer.isUsable && answer.places.allSatisfy(isKnown)
    case .signature(let placed): isArea(placed.frame) && placed.signature.isUsable
    case .blackout(let blackout):
      isArea(blackout.area) && (blackout.text?.utf8.count ?? 0) <= Limits.coveredTextLength
        && (blackout.reason?.utf8.count ?? 0) <= Limits.nameLength
    case .place(let area): isArea(area)
    }
  }
}
