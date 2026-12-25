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
    askForFonts()
    _ = DisplayFont.isRegistered
    let key = "AppleFontSmoothing" as CFString
    if CFPreferencesCopyAppValue(key, kCFPreferencesCurrentApplication) == nil {
      CFPreferencesSetAppValue(key, 0 as CFNumber, kCFPreferencesCurrentApplication)
    }
  }

  /// Asks macOS for a font by its name, once and before anybody else can. If a dozen threads ask for the first time at
  /// the same moment, as they may when several pages of a document are read, macOS sometimes never answers any of them,
  /// and none of those pages would ever come.
  private static func askForFonts() { _ = CTFontCreateWithName("Times New Roman" as CFString, 12, nil) }

  // MARK: Colour

  public var text: Tint { Palette.text }
  public var soft: Tint { increasesContrast ? Palette.text : Palette.soft }
  public var softOnRaised: Tint { increasesContrast ? Palette.text : Palette.softOnRaised }
  public var faint: Tint { increasesContrast ? Palette.soft : Palette.faint }
  public var toolText: Tint { increasesContrast ? Palette.text : Palette.toolText }

  /// What is written and drawn on the margin.
  public var margin: OnMargin { OnMargin(increasesContrast: increasesContrast) }

  /// The thin line between things on green.
  public var hairline: Tint { Palette.line.opacity(increasesContrast ? 0.4 : 0.2) }
  public var paperLine: Tint { increasesContrast ? Palette.paperLineStrong : Palette.paperLine }
  public var paperOutline: Tint { increasesContrast ? Palette.paperOutlineStrong : Palette.paperOutline }
  var keyOutline: Tint { increasesContrast ? Palette.paperOutlineStrong : Palette.paperKey }
  public var signatureLine: Tint { increasesContrast ? Palette.paperOutlineStrong : Palette.signatureLine }
  var padLine: Tint { increasesContrast ? Palette.marginSoft : Palette.padLine }
  /// The outline of a button on `Palette.paperFoot`.
  var footOutline: Tint { increasesContrast ? Palette.marginSoft : Palette.footOutline }
  /// Under what is chosen or in hand on paper: a wash of green, and a line of it round what stands by itself.
  func lit(_ amount: Double = 0.1, on ground: Tint = Palette.paper) -> Color {
    wash(Palette.find, increasesContrast ? amount + 0.06 : amount, on: ground)
  }
  public var paperSoft: Tint { increasesContrast ? Palette.ink : Palette.paperSoft }

  /// A light wash on a ground. With Reduce Transparency on it is the same colour, mixed beforehand.
  public func wash(_ tint: Tint, _ amount: Double, on ground: Tint) -> Color {
    wash(tint.opacity(amount), on: ground)
  }

  func wash(_ wash: Tint, on ground: Tint) -> Color {
    (reducesTransparency ? wash.over(ground) : wash).color
  }

  public var veil: Color { Palette.veil.opacity(reducesTransparency ? 0.86 : 0.5).color }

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

/// The colours of everything on the warm sheet at the right of the paper. Green words and sage can't be read there.
public struct OnMargin: Equatable, Sendable {
  let increasesContrast: Bool

  public var text: Tint { Palette.ink }
  /// Second lines, names of blanks, and what is suggested for them.
  public var soft: Tint { increasesContrast ? Palette.ink : Palette.marginSoft }
  /// Stands in a field until something is written there.
  public var hint: Tint { increasesContrast ? Palette.ink : Palette.marginHint }
  /// Words that do something.
  public var link: Tint { increasesContrast ? Palette.deep : Palette.marginLink }
  /// Waits for the person: the arrow to a blank.
  public var rust: Tint { Palette.marginRust }
  /// What the person wrote.
  public var pen: Tint { Palette.pen }
  public var hairline: Tint { increasesContrast ? Palette.marginBox : Palette.marginLine }
  /// Round what can be pressed, and round a box that can be ticked.
  var outline: Tint { increasesContrast ? Palette.marginSoft : Palette.marginOutline }
  var box: Tint { increasesContrast ? Palette.ink : Palette.marginBox }
  /// A switch that is off.
  var off: Tint { increasesContrast ? Palette.marginBox : Palette.marginSwitch }

  /// Under the pointer the sheet catches more light, so that words on it are read more easily and never less.
  var hovered: Tint { Palette.paper.opacity(0.5) }
  var pressed: Tint { Palette.ink.opacity(0.1) }
  /// Under what is being worked on. Soft words are too pale for it.
  var chosen: Tint { Palette.find.opacity(increasesContrast ? 0.16 : 0.1) }
}

/// Reads the theme for where a view stands: `@Themed private var theme`.
@propertyWrapper
public struct Themed: DynamicProperty {
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.themeOverride) private var override
  @Environment(\.marginWidth) private var marginWidth

  public init() {}

  @MainActor public var wrappedValue: Theme {
    var theme =
      override
      ?? Theme(
        increasesContrast: contrast == .increased,
        // Asked of SwiftUI, which draws again when the setting changes.
        reducesMotion: ReduceMotion.said ?? reduceMotion,
        reducesTransparency: reduceTransparency, textScale: typeSize.textScale)
    if let marginWidth { theme.textScale *= Theme.marginScale(marginWidth) }
    return theme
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

extension Theme {
  /// On the wide margin of a large window everything is a little larger.
  static func marginScale(_ width: CGFloat) -> CGFloat { width > Measure.margin ? 1.11 : 1 }
}

private struct MarginWidthKey: EnvironmentKey {
  static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
  /// How wide the margin is that a view lies on. Nil everywhere else. `MarginSheet` says it.
  var marginWidth: CGFloat? {
    get { self[MarginWidthKey.self] }
    set { self[MarginWidthKey.self] = newValue }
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
