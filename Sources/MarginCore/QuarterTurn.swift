import CoreGraphics

/// How far something is turned clockwise, the way paper is turned: in steps of 90 degrees.
public struct QuarterTurn: Hashable, Sendable {
  /// From 0 to 3.
  public let count: Int

  public init(_ count: Int) { self.count = ((count % 4) + 4) % 4 }

  public static let none = QuarterTurn(0)

  static func + (a: QuarterTurn, b: QuarterTurn) -> QuarterTurn { QuarterTurn(a.count + b.count) }
  static prefix func - (turn: QuarterTurn) -> QuarterTurn { QuarterTurn(-turn.count) }

  /// True when width and height change places.
  public var isOnItsSide: Bool { count % 2 == 1 }

  func size(_ size: CGSize) -> CGSize {
    isOnItsSide ? CGSize(width: size.height, height: size.width) : size
  }

  /// From a page of `size` to the same page after the turn, both measured from their bottom left.
  func transform(on size: CGSize) -> CGAffineTransform {
    // Written out, because sines and cosines would leave everything a hair off.
    switch count {
    case 1: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: size.width)
    case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: size.width, ty: size.height)
    case 3: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
    default: .identity
    }
  }

  /// The turn about the point (0, 0).
  var aboutOrigin: CGAffineTransform { transform(on: .zero) }

  /// Where something that lies this way would be if it lay upright, for comparing it with others.
  public func upright(_ area: CGRect) -> CGRect { area.applying((-self).aboutOrigin) }
}

extension QuarterTurn: Codable {
  public init(from decoder: any Decoder) throws {
    let count = try decoder.singleValueContainer().decode(Int.self)
    guard (0..<4).contains(count) else { throw Problem.savedWorkDamaged }
    self.init(count)
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(count)
  }
}
