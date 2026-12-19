import AppKit
import SwiftUI

/// One colour from the design, kept as numbers so its contrast can be tested and its mixes worked out exactly.
public struct Tint: Hashable, Sendable {
  public let red: Double
  public let green: Double
  public let blue: Double
  public let alpha: Double

  public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }

  /// Takes the colour the way the design writes it: `0x182F25`.
  public init(_ hex: UInt32, alpha: Double = 1) {
    self.init(
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      alpha: alpha)
  }

  public var color: Color { Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha) }

  public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

  public var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

  public func opacity(_ alpha: Double) -> Tint {
    Tint(red: red, green: green, blue: blue, alpha: self.alpha * alpha)
  }

  /// This colour laid over an opaque one.
  public func over(_ ground: Tint) -> Tint {
    ground.mixed(with: Tint(red: red, green: green, blue: blue), by: alpha)
  }

  public func mixed(with other: Tint, by amount: Double) -> Tint {
    Tint(
      red: red + (other.red - red) * amount,
      green: green + (other.green - green) * amount,
      blue: blue + (other.blue - blue) * amount,
      alpha: alpha + (other.alpha - alpha) * amount)
  }

  /// The WCAG 2 contrast ratio, from 1 to 21, of this colour as text on an opaque ground.
  public func contrast(on ground: Tint) -> Double {
    let pair = [over(ground).luminance, ground.luminance].sorted()
    return (pair[1] + 0.05) / (pair[0] + 0.05)
  }

  private var luminance: Double {
    func linear(_ value: Double) -> Double {
      value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
  }
}
