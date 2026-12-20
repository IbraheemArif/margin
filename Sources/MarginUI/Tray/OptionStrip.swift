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
  var onFindPrivate: () -> Void = {}
  @Themed private var theme

  var body: some View {
    HStack(spacing: 0) {
      switch tool {
      case .draw: draw
      case .text: text
      case .sign: sign
      case .blackOut: blackOut
      case .fill: answers
      }
    }
    .padding(Measure.trayPadding)
    .background { TrayPlate(corner: Corner.strip) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.tray.options(tool.name))
  }

  @ViewBuilder private var draw: some View {
    let words = Words.current.tray
    if shown.contains(.shape) {
      OptionGroup(name: words.shape) {
        ForEach(DrawShape.first) { shape in
          OptionButton(name: shape.name, isOn: options.draw.shape == shape) {
            options.draw.shape = shape
          } label: {
            Icon(shape.icon, size: theme.icon(19))
          }
        }
        let other = DrawShape.more.first { $0 == options.draw.shape }
        MenuButton(name: words.moreShapes, value: other?.name, art: other?.icon ?? .more, isOn: other != nil) {
          DrawShape.more.map { shape in
            .choice(shape.name, isOn: options.draw.shape == shape) { options.draw.shape = shape }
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
        lineStyle
      }
      OptionDivider()
    }
    SwatchRow(swatches: swatches, chosen: $options.draw.colour)
  }

  /// The pen has no use for it. It stays in its place all the same, or the shapes would move under the pointer.
  private var lineStyle: some View {
    let words = Words.current.tray
    let (isDashed, fill, isOfUse) = (options.draw.isDashed, options.draw.fill, options.draw.shape.isShape)
    let value = (isDashed ? words.dashed : words.whole) + (fill == .none ? "" : ", " + words.fills(fill))
    return MenuButton(
      name: words.lineStyle, value: isOfUse ? value : nil, symbol: isDashed && isOfUse ? "square.dashed" : "square",
      isOn: isOfUse && (fill != .none || isDashed)
    ) {
      [
        .choice(words.whole, isOn: !isDashed) { options.draw.isDashed = false },
        .choice(words.dashed, isOn: isDashed) { options.draw.isDashed = true }, .divider,
      ]
        + TextOptions.Ground.allCases.map { ground in
          .choice(words.fills(ground), isOn: fill == ground) { options.draw.fill = ground }
        }
    }
    .disabled(!isOfUse)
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
    match(Words.current.tray.matchHelp)
    letters {
      let words = Words.current.tray
      MenuButton(
        name: words.alignment, value: words.alignments(options.text.alignment), symbol: options.text.alignment.symbol
      ) {
        TextOptions.Alignment.allCases.map { alignment in
          .choice(words.alignments(alignment), isOn: options.text.alignment == alignment) {
            options.text.alignment = alignment
          }
        }
      }
      MenuButton(
        name: words.ground, value: words.grounds(options.text.ground),
        symbol: options.text.ground == .none ? "a.square" : "a.square.fill"
      ) {
        TextOptions.Ground.allCases.map { ground in
          .choice(words.grounds(ground), isOn: options.text.ground == ground) { options.text.ground = ground }
        }
      }
    }
  }

  /// All answers on a form look alike, so where they stand and what is behind them isn't a choice.
  @ViewBuilder private var answers: some View {
    match(Words.current.tray.matchFormHelp)
    letters { EmptyView() }
  }

  @ViewBuilder private func match(_ help: String) -> some View {
    OptionButton(name: Words.current.tray.match, help: help, isOn: options.text.matches) {
      options.text.matches.toggle()
    } label: {
      OptionLabel(text: Words.current.tray.match)
    }
    .fixedSize()
    OptionDivider()
  }

  @ViewBuilder private func letters(@ViewBuilder _ more: () -> some View) -> some View {
    FontChoice(font: $options.text.font)
    SizeStepper(size: $options.text.size)
    OptionDivider()
    let words = Words.current.tray
    OptionGroup(name: words.style) {
      OptionButton(name: words.bold, isOn: options.text.isBold) {
        options.text.isBold.toggle()
      } label: {
        Image(systemName: "bold").font(.system(size: 14))
      }
      OptionButton(name: words.italic, isOn: options.text.isItalic) {
        options.text.isItalic.toggle()
      } label: {
        Image(systemName: "italic").font(.system(size: 14))
      }
      more()
    }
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
    OptionDivider()
    let hiding = Words.current.hiding
    OptionButton(name: hiding.find, help: hiding.findHelp, isOn: false, action: onFindPrivate) {
      HStack(spacing: 7) {
        Image(systemName: "text.magnifyingglass").font(.system(size: 13))
        Text(hiding.find).font(theme.font(.tool))
      }
      .fixedSize()
      .padding(.horizontal, 12)
    }
    .fixedSize()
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

/// Opens a short list of choices.
private struct MenuButton: View {
  let name: String
  /// What is chosen, for VoiceOver.
  var value: String?
  var symbol = ""
  /// Instead of a symbol, one of our own pictures.
  var art: IconArt?
  var isOn = false
  let items: () -> [MenuAnchor.Item]
  @State private var menu = MenuAnchor()

  var body: some View {
    OptionButton(name: name, isOn: isOn) {
      menu.show(items())
    } label: {
      if let art { Icon(art, size: 19) } else { Image(systemName: symbol).font(.system(size: 14)) }
    }
    .accessibilityValue(value ?? "")
    .background { MenuAnchorView(anchor: menu) }
  }
}

/// The name of the font, and a list of those people look for, with all others in a list of their own.
private struct FontChoice: View {
  @Binding var font: String?
  @State private var menu = MenuAnchor()
  @Themed private var theme

  var body: some View {
    let words = Words.current.tray
    OptionButton(name: words.font, isOn: false, action: show) {
      HStack(spacing: 5) {
        Text(font ?? words.ownFont).font(theme.font(.tool)).lineLimit(1).truncationMode(.tail)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
      }
      .padding(.horizontal, 10)
      .frame(maxWidth: 138)
      .fixedSize(horizontal: true, vertical: false)
    }
    .fixedSize()
    .accessibilityValue(font ?? words.ownFont)
    .background { MenuAnchorView(anchor: menu) }
  }

  private func show() {
    let words = Words.current.tray
    func choice(_ name: String) -> MenuAnchor.Item { .choice(name, isOn: font == name) { font = name } }
    let all = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") }
    let known = TextOptions.fonts.filter(all.contains)
    menu.show(
      [.choice(words.ownFont, isOn: font == nil) { font = nil }, .divider] + known.map(choice)
        + (font.map { known.contains($0) ? [] : [choice($0)] } ?? [])
        + [.divider, .list(words.moreFonts, all.map(choice))])
  }
}

extension TextOptions.Alignment {
  fileprivate var symbol: String {
    switch self {
    case .left: "text.alignleft"
    case .centre: "text.aligncenter"
    case .right: "text.alignright"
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
      .focusRing(isFocused || pose.contains(.focused), round: Circle(), on: .green)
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
