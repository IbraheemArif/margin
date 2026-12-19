import AppKit
import SwiftUI

/// What a view may use: the design, adjusted for what the person has asked of their Mac.
public struct Theme: Equatable, Sendable {
  public var increasesContrast: Bool
  public var reducesMotion: Bool
  public var reducesTransparency: Bool
  public var textScale: CGFloat

  public init(
    increasesContrast: Bool = false, reducesMotion: Bool = false, reducesTransparency: Bool = false,
    textScale: CGFloat = 1
  ) {
    self.increasesContrast = increasesContrast
    self.reducesMotion = reducesMotion
    self.reducesTransparency = reducesTransparency
    self.textScale = textScale
  }

  /// Call this once, before the first window is made.
  ///
  /// It registers the display font, and draws text without the weight macOS adds to it. That weight makes light words
  /// on green look one step bolder than they are. Someone who chose a weight for their whole Mac keeps it.
  @MainActor
  public static func prepare() {
    _ = DisplayFont.isRegistered
    let key = "AppleFontSmoothing" as CFString
    if CFPreferencesCopyAppValue(key, kCFPreferencesCurrentApplication) == nil {
      CFPreferencesSetAppValue(key, 0 as CFNumber, kCFPreferencesCurrentApplication)
    }
  }

  // MARK: Colour

  public var text: Tint { Palette.text }
  public var soft: Tint { increasesContrast ? Palette.text : Palette.soft }
  public var softOnMargin: Tint { increasesContrast ? Palette.text : Palette.softOnMargin }
  public var faint: Tint { increasesContrast ? Palette.soft : Palette.faint }
  public var toolText: Tint { increasesContrast ? Palette.text : Palette.toolText }

  /// The thin line between things on green.
  public var hairline: Tint { Palette.line.opacity(increasesContrast ? 0.4 : 0.2) }
  public var paperLine: Tint { increasesContrast ? doubled(Palette.paperLine) : Palette.paperLine }
  public var paperOutline: Tint { increasesContrast ? doubled(Palette.paperOutline) : Palette.paperOutline }
  public var signatureLine: Tint { increasesContrast ? doubled(Palette.signatureLine) : Palette.signatureLine }
  public var paperSoft: Tint { increasesContrast ? Palette.ink : Palette.paperSoft }

  /// A light wash on green. With Reduce Transparency on it is the same colour, mixed beforehand.
  public func wash(_ tint: Tint, _ amount: Double, on ground: Tint) -> Color {
    let wash = tint.opacity(amount)
    return (reducesTransparency ? wash.over(ground) : wash).color
  }

  public var veil: Color { Palette.veil.opacity(reducesTransparency ? 0.86 : 0.5).color }

  private func doubled(_ line: Tint) -> Tint {
    // Twice as far from the paper it is drawn on.
    let paper = Palette.paper
    func away(_ value: Double, _ from: Double) -> Double { max(0, from - 2 * (from - value)) }
    return Tint(
      red: away(line.red, paper.red), green: away(line.green, paper.green), blue: away(line.blue, paper.blue))
  }

  // MARK: Type

  public func font(_ type: ControlType) -> Font {
    SystemFont.font(size: type.size * textScale, weight: type.weight)
  }

  public func font(_ type: DisplayType) -> Font {
    Font(DisplayFont.font(size: type.size * displayScale))
  }

  /// Text this large already reads easily, so it grows more slowly and keeps fitting its line.
  var displayScale: CGFloat { 1 + (textScale - 1) * 0.4 }

  /// The height of a line of text.
  public func line(_ length: CGFloat) -> CGFloat { (length * textScale).rounded() }

  /// A control that holds one line of text grows by as much as the line does, and not by its empty space.
  public func grown(_ height: CGFloat) -> CGFloat { (height + 16 * (textScale - 1)).rounded() }

  /// Icons beside words grow with them, but less, because they are easier to see.
  public func icon(_ size: CGFloat) -> CGFloat { (size * (1 + (textScale - 1) * 0.6)).rounded() }

  // MARK: Motion

  /// The animation for one kind of movement, or the short fade that replaces it.
  public func animation(_ motion: Motion) -> Animation {
    reducesMotion ? .easeOut(duration: Motion.fade) : motion.animation
  }

  /// For changes of place, which Reduce Motion leaves out altogether.
  public func movement(_ motion: Motion) -> Animation? {
    reducesMotion ? nil : motion.animation
  }

  /// Arrives with a small movement, or only fades.
  public func arrival(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition {
    reducesMotion ? .opacity : .opacity.combined(with: .offset(x: x, y: y))
  }
}

/// Reads the theme for where a view stands: `@Themed private var theme`.
@propertyWrapper
public struct Themed: DynamicProperty {
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.themeOverride) private var override

  public init() {}

  public var wrappedValue: Theme {
    override
      ?? Theme(
        increasesContrast: contrast == .increased, reducesMotion: reduceMotion,
        reducesTransparency: reduceTransparency, textScale: typeSize.textScale)
  }
}

extension DynamicTypeSize {
  /// macOS leaves the system font alone when this changes, so the theme does the growing.
  var textScale: CGFloat {
    switch self {
    case .xSmall, .small, .medium, .large: 1
    case .xLarge: 1.1
    case .xxLarge: 1.2
    case .xxxLarge: 1.3
    default: 1.45
    }
  }
}

private struct ThemeOverrideKey: EnvironmentKey {
  static let defaultValue: Theme? = nil
}

extension EnvironmentValues {
  /// Replaces what the Mac is set to. For the gallery and for previews.
  package var themeOverride: Theme? {
    get { self[ThemeOverrideKey.self] }
    set { self[ThemeOverrideKey.self] = newValue }
  }
}
