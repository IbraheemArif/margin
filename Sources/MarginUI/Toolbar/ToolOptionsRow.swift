import SwiftUI

/// What takes away what is selected on the paper.
public struct Removal {
  /// Black and white areas are put back, because what lay under them is there again.
  let isPuttingBack: Bool
  let action: () -> Void

  public init(isPuttingBack: Bool = false, action: @escaping () -> Void) {
    self.isPuttingBack = isPuttingBack
    self.action = action
  }
}

/// What one tool can be told, and at the end what can be done with whatever is selected.
public struct ToolOptionsRow: View {
  private let tool: ToolbarTool
  @Binding private var options: ToolOptions
  private let swatches: [Swatch]
  private let shown: Set<DrawOption>
  private let signature: [InkStroke]?
  private let stamp: String
  private let removal: Removal?
  private let onSignature: () -> Void
  private let onStamp: (String) -> Void
  @Themed private var theme

  /// - Parameters:
  ///   - tool: The one in hand, or the one that made what is selected.
  ///   - shown: Which of the options for drawing are about what is in hand or selected.
  ///   - signature: The one that Sign puts on a line, if any is kept.
  ///   - stamp: The word that Stamp has in hand.
  ///   - removal: Nil while nothing is selected on the paper.
  ///   - onSignature: Someone wants to draw one, or to choose another.
  public init(
    tool: ToolbarTool, options: Binding<ToolOptions>, swatches: [Swatch] = Swatch.standard,
    shown: Set<DrawOption> = Set(DrawOption.allCases), signature: [InkStroke]? = nil, stamp: String = "",
    removal: Removal? = nil, onSignature: @escaping () -> Void = {}, onStamp: @escaping (String) -> Void = { _ in }
  ) {
    self.tool = tool
    _options = options
    self.swatches = swatches
    self.shown = shown
    self.signature = signature
    self.stamp = stamp
    self.removal = removal
    self.onSignature = onSignature
    self.onStamp = onStamp
  }

  /// Whether there is anything to choose for a tool.
  public static func isFor(_ tool: ToolbarTool) -> Bool {
    switch tool {
    case .fill, .text, .sign, .highlight, .draw, .shapes, .stamp, .whiteOut, .blackOut: true
    case .select, .date, .note, .editText, .findPrivate: false
    }
  }

  public var body: some View {
    HStack(spacing: 0) {
      switch tool {
      case .highlight, .draw, .shapes: draw
      case .text: text
      case .sign: sign
      case .whiteOut, .blackOut: covering
      case .fill: answers
      case .stamp: stamps
      case .select, .date, .note, .editText, .findPrivate: EmptyView()
      }
      if let removal {
        if Self.isFor(tool) { OptionDivider() }
        remove(removal)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.tools.options(tool.name))
  }

  private func remove(_ removal: Removal) -> some View {
    let name = removal.isPuttingBack ? Words.current.margin.putBack : Words.current.pages.delete
    return OptionButton(name: name, action: removal.action) {
      HStack(spacing: 6) {
        Icon(removal.isPuttingBack ? .putBack : .delete, size: theme.icon(17))
        Text(name).font(theme.font(.tool))
      }
      .padding(.horizontal, 10)
    }
    .fixedSize()
  }

  @ViewBuilder private var draw: some View {
    let words = Words.current.tools
    if tool == .shapes, shown.contains(.shape) {
      Trough(name: words.shape) {
        ForEach(DrawShape.shapes) { shape in
          TroughButton(name: shape.name, isOn: options.draw.shape == shape) {
            options.draw.shape = shape
          } label: {
            Icon(shape.icon, size: theme.icon(19))
          }
        }
      }
      OptionDivider()
    }
    if shown.contains(.width) {
      Trough(name: words.width) {
        ForEach(LineWidth.allCases) { width in
          TroughButton(name: width.name, isOn: options.draw.width == width) {
            options.draw.width = width
          } label: {
            WidthSample(width: width)
          }
        }
      }
      if tool == .shapes { lineStyle.padding(.leading, 6) }
      OptionDivider()
    }
    SwatchRow(swatches: swatches, chosen: $options.draw.colour)
  }

  private var lineStyle: some View {
    let words = Words.current.tools
    let (isDashed, fill) = (options.draw.isDashed, options.draw.fill)
    return MenuButton(
      name: words.lineStyle,
      value: (isDashed ? words.dashed : words.whole) + (fill == .none ? "" : ", " + words.fills(fill)),
      label: { Text(words.lineStyle).font(theme.font(.tool)) }
    ) {
      [
        .choice(words.whole, isOn: !isDashed) { options.draw.isDashed = false },
        .choice(words.dashed, isOn: isDashed) { options.draw.isDashed = true }, .divider,
      ]
        + TextOptions.Ground.allCases.map { ground in
          .choice(words.fills(ground), isOn: fill == ground) { options.draw.fill = ground }
        }
    }
  }

  private var stamps: some View {
    Trough(name: Words.current.shelf.stamps) {
      ForEach(Words.current.shelf.stampWords, id: \.self) { word in
        TroughButton(name: word, isOn: word == stamp) {
          onStamp(word)
        } label: {
          StampSample(word: word, isOn: word == stamp)
        }
        .fixedSize()
      }
    }
  }

  /// What will be put on the line, and the way to another one.
  @ViewBuilder private var sign: some View {
    let words = Words.current.signature
    if let signature {
      // On paper and in ink, as it will stand on the page.
      SignatureShape(strokes: signature)
        .fill(Palette.pen.color)
        .frame(width: 88, height: 22)
        .frame(width: 104, height: 30)
        .background { Palette.paper.color.castingUnderPaper([CastShadow(y: 1, blur: 3, strength: 0.4)]) }
        .accessibilityElement()
        .accessibilityLabel(words.inUse)
        .accessibilityAddTraits(.isImage)
      OptionDivider()
    }
    let name = signature == nil ? words.drawName : words.another
    MarginButton(name, kind: .outlineOnGreen, size: .small, action: onSignature)
      // The line beside it would take the room otherwise.
      .fixedSize()
  }

  @ViewBuilder private var text: some View {
    match(Words.current.tools.matchPage, Words.current.tools.matchHelp)
    letters {
      let words = Words.current.tools
      MenuButton(
        name: words.alignment, value: words.alignments(options.text.alignment),
        label: { Image(systemName: options.text.alignment.symbol).font(.system(size: 14)) }
      ) {
        TextOptions.Alignment.allCases.map { alignment in
          .choice(words.alignments(alignment), isOn: options.text.alignment == alignment) {
            options.text.alignment = alignment
          }
        }
      }
      MenuButton(
        name: words.ground, value: words.grounds(options.text.ground),
        label: {
          Image(systemName: options.text.ground == .none ? "a.square" : "a.square.fill").font(.system(size: 14))
        }
      ) {
        TextOptions.Ground.allCases.map { ground in
          .choice(words.grounds(ground), isOn: options.text.ground == ground) { options.text.ground = ground }
        }
      }
    }
  }

  /// All answers on a form look alike, so where they stand and what is behind them isn't a choice.
  @ViewBuilder private var answers: some View {
    match(Words.current.tools.matchForm, Words.current.tools.matchFormHelp)
    letters { EmptyView() }
  }

  @ViewBuilder private func match(_ name: String, _ help: String) -> some View {
    TickButton(name: name, help: help, isOn: options.text.matches) {
      options.text.matches.toggle()
    } label: {
      Text(name).font(theme.font(.tool))
    }
    OptionDivider()
  }

  @ViewBuilder private func letters(@ViewBuilder _ more: () -> some View) -> some View {
    FontChoice(font: $options.text.font)
    SizeStepper(size: $options.text.size)
    OptionDivider()
    let words = Words.current.tools
    OptionGroup(name: words.style) {
      TickButton(name: words.bold, isOn: options.text.isBold, isSign: true) {
        options.text.isBold.toggle()
      } label: {
        Image(systemName: "bold").font(.system(size: 14))
      }
      TickButton(name: words.italic, isOn: options.text.isItalic, isSign: true) {
        options.text.isItalic.toggle()
      } label: {
        Image(systemName: "italic").font(.system(size: 14))
      }
      more()
    }
    OptionDivider()
    SwatchRow(swatches: swatches, chosen: $options.text.colour)
  }

  private var covering: some View {
    let words = Words.current.tools
    return Trough(name: tool.name) {
      ForEach(BlackOutMode.allCases) { mode in
        let name = mode == .words ? words.wordsOnly : words.area
        TroughButton(
          name: name, help: mode == .words ? words.wordsHelp : words.areaHelp, isOn: options.blackOut == mode
        ) {
          options.blackOut = mode
        } label: {
          OptionLabel(text: name)
        }
        .fixedSize()
      }
    }
  }
}

extension ToolOptionsRow {
  private static var known: [CGFloat: CGFloat] = [:]

  /// The width of the widest options there are, with everything in them that can be.
  static func widest(scale: CGFloat) -> CGFloat {
    let scale = (scale * 100).rounded() / 100
    if let width = known[scale] { return width }
    func width(_ view: some View) -> CGFloat {
      NSHostingView(rootView: view.fixedSize().environment(\.themeOverride, Theme(textScale: scale))).fittingSize.width
    }
    var options = ToolOptions()
    // Longer than there is room for.
    options.text.font = "The longest name that any font on this Mac can have"
    options.text.size = TextOptions.sizes.upperBound
    let removal = Removal(isPuttingBack: true) {}
    let most =
      ([
        width(ToolOptionsRow(tool: .text, options: .constant(options), removal: removal)),
        width(ToolOptionsRow(tool: .fill, options: .constant(options), swatches: Swatch.forAnswers)),
        width(ToolOptionsRow(tool: .shapes, options: .constant(options), removal: removal)),
        width(ToolOptionsRow(tool: .stamp, options: .constant(options), removal: removal)),
        width(CropBar(pages: 888, onCrop: { _ in }, onCancel: {})),
      ] + HidingBar.widest.map { width($0) }).max() ?? 0
    known[scale] = most
    return most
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

struct OptionDivider: View {
  @Themed private var theme

  var body: some View {
    theme.hairline.color
      .frame(width: 1, height: 22)
      .padding(.horizontal, 8)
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
  let action: () -> Void
  @ViewBuilder let label: Label

  @Themed private var theme

  var body: some View {
    QuietButton(
      name: name, size: CGSize(width: 34, height: 32), corner: Corner.large, action: action
    ) {
      label.foregroundStyle(theme.toolText.color)
    }
  }
}

/// Opens a short list of choices.
private struct MenuButton<Label: View>: View {
  let name: String
  /// What is chosen, for VoiceOver.
  let value: String
  @ViewBuilder let label: Label
  let items: () -> [MenuAnchor.Item]
  @State private var menu = MenuAnchor()

  var body: some View {
    OptionButton(name: name) {
      menu.show(items())
    } label: {
      HStack(spacing: 5) {
        label
        ListArrows()
      }
      .padding(.horizontal, 9)
    }
    .fixedSize()
    .accessibilityValue(value)
    .background { MenuAnchorView(anchor: menu) }
  }
}

/// The two small arrows after everything that opens a list.
private struct ListArrows: View {
  var body: some View {
    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
  }
}

/// The name of the font, and a list of those people look for, with all others in a list of their own.
private struct FontChoice: View {
  @Binding var font: String?
  @State private var menu = MenuAnchor()
  @Themed private var theme

  var body: some View {
    let words = Words.current.tools
    OptionButton(name: words.font, action: show) {
      HStack(spacing: 5) {
        Text(font ?? words.ownFont).font(theme.font(.tool)).lineLimit(1).truncationMode(.tail)
        ListArrows()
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
    let words = Words.current.tools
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

/// A stamp as it is on the page.
private struct StampSample: View {
  let word: String
  let isOn: Bool
  @Themed private var theme

  var body: some View {
    let colour = (isOn ? Tint.white : Palette.pencilOnGreen).color
    Text(word)
      .font(.system(size: 11 * theme.textScale, weight: .bold))
      .tracking(0.8)
      .foregroundStyle(colour)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .overlay { RoundedRectangle.rounded(4).strokeBorder(colour, lineWidth: 1.2) }
      .padding(.horizontal, 6)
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
    OptionGroup(name: Words.current.tools.colour) {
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
        // Dark colours need an edge to be seen on green.
        Circle().strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.8 : 0.5).color, lineWidth: 1)
      }
      .overlay {
        Icon(.done, size: 12, weight: 2.4).foregroundStyle(tick.color).opacity(isOn ? 1 : 0)
      }
      .overlay {
        Circle()
          .inset(by: -3.5)
          .strokeBorder(Palette.cream.color, lineWidth: 1.5)
          .opacity(isOn ? 1 : isHovered ? 0.35 : 0)
      }
      .frame(width: 34, height: 34)
      // Round its place, because round the colour it would lie on the ring of the chosen one.
      .overlay {
        RoundedRectangle.rounded(Corner.large)
          .strokeBorder(Ground.green.focus.color, lineWidth: Measure.focusWidth)
          .opacity(isFocused || pose.contains(.focused) ? 1 : 0)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
      .animation(theme.animation(.hover), value: isOn)
  }

  /// White can't be seen on yellow.
  private var tick: Tint { Tint.white.contrast(on: swatch.tint) >= 3 ? .white : Palette.ink }
}

/// The size of typed words. The number itself can be dragged by VoiceOver and the arrow keys.
private struct SizeStepper: View {
  @Binding var size: Int
  @Themed private var theme

  var body: some View {
    let words = Words.current.tools
    HStack(spacing: 0) {
      OptionButton(name: words.smaller) {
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
      OptionButton(name: words.larger) {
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
