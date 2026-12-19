import Foundation

/// A signature as it was drawn, so it stays sharp at every size.
public struct Signature: Codable, Equatable, Identifiable, Sendable {
  /// In points, from the bottom left, like everything the app draws on a page.
  public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double
    /// From 0 to 1, for the width of the line. How fast someone signs is not kept, because nothing
    /// needs it and it would help to imitate them.
    public var pressure: Double

    public init(x: Double, y: Double, pressure: Double = 1) {
      self.x = x
      self.y = y
      self.pressure = pressure
    }
  }

  public var id: UUID
  /// Each stroke is one touch, from pressing down to letting go.
  public var strokes: [[Point]]

  public init(id: UUID = UUID(), strokes: [[Point]]) {
    self.id = id
    self.strokes = strokes
  }

  var fits: Bool {
    strokes.reduce(0) { $0 + $1.count } <= StoreLimits.pointsPerSignature
      && strokes.joined().allSatisfy { $0.x.isFinite && $0.y.isFinite && (0...1).contains($0.pressure) }
  }
}

extension Signature.Point: Codable {
  // Three numbers in a row. With names, every point would take about three times the space.
  public init(from decoder: any Decoder) throws {
    var numbers = try decoder.unkeyedContainer()
    x = try numbers.decode(Double.self)
    y = try numbers.decode(Double.self)
    pressure = try numbers.decode(Double.self)
  }

  public func encode(to encoder: any Encoder) throws {
    var numbers = encoder.unkeyedContainer()
    try numbers.encode(x)
    try numbers.encode(y)
    try numbers.encode(pressure)
  }
}

extension Signature: CustomStringConvertible, CustomReflectable {
  public var description: String { "Signature" }
  public var customMirror: Mirror { Mirror(self, children: [:]) }
}
