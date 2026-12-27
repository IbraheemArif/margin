import SwiftUI

/// The movements in the design. There are no others.
public enum Motion: CaseIterable, Sendable {
  case press, hover, note, page, travel, slip, shut

  public var seconds: Double {
    switch self {
    case .press: 0.09
    case .hover: 0.14
    case .note: 0.32
    case .page: 0.42
    case .travel: 0.38
    case .slip: 0.24
    case .shut: 0.18
    }
  }

  /// How much of the way is done, for what isn't moved by SwiftUI. It is the same spring as there.
  func progress(after time: Double) -> Double {
    guard time < seconds * 1.6 else { return 1 }
    let way = 2 * Double.pi * time / seconds
    return 1 - (1 + way) * exp(-way)
  }

  /// Things fade for this long instead of moving when Reduce Motion is on.
  public static let fade = 0.12

  /// The same spring, over as soon as nobody could see that it isn't there yet. SwiftUI goes on with its own for more than
  /// twice as long, and works out what it moves for every picture of that. It is for what moves under a hand.
  public var ending: Animation { Animation(EndingSpring(motion: self)) }

  private struct EndingSpring: CustomAnimation {
    let motion: Motion

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
      time < motion.seconds * 1.25 ? value.scaled(by: motion.progress(after: time)) : nil
    }
  }

  /// Springs, so that a movement can be turned round halfway without a jump. None of them bounces.
  var animation: Animation {
    switch self {
    case .press, .hover: .easeOut(duration: seconds)
    case .note, .page, .travel, .slip, .shut: .spring(duration: seconds, bounce: 0)
    }
  }
}
