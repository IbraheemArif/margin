import SwiftUI

/// One soft shadow, written the way the drawing writes it. `spread` makes it start smaller than the thing that casts it.
public struct CastShadow: Hashable, Sendable {
  public var x: CGFloat
  public var y: CGFloat
  public var blur: CGFloat
  public var spread: CGFloat
  public var strength: Double

  public init(x: CGFloat = 0, y: CGFloat, blur: CGFloat, spread: CGFloat = 0, strength: Double) {
    self.x = x
    self.y = y
    self.blur = blur
    self.spread = spread
    self.strength = strength
  }

  /// A page on the desk.
  public static let page = [
    CastShadow(y: 1, blur: 2, strength: 0.4),
    CastShadow(x: 4, y: 8, blur: 34, spread: -4, strength: 0.5),
    CastShadow(x: -14, y: 14, blur: 60, spread: -10, strength: 0.5),
  ]
  /// The margin, which lies on the desk beside the page.
  static let margin = [
    CastShadow(y: 1, blur: 2, strength: 0.4), CastShadow(x: 10, y: 18, blur: 48, spread: -10, strength: 0.6),
  ]
  /// The wide button on it.
  static let next = [CastShadow(y: 8, blur: 18, spread: -8, strength: 0.6)]
  public static let thumb = [CastShadow(y: 3, blur: 9, strength: 0.5)]
  public static let lifted = [CastShadow(y: 2, blur: 5, strength: 0.4), CastShadow(y: 14, blur: 30, strength: 0.6)]
  public static let staying = [CastShadow(y: 1, blur: 2, strength: 0.3), CastShadow(y: 5, blur: 14, strength: 0.5)]
  /// A small page on a warm ground.
  static let small = [CastShadow(y: 1, blur: 2, strength: 0.22), CastShadow(y: 4, blur: 10, spread: -2, strength: 0.2)]
  /// What lies over the window: a card from the bar, and messages.
  public static let raised = [
    CastShadow(y: 3, blur: 8, strength: 0.35), CastShadow(y: 16, blur: 40, spread: -8, strength: 0.7),
  ]
  public static let sheet = [
    CastShadow(y: 2, blur: 6, strength: 0.25), CastShadow(y: 40, blur: 90, spread: -12, strength: 0.75),
  ]
}

extension View {
  /// The same under a sheet of paper that lies on whole points and is never seen through. It hides the casters by itself,
  /// and without their masks a list of pages is made in half the time.
  func castingUnderPaper(_ shadows: [CastShadow]) -> some View {
    background {
      ForEach(shadows, id: \.self) { shadow in
        Rectangle()
          .inset(by: -shadow.spread)
          .fill(Palette.shade.color)
          .shadow(
            color: Palette.shade.opacity(shadow.strength).color, radius: shadow.blur / 2, x: shadow.x, y: shadow.y)
      }
      .accessibilityHidden(true)
      .allowsHitTesting(false)
    }
  }

  /// Lays the shadows under an opaque shape. The shape must cover its own area, because the casters hide behind it.
  public func casting(_ shadows: [CastShadow], from shape: some InsettableShape = Rectangle()) -> some View {
    background {
      ForEach(shadows, id: \.self) { shadow in
        shape
          .inset(by: -shadow.spread)
          .fill(Palette.shade.color)
          .shadow(
            color: Palette.shade.opacity(shadow.strength).color, radius: shadow.blur / 2, x: shadow.x, y: shadow.y
          )
          // The caster itself must never show at the edge of what it stands behind.
          .mask { ShadowOnly(shape: shape, reach: shadow.blur * 2 + abs(shadow.y) + abs(shadow.x)) }
      }
      .accessibilityHidden(true)
      .allowsHitTesting(false)
    }
  }
}

/// Everything round a shape but not the shape itself.
private struct ShadowOnly<Caster: InsettableShape>: View {
  let shape: Caster
  let reach: CGFloat

  var body: some View {
    GeometryReader { proxy in
      let inside = CGRect(origin: .zero, size: proxy.size)
      Path { path in
        path.addRect(inside.insetBy(dx: -reach, dy: -reach))
        path.addPath(shape.path(in: inside))
      }
      .fill(style: FillStyle(eoFill: true))
    }
  }
}

extension Gradient {
  /// A shadow's edge: strong at first and gone at the end, falling the way a blurred edge does.
  static func falloff(_ tint: Tint, strength: Double, steps: Int = 10) -> Gradient {
    Gradient(
      stops: (0...steps).map { step in
        let t = Double(step) / Double(steps)
        let fall = (1 - t) * (1 - t) * (1 + 2 * t) * (1 - t)
        return Gradient.Stop(color: tint.opacity(strength * fall).color, location: t)
      })
  }
}
