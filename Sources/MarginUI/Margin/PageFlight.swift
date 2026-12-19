import SwiftUI

/// The way a page goes to the margin, or back: along a slight arc, turning a little as it lands.
public struct FlightPath: Equatable, Sendable {
  public var start: CGRect
  public var end: CGRect

  public init(start: CGRect, end: CGRect) {
    self.start = start
    self.end = end
  }

  /// - Parameter progress: From 0 at the start to 1 at the end.
  public func frame(at progress: Double) -> CGRect {
    func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
    let middle = CGPoint(
      x: mix(start.midX, end.midX), y: mix(start.midY, end.midY) - lift * 4 * progress * (1 - progress))
    let size = CGSize(width: mix(start.width, end.width), height: mix(start.height, end.height))
    return CGRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
  }

  /// How far the middle of the way is above a straight line.
  var lift: CGFloat {
    min(hypot(end.midX - start.midX, end.midY - start.midY) * 0.12, 60)
  }
}

/// Carries a picture of a page between the paper and the margin. Put it over both, and animate `progress` from 0 to 1
/// or back with `theme.animation(.page)`. It can be turned round at any point.
public struct PageFlight: View, Animatable {
  private let image: Image?
  private let path: FlightPath
  private var progress: Double
  @Themed private var theme

  public nonisolated var animatableData: Double {
    get { progress }
    set { progress = newValue }
  }

  /// - Parameters:
  ///   - path: From the page on the paper to `TiltedSheet` in the margin.
  public init(image: Image?, path: FlightPath, progress: Double) {
    self.image = image
    self.path = path
    self.progress = progress
  }

  public var body: some View {
    let frame = path.frame(at: theme.reducesMotion ? progress.rounded() : progress)
    PagePicture(image: image)
      .frame(width: max(frame.width, 1), height: max(frame.height, 1))
      .casting(CastShadow.lifted)
      .rotationEffect(TiltedSheet.tilt * progress)
      .position(x: frame.midX, y: frame.midY)
      .opacity(theme.reducesMotion ? abs(progress - 0.5) * 2 : 1)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}
