import SwiftUI

/// Every tool with its sign and its name, in a row over the whole window, and what the one in hand can be told: beside
/// them if there is room for it, or else in a row of its own.
public struct Toolbar<Options: View>: View {
  private let measure: ToolbarMeasure
  private let lit: ToolbarPlace
  private let yoursIsOpen: Bool
  private let hint: String?
  private let hasOptions: Bool
  private let onChoose: (ToolbarPlace) -> Void
  private let options: Options

  @Themed private var theme

  /// - Parameters:
  ///   - lit: The tool in hand, or what is done with the pages. One of them always is.
  ///   - hint: A few words on what to do with it. They give way to the options where there isn't room for both.
  ///   - hasOptions: Whether `options` shows anything.
  ///   - onChoose: Called for every press, also on the one that is lit.
  public init(
    _ measure: ToolbarMeasure, lit: ToolbarPlace, yoursIsOpen: Bool = false, hint: String? = nil, hasOptions: Bool,
    onChoose: @escaping (ToolbarPlace) -> Void, @ViewBuilder options: () -> Options
  ) {
    self.measure = measure
    self.lit = lit
    self.yoursIsOpen = yoursIsOpen
    self.hint = hint
    self.hasOptions = hasOptions
    self.onChoose = onChoose
    self.options = options()
  }

  public var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        ToolRow(measure: measure, lit: lit, yoursIsOpen: yoursIsOpen, onChoose: onChoose)
          .answersToPointer()
          .accessibilitySortPriority(1)
        if measure.hasOwnRow {
          Spacer(minLength: 0)
        } else {
          GroupLine(height: measure.tileHeight - 12).padding(.horizontal, ToolbarMeasure.dividerSpace)
          told.frame(height: measure.tileHeight)
        }
      }
      .padding(.horizontal, measure.side)
      .padding(.top, ToolbarMeasure.top)
      .frame(height: measure.toolRow, alignment: .top)
      if measure.hasOwnRow {
        told
          .padding(.horizontal, measure.side)
          .frame(height: measure.optionHeight)
          .background {
            Palette.shade.opacity(0.2).color
              .overlay(alignment: .top) {
                Palette.line.opacity(theme.increasesContrast ? 0.4 : 0.12).color.frame(height: 1)
              }
              .accessibilityHidden(true)
          }
      }
    }
    .background { BarGround() }
    // Nothing here moves or fades when another tool is taken: it happens a hundred times a day.
    .transaction(value: lit) { $0.animation = nil }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
  }

  /// The options, with the hint at the end if it fits, or as much of it as its first sentence.
  private var told: some View {
    ViewThatFits(in: .horizontal) {
      told(hint)
      told(hint.map(Self.firstSentence))
      HStack(spacing: 0) {
        if hasOptions { optionsAtTheirSize } else { words(hint) }
        Spacer(minLength: 0)
      }
    }
  }

  private func told(_ hint: String?) -> some View {
    HStack(spacing: 0) {
      if hasOptions {
        optionsAtTheirSize
        if hint != nil { Spacer(minLength: 20) }
      }
      words(hint)
      if !hasOptions || hint == nil { Spacer(minLength: 0) }
    }
  }

  private static func firstSentence(of hint: String) -> String {
    hint.range(of: ". ").map { String(hint[..<$0.lowerBound]) + "." } ?? hint
  }

  private var optionsAtTheirSize: some View {
    options
      .environment(\.themeOverride, scaled(measure.optionScale))
      .fixedSize()
      .answersToPointer()
  }

  @ViewBuilder private func words(_ hint: String?) -> some View {
    if let hint {
      Text(hint)
        .font(scaled(measure.optionScale).font(.second))
        .foregroundStyle(theme.soft.color)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, measure.hasOwnRow ? 8 : 0)
    }
  }

  private func scaled(_ scale: CGFloat) -> Theme {
    var theme = theme
    theme.textScale = scale
    return theme
  }
}

/// The thin line between two groups.
private struct GroupLine: View {
  let height: CGFloat
  @Themed private var theme

  var body: some View {
    theme.hairline.color.frame(width: 1, height: height).accessibilityHidden(true)
  }
}

/// The tools themselves. Tab stops at them once, and the arrows go from one to the next.
private struct ToolRow: View {
  let measure: ToolbarMeasure
  let lit: ToolbarPlace
  let yoursIsOpen: Bool
  let onChoose: (ToolbarPlace) -> Void

  @FocusState private var hasKeys: Bool
  /// Where the keys are. They begin at the one that is lit.
  @State private var reached: ToolbarPlace?
  @State private var list = MenuAnchor()
  @Environment(\.controlPose) private var pose

  private var place: ToolbarPlace {
    let place = reached ?? lit
    return measure.further.contains(place) ? .further : place
  }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(measure.groups.enumerated()), id: \.offset) { index, group in
        if index > 0 { GroupLine(height: measure.tileHeight - 12).padding(.horizontal, measure.groupSpace) }
        HStack(spacing: 1) {
          ForEach(group, id: \.self) { place in
            ToolButton(
              place: place, measure: measure, isOn: isOn(place),
              hasKeys: self.place == place && (hasKeys || pose.contains(.focused))
            ) { press(place) }
            .background { if place == .further { MenuAnchorView(anchor: list) } }
          }
        }
        .accessibilityElement(children: .contain)
      }
    }
    .fixedSize()
    .focusable(interactions: .activate)
    .focused($hasKeys)
    .focusEffectDisabled()
    .onKeyPress(keys: [.leftArrow, .rightArrow, .home, .end], phases: [.down, .repeat], action: go)
    .onKeyPress(keys: [.space, .return]) { _ in
      press(place)
      return .handled
    }
    .onChange(of: hasKeys) { reached = nil }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.tools.tools)
  }

  private func isOn(_ place: ToolbarPlace) -> Bool {
    switch place {
    case .yours: yoursIsOpen
    case .further: measure.further.contains(lit)
    default: place == lit
    }
  }

  private func press(_ place: ToolbarPlace) {
    guard place == .further else { return onChoose(place) }
    list.show(measure.further.map { place in .choice(place.menuName, isOn: place == lit) { onChoose(place) } })
  }

  private func go(_ key: KeyPress) -> KeyPress.Result {
    let all = measure.groups.flatMap { $0 }
    let step: Int
    switch key.key {
    case .leftArrow: step = -1
    case .rightArrow: step = 1
    case .home: step = -all.count
    default: step = all.count
    }
    reached = place.next(step, among: all)
    return .handled
  }
}

private struct ToolButton: View {
  let place: ToolbarPlace
  let measure: ToolbarMeasure
  let isOn: Bool
  let hasKeys: Bool
  let action: () -> Void

  var body: some View {
    let button = Button(action: action) { Text(place.name) }
      .buttonStyle(ToolButtonStyle(place: place, measure: measure, isOn: isOn, hasKeys: hasKeys))
      .focusable(false)
      .help(place.help)
      // The sign that opens the list has no words on it.
      .accessibilityLabel(place.name)
    switch place {
    case .tool, .pickPages, .numbers, .watermark, .further: button.accessibilityAddTraits(isOn ? .isSelected : [])
    case .yours:
      // It isn't one of those of which one is chosen.
      button.accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? Words.current.general.on : Words.current.general.off)
    }
  }
}

private struct ToolButtonStyle: ButtonStyle {
  let place: ToolbarPlace
  let measure: ToolbarMeasure
  let isOn: Bool
  let hasKeys: Bool

  func makeBody(configuration: Configuration) -> some View {
    ToolFace(
      label: configuration.label, place: place, measure: measure, isOn: isOn, hasKeys: hasKeys,
      isPressed: configuration.isPressed)
  }
}

private struct ToolFace<Label: View>: View {
  let label: Label
  let place: ToolbarPlace
  let measure: ToolbarMeasure
  let isOn: Bool
  let hasKeys: Bool
  let isPressed: Bool

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.tool)
    let pressed = isPressed || pose.contains(.pressed)
    let hovered = isHovered || pose.contains(.hovered)
    VStack(spacing: measure.icon > 22 ? 6 : 5) {
      Icon(place.icon, size: place == .further ? measure.icon - 3 : measure.icon)
      // Everybody knows that sign from the toolbars of the Mac.
      if place != .further {
        ZStack {
          // The room for the bolder letters is there before it is chosen.
          Text(place.name).font(SystemFont.font(size: measure.fontSize, weight: 600)).hidden().accessibilityHidden(true)
          label.font(SystemFont.font(size: measure.fontSize, weight: isOn ? 600 : 520))
        }
        .lineLimit(1)
        .fixedSize()
      }
    }
    .foregroundStyle((isOn ? Tint.white : hovered ? theme.text : theme.toolText).color)
    .padding(.horizontal, place == .further ? 0 : measure.padding)
    .frame(minWidth: place == .further ? ToolbarMeasure.further : measure.leastTile)
    .frame(height: measure.tileHeight)
    .background {
      if isOn { if place == .yours { open(shape) } else { chosen(shape) } }
      // Only this fades, and only under the pointer.
      shape.fill(theme.wash(Palette.line, isChosen ? 0.07 : 0.09, on: isChosen ? Palette.plate : Palette.bar))
        .opacity(hovered && !pressed ? 1 : 0)
        .animation(.easeOut(duration: Motion.fade), value: hovered)
      // Down at once, and up at once.
      if pressed { shape.fill(theme.wash(Palette.shade, 0.3, on: isChosen ? Palette.plate : Palette.bar)) }
    }
    .focusRing(hasKeys, corner: Corner.tool, on: .green)
    .contentShape(Rectangle())
    .onHover { isHovered = $0 }
  }

  private var isChosen: Bool { isOn && place != .yours }

  /// A part of the window that is open isn't what is in hand, and doesn't look like it.
  private func open(_ shape: RoundedRectangle) -> some View {
    shape.fill(Palette.line.opacity(0.1).color)
      .overlay { shape.strokeBorder(Palette.line.opacity(theme.increasesContrast ? 0.6 : 0.2).color, lineWidth: 1) }
  }

  private func chosen(_ shape: RoundedRectangle) -> some View {
    shape.fill(
      LinearGradient(colors: [Palette.plate.color, Palette.plateFoot.color], startPoint: .top, endPoint: .bottom)
    )
    .overlay { TopLight(corner: Corner.tool).fill(Tint.white.opacity(0.16).color) }
    .overlay {
      if theme.increasesContrast { shape.strokeBorder(Palette.line.opacity(0.6).color, lineWidth: 1) }
    }
    .casting([CastShadow(y: 1, blur: 4, strength: 0.5)], from: shape)
  }
}
