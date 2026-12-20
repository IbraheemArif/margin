import SwiftUI

/// The tools, in a tray at the foot of the desk. They never move. A tool's own options rise in a strip above it.
public struct Tray: View {
  private let chosen: TrayTool?
  private let styled: TrayTool?
  private let swatches: [Swatch]
  private let shown: Set<DrawOption>
  private let signature: [InkStroke]?
  @Binding private var options: ToolOptions
  private let onSignature: () -> Void
  private let onKind: (PrivateKind) -> Void
  private let onChoose: (TrayTool) -> Void

  @Themed private var theme
  @Namespace private var space

  /// - Parameters:
  ///   - chosen: The tool in hand, or nil.
  ///   - styled: The tool whose options are shown. It is another one while a mark it made is selected.
  ///   - shown: Which of the options for drawing do something now.
  ///   - signature: The one that Sign puts on a line, if any is kept.
  ///   - onSignature: Someone wants to draw one, or to choose another.
  ///   - onChoose: Called for every press, also on the tool already chosen.
  public init(
    chosen: TrayTool?, styled: TrayTool?, options: Binding<ToolOptions>, swatches: [Swatch] = Swatch.standard,
    shown: Set<DrawOption> = Set(DrawOption.allCases), signature: [InkStroke]? = nil,
    onSignature: @escaping () -> Void = {}, onKind: @escaping (PrivateKind) -> Void = { _ in },
    onChoose: @escaping (TrayTool) -> Void
  ) {
    self.chosen = chosen
    self.styled = styled
    _options = options
    self.swatches = swatches
    self.shown = shown
    self.signature = signature
    self.onSignature = onSignature
    self.onKind = onKind
    self.onChoose = onChoose
  }

  public init(
    chosen: TrayTool?, options: Binding<ToolOptions>, swatches: [Swatch] = Swatch.standard,
    onChoose: @escaping (TrayTool) -> Void
  ) {
    self.init(chosen: chosen, styled: chosen, options: options, swatches: swatches, onChoose: onChoose)
  }

  public var body: some View {
    let words = Words.current
    HStack(spacing: 2) {
      ForEach(TrayTool.allCases) { tool in
        ToolButton(tool: tool, isChosen: tool == chosen, space: space) { onChoose(tool) }
          .anchorPreference(key: ToolBounds.self, value: .bounds) { [tool: $0] }
      }
    }
    .padding(5)
    .background { TrayPlate() }
    .answersToPointer()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.tray.tools)
    .accessibilitySortPriority(1)
    // Behind the tray, so the strip rises from under it and lays no shadow on it.
    .backgroundPreferenceValue(ToolBounds.self) { bounds in
      GeometryReader { proxy in
        OverTool(
          tool: styled.flatMap { bounds[$0] }.map { proxy[$0].midX } ?? proxy.size.width / 2,
          gap: Measure.trayStripSpacing
        ) {
          ZStack {
            if let styled, styled.hasOptions {
              OptionStrip(
                tool: styled, options: $options, swatches: swatches, shown: shown, signature: signature,
                onSignature: onSignature, onKind: onKind
              )
              .answersToPointer()
              .transition(theme.arrival(y: 10))
              .id(StripID(tool: styled, shown: styled == .draw ? shown : []))
            }
          }
        }
      }
    }
    .animation(theme.animation(.hover), value: chosen)
    .animation(theme.animation(.hover), value: styled)
    .animation(theme.animation(.hover), value: shown)
    .environment(\.colorScheme, .dark)
  }

  /// One strip gives way to another when it is about something else.
  private struct StripID: Hashable {
    let tool: TrayTool
    let shown: Set<DrawOption>
  }
}

private struct ToolBounds: PreferenceKey {
  static let defaultValue: [TrayTool: Anchor<CGRect>] = [:]

  static func reduce(value: inout [TrayTool: Anchor<CGRect>], nextValue: () -> [TrayTool: Anchor<CGRect>]) {
    value.merge(nextValue()) { $1 }
  }
}

/// Puts the strip above the tray and over the tool it belongs to, as far as the tray's ends allow.
private struct OverTool: Layout {
  let tool: CGFloat
  let gap: CGFloat

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    proposal.replacingUnspecifiedDimensions()
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for subview in subviews {
      var size = subview.sizeThatFits(.unspecified)
      // Two strips of nearly the same width look like a mistake, so then they are made the same.
      if size.width > bounds.width * 0.8 { size.width = max(size.width, bounds.width) }
      let x = Self.leading(tool: tool, strip: size.width, tray: bounds.width)
      subview.place(
        at: CGPoint(x: bounds.minX + x, y: bounds.minY - gap - size.height), proposal: ProposedViewSize(size))
    }
  }

  /// A strip wider than the tray is centred on it instead.
  static func leading(tool: CGFloat, strip: CGFloat, tray: CGFloat) -> CGFloat {
    guard strip < tray else { return ((tray - strip) / 2).rounded() }
    let leading = min(max(tool - strip / 2, 0), tray - strip).rounded()
    // Ends that nearly line up look like a mistake, so they are made to.
    if leading < 24 { return 0 }
    return tray - strip - leading < 24 ? tray - strip : leading
  }
}

/// The raised ground of the tray and of the strip above it.
struct TrayPlate: View {
  var corner = Corner.tray
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: corner, style: .circular)
    shape.fill(Palette.tray.color)
      .overlay { TopLight(corner: corner).fill(Tint.white.opacity(0.1).color) }
      .overlay {
        ParallelRectangle(corner: corner, insetAmount: -1)
          .strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.5 : 0.14).color, lineWidth: 1)
      }
      .casting(CastShadow.tray, from: shape)
  }
}

private struct ToolButton: View {
  let tool: TrayTool
  let isChosen: Bool
  let space: Namespace.ID
  let action: () -> Void

  var body: some View {
    Button(action: action) { Text(tool.name) }
      .buttonStyle(ToolButtonStyle(tool: tool, isChosen: isChosen, space: space))
      .focusEffectDisabled()
      .help(Words.current.general.withKey(tool.name, String(tool.key).uppercased()))
      .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

private struct ToolButtonStyle: ButtonStyle {
  let tool: TrayTool
  let isChosen: Bool
  let space: Namespace.ID

  func makeBody(configuration: Configuration) -> some View {
    ToolFace(
      label: configuration.label, tool: tool, isChosen: isChosen, isPressed: configuration.isPressed, space: space)
  }
}

private struct ToolFace<Label: View>: View {
  let label: Label
  let tool: TrayTool
  let isChosen: Bool
  let isPressed: Bool
  let space: Namespace.ID

  @Themed private var theme
  @Environment(\.isFocused) private var isFocused
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Corner.tool, style: .circular)
    let pressed = isPressed || pose.contains(.pressed)
    let hovered = isHovered || pose.contains(.hovered)
    HStack(spacing: 8) {
      Icon(tool.icon, size: theme.icon(20), mark: isChosen ? Palette.pencil.color : nil)
      label
        .font(theme.font(.tool))
        .lineLimit(1)
        .fixedSize()
    }
    .foregroundStyle((isChosen ? Palette.ink : hovered ? theme.text : theme.toolText).color)
    .padding(.horizontal, 13)
    .frame(height: theme.grown(40))
    .background {
      shape.fill(
        pressed
          ? theme.wash(Palette.shade, 0.22, on: Palette.tray)
          : hovered ? theme.wash(Palette.line, 0.09, on: Palette.tray) : Palette.line.opacity(0).color)
      if isChosen {
        // One plate that goes from tool to tool, so the eye sees where the choice went.
        shape.fill(pressed ? Palette.cream.mixed(with: Palette.ink, by: 0.14).color : Palette.cream.color)
          .modifier(TravellingPlate(space: space, travels: !theme.reducesMotion))
      }
    }
    .focusRing(isFocused || pose.contains(.focused), corner: Corner.tool, on: .green)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: hovered)
    .animation(pressed ? nil : theme.animation(.press), value: pressed)
  }
}

private struct TravellingPlate: ViewModifier {
  let space: Namespace.ID
  let travels: Bool

  func body(content: Content) -> some View {
    if travels {
      content.matchedGeometryEffect(id: "chosen", in: space)
    } else {
      content.transition(.opacity)
    }
  }
}
