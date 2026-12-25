import SwiftUI

/// A button with words on it. The words say what will happen.
public struct MarginButton: View {
  public enum Kind: CaseIterable, Sendable {
    /// The main thing to do, on green.
    case cream
    /// The main thing to do in the toolbar, where nothing is as bright as what sends a copy.
    case raised
    case outlineOnGreen
    /// The main thing to do, on paper.
    case deep
    case outlineOnPaper
    /// At the foot of a sheet, which is a little darker.
    case outlineOnFoot
    /// On the margin, where `deep` is the main thing to do as well.
    case outlineOnMargin
    /// What can't be undone, on paper. It never looks like the button that means go on everywhere else.
    case forGood

    var ground: Ground {
      switch self {
      case .cream, .raised, .outlineOnGreen: .green
      case .deep, .outlineOnPaper, .outlineOnFoot, .forGood: .paper
      case .outlineOnMargin: .warm
      }
    }
  }

  public enum Size: Sendable {
    /// Beside a note.
    case small
    /// In the title bar and at the foot of a sheet.
    case regular
    /// The last step.
    case large
    /// Opening a document, in the empty window.
    case opening

    var height: CGFloat {
      switch self {
      case .small: Measure.press
      case .regular: 32
      case .large: 40
      case .opening: 42
      }
    }

    var padding: CGFloat {
      switch self {
      case .small: 11
      case .regular: 15
      case .large, .opening: 20
      }
    }

    var corner: CGFloat { self == .small ? Corner.small : Corner.large }
  }

  static let closePadding: CGFloat = 12

  public enum Key: Sendable {
    /// Return.
    case main
    /// Escape.
    case cancel
  }

  private let title: String
  private let kind: Kind
  private let size: Size
  private let key: Key?
  private let fillsWidth: Bool
  private let isClose: Bool
  private let casts: [CastShadow]
  private let action: () -> Void

  /// - Parameter isClose: Two of them share the narrow margin, and their words come nearer to the edge.
  public init(
    _ title: String, kind: Kind, size: Size = .regular, key: Key? = nil, fillsWidth: Bool = false,
    isClose: Bool = false, casts: [CastShadow] = [], action: @escaping () -> Void
  ) {
    self.title = title
    self.kind = kind
    self.size = size
    self.key = key
    self.fillsWidth = fillsWidth
    self.isClose = isClose
    self.casts = casts
    self.action = action
  }

  public var body: some View {
    Button(action: action) {
      Text(title).lineLimit(1)
    }
    .buttonStyle(MarginButtonStyle(kind: kind, size: size, fillsWidth: fillsWidth, isClose: isClose, casts: casts))
    .keyboardShortcut(shortcut)
    .focusEffectDisabled()
  }

  private var shortcut: KeyboardShortcut? {
    switch key {
    case .main: .defaultAction
    case .cancel: .cancelAction
    case nil: nil
    }
  }
}

struct MarginButtonStyle: ButtonStyle {
  let kind: MarginButton.Kind
  let size: MarginButton.Size
  let fillsWidth: Bool
  var isClose = false
  let casts: [CastShadow]

  func makeBody(configuration: Configuration) -> some View {
    MarginButtonFace(
      label: configuration.label, isPressed: configuration.isPressed, kind: kind, size: size, fillsWidth: fillsWidth,
      isClose: isClose, casts: casts)
  }
}

private struct MarginButtonFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let kind: MarginButton.Kind
  let size: MarginButton.Size
  let fillsWidth: Bool
  let isClose: Bool
  let casts: [CastShadow]

  @Themed private var theme
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.marginWidth) private var marginWidth
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let pressed = isPressed || pose.contains(.pressed)
    let hovered = (isHovered || pose.contains(.hovered)) && isEnabled
    let height = theme.grown(size.height)
    let shape = RoundedRectangle.rounded(size.corner)

    label
      .font(theme.font(size == .large || size == .opening ? .largeButton : .button))
      .foregroundStyle(words.color)
      .padding(.horizontal, isClose ? MarginButton.closePadding : size.padding)
      .frame(maxWidth: fillsWidth ? .infinity : nil)
      .frame(height: height)
      .background {
        shape.fill(ground(hovered: hovered, pressed: pressed))
        if let outline {
          shape.strokeBorder(outline.color, lineWidth: 1)
        }
        // A pressed button lies flat and catches no light.
        if kind == .cream, size != .small, !pressed, isEnabled {
          TopLight(corner: size.corner).fill(Tint.white.opacity(0.5).color)
        }
      }
      .casting(isEnabled ? casts : [], from: shape)
      .focusRing(isFocused || pose.contains(.focused), corner: size.corner, on: kind.ground)
      .contentShape(Rectangle().inset(by: min(0, (height - Measure.hit) / 2)))
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: hovered)
      // Down at once, and back up in ninety milliseconds.
      .animation(pressed ? nil : theme.animation(.press), value: pressed)
  }

  private var isFilled: Bool {
    switch kind {
    case .cream, .raised, .deep: true
    case .outlineOnGreen, .outlineOnPaper, .outlineOnFoot, .outlineOnMargin, .forGood: false
    }
  }

  private var words: Tint {
    // They can be read as well while it can't be pressed, on every ground and in every kind.
    if !isEnabled { return kind.ground == .green ? Palette.soft : Palette.dimmed }
    return switch kind {
    case .forGood: Palette.marginRust
    case .cream, .outlineOnPaper, .outlineOnFoot: Palette.ink
    case .outlineOnMargin: theme.margin.text
    case .outlineOnGreen, .raised: Palette.text
    case .deep: Palette.cream
    }
  }

  /// At half its strength while it can't be pressed.
  private var outline: Tint? { isEnabled ? line : line?.opacity(0.5) }

  private var line: Tint? {
    switch kind {
    case .outlineOnGreen: theme.hairline
    case .outlineOnPaper, .forGood: theme.paperOutline
    case .raised: theme.increasesContrast ? theme.hairline : nil
    case .outlineOnFoot: theme.footOutline
    case .outlineOnMargin: theme.margin.outline
    case .cream, .deep: nil
    }
  }

  private func ground(hovered: Bool, pressed: Bool) -> Color {
    if !isEnabled, isFilled {
      return kind == .deep
        ? theme.wash(Palette.deep, 0.14, on: marginWidth == nil ? Palette.paper : Palette.margin)
        : theme.wash(Palette.line, 0.14, on: Palette.bar)
    }
    switch kind {
    case .forGood:
      if pressed { return theme.wash(Palette.marginRust, 0.16, on: Palette.paper) }
      return hovered ? theme.wash(Palette.marginRust, 0.08, on: Palette.paper) : Palette.marginRust.opacity(0).color
    case .cream:
      if pressed { return Palette.cream.mixed(with: Palette.ink, by: 0.14).color }
      return (hovered ? Palette.cream.mixed(with: .white, by: 0.45) : Palette.cream).color
    case .raised:
      if pressed { return Palette.plate.mixed(with: Palette.shade, by: 0.3).color }
      return (hovered ? Palette.plate.mixed(with: .white, by: 0.08) : Palette.plate).color
    case .deep:
      if pressed { return Palette.deep.mixed(with: Palette.shade, by: 0.4).color }
      return (hovered ? Palette.deep.mixed(with: Palette.raised, by: 0.5) : Palette.deep).color
    case .outlineOnGreen:
      if pressed { return theme.wash(Palette.shade, 0.2, on: Palette.raised) }
      return hovered ? theme.wash(Palette.line, 0.1, on: Palette.raised) : Palette.line.opacity(0).color
    case .outlineOnPaper, .outlineOnFoot:
      let paper = kind == .outlineOnFoot ? Palette.paperFoot : Palette.paper
      if pressed { return theme.wash(Palette.deep, 0.14, on: paper) }
      return hovered ? theme.wash(Palette.deep, 0.05, on: paper) : Palette.deep.opacity(0).color
    case .outlineOnMargin:
      if pressed { return theme.wash(theme.margin.pressed, on: Palette.margin) }
      return hovered ? theme.wash(theme.margin.hovered, on: Palette.margin) : Palette.paper.opacity(0).color
    }
  }
}

/// The thin light along the top edge of something raised.
struct TopLight: Shape {
  let corner: CGFloat

  func path(in rect: CGRect) -> Path {
    let whole = RoundedRectangle.rounded(corner).path(in: rect)
    return whole.subtracting(whole.offsetBy(dx: 0, dy: 1))
  }
}
