import SwiftUI

/// The options of one tool.
struct OptionStrip: View {
  let tool: TrayTool
  @Binding var options: ToolOptions
  let swatches: [Swatch]
  var shown = Set(DrawOption.allCases)
  /// The one that is used next, if any is kept.
  var signature: [InkStroke]?
  var onSignature: () -> Void = {}
  @Themed private var theme

  var body: some View {
    HStack(spacing: 0) {
      switch tool {
      case .draw: draw
      case .text: text
      case .sign: sign
      case .blackOut: blackOut
      case .fill: EmptyView()
      }
    }
    .padding(5)
    .background { TrayPlate() }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.tray.options(tool.name))
  }

  @ViewBuilder private var draw: some View {
    let words = Words.current.tray
    if shown.contains(.shape) {
      OptionGroup(name: words.shape) {
        ForEach(DrawShape.allCases) { shape in
          OptionButton(name: shape.name, isOn: options.draw.shape == shape) {
            options.draw.shape = shape
          } label: {
            Icon(shape.icon, size: theme.icon(19))
          }
        }
      }
      OptionDivider()
    }
    if shown.contains(.width) {
      OptionGroup(name: words.width) {
        ForEach(LineWidth.allCases) { width in
          OptionButton(name: width.name, isOn: options.draw.width == width) {
            options.draw.width = width
          } label: {
            WidthSample(width: width)
          }
        }
      }
      OptionDivider()
    }
    SwatchRow(swatches: swatches, chosen: $options.draw.colour)
  }

  /// What will be put on the line, and the way to another one.
  @ViewBuilder private var sign: some View {
    let words = Words.current.signature
    if let signature {
      SignatureShape(strokes: signature)
        .fill(theme.text.color)
        .frame(width: 84, height: 24)
        .padding(.horizontal, 10)
        .accessibilityElement()
        .accessibilityLabel(words.inUse)
        .accessibilityAddTraits(.isImage)
      OptionDivider()
    }
    let name = signature == nil ? words.drawName : words.another
    OptionButton(name: name, isOn: false, action: onSignature) { OptionLabel(text: name) }
      // The line beside it would take the room otherwise.
      .fixedSize()
  }

  @ViewBuilder private var text: some View {
    OptionButton(name: Words.current.tray.match, help: Words.current.tray.matchHelp, isOn: options.text.matches) {
      options.text.matches.toggle()
    } label: {
      OptionLabel(text: Words.current.tray.match)
    }
    .fixedSize()
    OptionDivider()
    SizeStepper(size: $options.text.size)
    OptionDivider()
    SwatchRow(swatches: swatches, chosen: $options.text.colour)
  }

  @ViewBuilder private var blackOut: some View {
    let words = Words.current.tray
    OptionGroup(name: words.blackOut) {
      OptionButton(name: words.wordsOnly, help: words.wordsHelp, isOn: options.blackOut == .words) {
        options.blackOut = .words
      } label: {
        OptionLabel(text: words.wordsOnly)
      }
      .fixedSize()
      OptionButton(name: words.area, help: words.areaHelp, isOn: options.blackOut == .area) {
        options.blackOut = .area
      } label: {
        OptionLabel(text: words.area)
      }
      .fixedSize()
    }
    OptionDivider()
    OptionGroup(name: words.coverColour) {
      OptionButton(name: words.blackCover, help: words.blackHelp, isOn: options.cover == .black) {
        options.cover = .black
      } label: {
        OptionLabel(text: words.blackCover)
      }
      .fixedSize()
      OptionButton(name: words.whiteOut, help: words.whiteHelp, isOn: options.cover == .paper) {
        options.cover = .paper
      } label: {
        OptionLabel(text: words.whiteOut)
      }
      .fixedSize()
    }
  }
}

private struct OptionGroup<Content: View>: View {
  let name: String
  @ViewBuilder let content: Content

  var body: some View {
    HStack(spacing: 3) { content }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(name)
  }
}

private struct OptionDivider: View {
  @Themed private var theme

  var body: some View {
    theme.hairline.color
      .frame(width: 1, height: 22)
      .padding(.horizontal, 8)
      .frame(maxWidth: .infinity)
      .accessibilityHidden(true)
  }
}

private struct OptionLabel: View {
  let text: String
  @Themed private var theme

  var body: some View {
    Text(text)
      .font(theme.font(.tool))
      .fixedSize()
      .padding(.horizontal, 12)
  }
}

private struct OptionButton<Label: View>: View {
  let name: String
  var help: String?
  let isOn: Bool
  let action: () -> Void
  @ViewBuilder let label: Label

  @Themed private var theme

  var body: some View {
    QuietButton(
      name: name, help: help, size: CGSize(width: 34, height: 34), corner: Corner.large, isOn: isOn, action: action
    ) {
      label.foregroundStyle((isOn ? theme.text : theme.toolText).color)
    }
  }
}

/// A short line as thick as the one it stands for, level and on whole pixels.
private struct WidthSample: View {
  let width: LineWidth

  var body: some View {
    let height: CGFloat =
      switch width {
      case .thin: 1
      case .medium: 2
      case .thick: 4
      }
    Capsule()
      .frame(width: 16, height: height)
      .frame(width: 19, height: 20)
      .accessibilityHidden(true)
  }
}

private struct SwatchRow: View {
  let swatches: [Swatch]
  @Binding var chosen: Swatch?

  var body: some View {
    OptionGroup(name: Words.current.tray.colour) {
      ForEach(swatches) { swatch in
        SwatchButton(swatch: swatch, isOn: swatch.id == chosen?.id) { chosen = swatch }
      }
    }
    .padding(.horizontal, 1)
  }
}

private struct SwatchButton: View {
  let swatch: Swatch
  let isOn: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) { Color.clear }
      .buttonStyle(SwatchStyle(swatch: swatch, isOn: isOn))
      .focusEffectDisabled()
      .help(swatch.name)
      .accessibilityHint("")
      .accessibilityLabel(swatch.name)
      .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct SwatchStyle: ButtonStyle {
  let swatch: Swatch
  let isOn: Bool

  func makeBody(configuration: Configuration) -> some View {
    SwatchFace(swatch: swatch, isOn: isOn, isPressed: configuration.isPressed)
  }
}

private struct SwatchFace: View {
  let swatch: Swatch
  let isOn: Bool
  let isPressed: Bool

  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    Circle()
      .fill((isPressed ? swatch.tint.mixed(with: Palette.shade, by: 0.25) : swatch.tint).color)
      .frame(width: 18, height: 18)
      .overlay {
        // Dark colours need an edge to be seen on the tray.
        Circle().strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.6 : 0.16).color, lineWidth: 1)
      }
      .overlay {
        Circle()
          .inset(by: -3.5)
          .strokeBorder(Palette.cream.color, lineWidth: 1.5)
          .opacity(isOn ? 1 : isHovered ? 0.35 : 0)
      }
      .focusRing(isFocused || pose.contains(.focused), corner: 12, on: .green)
      .frame(width: 31, height: 34)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(theme.animation(.hover), value: isOn)
  }
}

/// The size of typed words. The number itself can be dragged by VoiceOver and the arrow keys.
private struct SizeStepper: View {
  @Binding var size: Int
  @Themed private var theme

  var body: some View {
    let words = Words.current.tray
    HStack(spacing: 0) {
      OptionButton(name: words.smaller, isOn: false) {
        step(-1)
      } label: {
        Icon(.minus, size: 19)
      }
      .disabled(size <= TextOptions.sizes.lowerBound)
      .accessibilityHidden(true)
      Text(words.points(size))
        .font(theme.font(.tool).monospacedDigit())
        .foregroundStyle(theme.text.color)
        .frame(minWidth: 46 * theme.textScale)
        .accessibilityElement()
        .accessibilityLabel(words.size)
        .accessibilityValue(words.points(size))
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
      OptionButton(name: words.larger, isOn: false) {
        step(1)
      } label: {
        Icon(.plus, size: 19)
      }
      .disabled(size >= TextOptions.sizes.upperBound)
      .accessibilityHidden(true)
    }
    .buttonRepeatBehavior(.enabled)
  }

  private func step(_ amount: Int) {
    size = min(max(size + amount, TextOptions.sizes.lowerBound), TextOptions.sizes.upperBound)
  }
}
