import AppKit
import SwiftUI

/// What somebody chooses for page numbers or a watermark. The pages show it while it is chosen.
public struct LabelChoices: Equatable, Sendable, Codable {
  public enum Kind: String, Sendable, Codable { case numbers, watermark }
  public enum Edge: String, CaseIterable, Sendable, Codable { case top, middle, bottom }
  public enum Side: String, CaseIterable, Sendable, Codable { case left, centre, right, outside, inside }
  public enum Pages: String, CaseIterable, Sendable, Codable { case all, allButFirst, range, odd, even }
  public enum Numerals: String, CaseIterable, Sendable, Codable { case arabic, romanLower, romanUpper, letters }
  public enum Colour: String, CaseIterable, Sendable, Codable { case black, blue, rust }
  /// How much a watermark shows.
  public enum Strength: String, CaseIterable, Sendable, Codable {
    case faint, pale, strong

    public var share: CGFloat {
      switch self {
      case .faint: 0.08
      case .pale: 0.15
      case .strong: 0.3
      }
    }

    public init(_ share: CGFloat) {
      self = Self.allCases.min { abs($0.share - share) < abs($1.share - share) } ?? .pale
    }
  }

  /// Ready-made words with the number.
  public enum Format: CaseIterable, Sendable {
    case plain, page, ofAll, pageOfAll, slash, dashes, romanLower, romanUpper, letters

    public var numerals: Numerals {
      switch self {
      case .romanLower: .romanLower
      case .romanUpper: .romanUpper
      case .letters: .letters
      default: .arabic
      }
    }
  }

  public var kind: Kind
  /// For numbers, `{n}` stands for the number and `{total}` for the last one.
  public var words: String
  public var numerals = Numerals.arabic
  public var edge: Edge
  public var side: Side
  /// From the edge of the paper, in points.
  public var distance: CGFloat = 36
  public var pages = Pages.all
  public var from = 1
  public var to: Int?
  public var countsLeftOut = false
  /// The number of the first page that has one. Nil numbers each by its place.
  public var start: Int?
  /// The PostScript name of a font, or nil for the Mac's own.
  public var font: String?
  /// The font and size are those of the small print of the document.
  public var matchesPage: Bool
  /// Nil makes a watermark as large as the page allows.
  public var size: CGFloat?
  public var colour = Colour.black
  public var isBold: Bool
  public var hasGround = false
  public var isAcross = true
  public var strength = Strength.pale

  public init(_ kind: Kind) {
    self.kind = kind
    switch kind {
    case .numbers:
      (words, edge, side, matchesPage, size, isBold) = ("{n}", .bottom, .centre, true, 10, false)
    case .watermark:
      (words, edge, side, matchesPage, size, isBold) = (
        Words.current.labels.usualWord, .middle, .centre, false, nil, true
      )
    }
  }

  /// The ready-made words these are, if any.
  public var format: Format? {
    Format.allCases.first { $0.numerals == numerals && Words.current.labels.pattern($0) == words }
  }

  public mutating func choose(_ format: Format) {
    words = Words.current.labels.pattern(format)
    numerals = format.numerals
  }

  public var saysSomething: Bool { words.contains { !$0.isWhitespace } }
}

/// Page numbers or a watermark on the margin, in the place of the notes, while somebody chooses how they look. The
/// pages show it all the while, and nothing is put on them before the button at the foot is pressed.
public struct LabelsPanel: View {
  @Binding private var choices: LabelChoices
  @Binding private var typed: LabelChoices
  private let count: Int
  private let hasLeftOut: Bool
  private let isChange: Bool
  private let onAdd: () -> Void
  private let onRemove: () -> Void
  private let onCancel: () -> Void
  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth

  /// - Parameters:
  ///   - typed: The same, for what is typed into its fields. The pages may show that once typing pauses.
  ///   - count: How many pages it will be on.
  ///   - hasLeftOut: Some pages are left out, and they may count or not.
  ///   - isChange: They are on the pages already, and can be removed.
  public init(
    choices: Binding<LabelChoices>, typed: Binding<LabelChoices>? = nil, count: Int, hasLeftOut: Bool = false,
    isChange: Bool = false, onAdd: @escaping () -> Void, onRemove: @escaping () -> Void,
    onCancel: @escaping () -> Void
  ) {
    _choices = choices
    _typed = typed ?? choices
    self.count = count
    self.hasLeftOut = hasLeftOut
    self.isChange = isChange
    self.onAdd = onAdd
    self.onRemove = onRemove
    self.onCancel = onCancel
  }

  private var isNumbers: Bool { choices.kind == .numbers }
  private var canAdd: Bool { choices.saysSomething && count > 0 }

  public var body: some View {
    let words = Words.current.labels
    VStack(alignment: .leading, spacing: 0) {
      MarginTitle(title: isNumbers ? words.numbers : words.watermark, detail: words.detail)
        .padding(.leading, Measure.noteLeading)
        .padding(.trailing, Measure.noteTrailing)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
      ScrollView(.vertical) {
        VStack(alignment: .leading, spacing: 0) {
          if isNumbers { what } else { watermarkWords }
          Group {
            Divide()
            place
            Divide()
            pages
            Divide()
            look
          }
        }
        .padding(.leading, Measure.noteLeading)
        .padding(.trailing, Measure.noteTrailing)
        .padding(.top, 10)
      }
      .contentMargins(.bottom, 14, for: .scrollContent)
      .scrollIndicators(.never)
      .mask {
        VStack(spacing: 0) {
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
          Color.black
          LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
        }
      }
      .padding(.top, 4)
      VStack(spacing: 8) {
        MarginButton(
          isChange ? words.change(count) : words.add(count), kind: .deep, size: .large, fillsWidth: true,
          casts: CastShadow.next, action: onAdd
        )
        .disabled(!canAdd)
        MarginButton(Words.current.margin.cancel, kind: .outlineOnMargin, fillsWidth: true, action: onCancel)
        if isChange {
          Button(isNumbers ? words.removeNumbers : words.removeWatermark, action: onRemove)
            .buttonStyle(MarginLinkStyle(padding: 8))
            .padding(.top, 2)
        }
      }
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Measure.noteTrailing + 2)
      .padding(.top, 12)
      .padding(.bottom, 20)
    }
    .frame(width: marginWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    .clipShape(.roundedAtRight(Corner.margin))
    .onExitCommand(perform: onCancel)
    .environment(\.cancelsLabels, CancelAction(onCancel))
    .accessibilityElement(children: .contain)
    .accessibilityLabel(isNumbers ? words.numbers : words.watermark)
  }

  // MARK: Parts

  /// The number and the words round it.
  @ViewBuilder private var what: some View {
    let words = Words.current.labels
    Row(words.format) {
      Choice(name: words.format, title: choices.format.map { words.formats($0, count) } ?? words.own) {
        LabelChoices.Format.allCases.map { format in
          .choice(words.formats(format, count), isOn: choices.format == format) { choices.choose(format) }
        }
      }
    }
    Row(words.wordsName) {
      Field(name: words.wordsName, text: $typed.words, onSubmit: add)
    }
    Text(words.wordsHint)
      .font(.system(size: 11.5 * theme.textScale))
      .foregroundStyle(theme.margin.soft.color)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, rowLabel)
      .padding(.top, 4)
  }

  @ViewBuilder private var watermarkWords: some View {
    let words = Words.current.labels
    Row(words.wordsName) {
      Field(name: words.wordsName, text: $typed.words, onSubmit: add)
    }
    Row(words.angle) {
      Choice(name: words.angle, title: choices.isAcross ? words.across : words.straight) {
        [
          .choice(words.across, isOn: choices.isAcross) { choices.isAcross = true },
          .choice(words.straight, isOn: !choices.isAcross) { choices.isAcross = false },
        ]
      }
    }
    Row(words.strength) {
      Choice(name: words.strength, title: words.strengths(choices.strength)) {
        LabelChoices.Strength.allCases.map { strength in
          .choice(words.strengths(strength), isOn: choices.strength == strength) { choices.strength = strength }
        }
      }
    }
  }

  @ViewBuilder private var place: some View {
    let words = Words.current.labels
    let edges = LabelChoices.Edge.allCases.filter { !isNumbers || $0 != .middle }
    Row(words.place) {
      HStack(spacing: 6) {
        Choice(name: words.place, title: words.edges(choices.edge)) {
          edges.map { edge in .choice(words.edges(edge), isOn: choices.edge == edge) { choices.edge = edge } }
        }
        Choice(name: words.side, title: words.sides(choices.side)) {
          LabelChoices.Side.allCases.map { side in
            .choice(words.sides(side), isOn: choices.side == side) { choices.side = side }
          }
        }
      }
    }
    if choices.edge != .middle || choices.side != .centre {
      Row(words.distance) {
        DistanceField(distance: $choices.distance)
      }
    }
  }

  @ViewBuilder private var pages: some View {
    let words = Words.current.labels
    Row(words.pages) {
      Choice(name: words.pages, title: words.pageKinds(choices.pages)) {
        LabelChoices.Pages.allCases.map { kind in
          .choice(words.pageKinds(kind), isOn: choices.pages == kind) { choices.pages = kind }
        }
      }
    }
    if choices.pages == .range {
      Row(words.from) {
        HStack(spacing: 6) {
          NumberField(name: words.from, number: $typed.from)
          Text(words.to).font(theme.font(.body)).foregroundStyle(theme.margin.soft.color)
          NumberField(name: words.toName, number: $typed.to, hint: words.end)
        }
      }
    }
    if isNumbers {
      Row(words.start) {
        NumberField(name: words.start, number: $typed.start, hint: words.automatic)
      }
    }
    if hasLeftOut {
      Check(title: words.countLeftOut, isOn: $choices.countsLeftOut)
    }
  }

  @ViewBuilder private var look: some View {
    let words = Words.current.labels
    Row(words.font) {
      Choice(name: words.font, title: fontTitle) {
        [
          .choice(words.matchPage, isOn: choices.matchesPage) { choices.matchesPage = true },
          .choice(words.macFont, isOn: !choices.matchesPage && choices.font == nil) {
            (choices.matchesPage, choices.font) = (false, nil)
          },
          .divider,
        ]
          + Fonts.common.map { font in
            .choice(font.name, isOn: !choices.matchesPage && choices.font == font.postScript) {
              (choices.matchesPage, choices.font) = (false, font.postScript)
            }
          }
      }
    }
    Row(words.size) {
      Choice(name: words.size, title: choices.size.map(words.points) ?? words.fits) {
        let sizes: [CGFloat?] = isNumbers ? [8, 9, 10, 11, 12, 14, 16, 18, 24] : [nil, 36, 48, 60, 72, 96, 120, 144]
        return sizes.map { size in
          .choice(size.map(words.points) ?? words.fits, isOn: choices.size == size) {
            choices.size = size
            choices.matchesPage = false
          }
        }
      }
    }
    Row(words.colour) {
      HStack(spacing: 4) {
        ForEach(LabelChoices.Colour.allCases, id: \.self) { colour in
          ColourButton(colour: colour, isOn: choices.colour == colour) { choices.colour = colour }
        }
        Spacer(minLength: 0)
      }
    }
    Check(title: words.bold, isOn: $choices.isBold)
    if isNumbers {
      Check(title: words.ground, isOn: $choices.hasGround)
    }
  }

  private var fontTitle: String {
    let words = Words.current.labels
    if choices.matchesPage { return words.matchPage }
    guard let font = choices.font else { return words.macFont }
    return Fonts.common.first { $0.postScript == font }?.name ?? NSFont(name: font, size: 12)?.displayName ?? font
  }

  private func add() { if canAdd { onAdd() } }
}

// MARK: - Pieces

/// Where what is chosen begins, beside its name.
private let rowLabel: CGFloat = 86

/// A name at the left and what it is at the right.
private struct Row<Content: View>: View {
  let name: String
  @ViewBuilder let content: Content
  @Themed private var theme

  init(_ name: String, @ViewBuilder content: () -> Content) {
    self.name = name
    self.content = content()
  }

  var body: some View {
    HStack(spacing: 0) {
      Text(name)
        .font(.system(size: 12.5 * theme.textScale))
        .foregroundStyle(theme.margin.soft.color)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: rowLabel, alignment: .leading)
        .accessibilityHidden(true)
      content.frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(minHeight: theme.line(34))
  }
}

private struct Divide: View {
  @Themed private var theme

  var body: some View {
    theme.margin.hairline.color.frame(height: 1).padding(.vertical, 8).accessibilityHidden(true)
  }
}

/// Shows what is chosen, and opens the list of all.
private struct Choice: View {
  let name: String
  let title: String
  let items: () -> [MenuAnchor.Item]
  @State private var menu = MenuAnchor()
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    Button {
      menu.show(items())
    } label: {
      HStack(spacing: 6) {
        Text(title)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.text.color)
          .lineLimit(1)
        Image(systemName: "chevron.up.chevron.down")
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(theme.margin.soft.color)
      }
      .padding(.horizontal, 9)
      .frame(height: theme.grown(28))
      .background {
        RoundedRectangle.rounded(Corner.small)
          .fill(theme.wash(theme.margin.hovered, on: Palette.margin))
          .opacity(isHovered ? 1 : 0)
        RoundedRectangle.rounded(Corner.small)
          .strokeBorder(theme.margin.outline.color, lineWidth: 1)
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(MarginPlainStyle(corner: Corner.small))
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .background { MenuAnchorView(anchor: menu) }
    .accessibilityLabel(name)
    .accessibilityValue(title)
  }
}

/// Words that can be typed.
private struct Field: View {
  let name: String
  @Binding var text: String
  var hint = ""
  let onSubmit: () -> Void
  @Themed private var theme
  @FocusState private var isFocused: Bool
  @Environment(\.cancelsLabels) private var cancel

  var body: some View {
    TextField(name, text: $text, prompt: Text(hint).foregroundStyle(theme.margin.hint.color))
      .textFieldStyle(.plain)
      .font(theme.font(.body))
      .foregroundStyle(theme.margin.text.color)
      .tint(Palette.find.color)
      .focused($isFocused)
      .onExitCommand { cancel.run() }
      .onSubmit(onSubmit)
      .padding(.horizontal, 8)
      .frame(height: theme.grown(28))
      .background { FieldGround(isFocused: isFocused) }
  }
}

private struct FieldGround: View {
  let isFocused: Bool
  @Themed private var theme

  var body: some View {
    RoundedRectangle.rounded(Corner.small).fill(Palette.paper.opacity(0.55).color)
      .overlay {
        RoundedRectangle.rounded(Corner.small)
          .strokeBorder((isFocused ? Palette.find : theme.margin.outline).color, lineWidth: isFocused ? 1.5 : 1)
      }
  }
}

/// A whole number, or nothing.
private struct NumberField: View {
  let name: String
  @Binding var number: Int?
  var hint = ""
  @State private var text = ""
  @Themed private var theme
  @FocusState private var isFocused: Bool
  @Environment(\.cancelsLabels) private var cancel

  var body: some View {
    TextField(name, text: $text, prompt: Text(hint).foregroundStyle(theme.margin.hint.color))
      .textFieldStyle(.plain)
      .font(theme.font(.body).monospacedDigit())
      .foregroundStyle(theme.margin.text.color)
      .tint(Palette.find.color)
      .focused($isFocused)
      .onExitCommand { cancel.run() }
      .padding(.horizontal, 8)
      .frame(width: 64, height: theme.grown(28))
      .background { FieldGround(isFocused: isFocused) }
      .onAppear { text = number.map(String.init) ?? "" }
      .onChange(of: number) { _, new in
        if Int(text.trimmingCharacters(in: .whitespaces)) != new { text = new.map(String.init) ?? "" }
      }
      .onChange(of: text) { _, new in
        let value = Int(new.trimmingCharacters(in: .whitespaces))
        if value != number, value != nil || new.trimmingCharacters(in: .whitespaces).isEmpty { number = value }
      }
      .onSubmit { text = number.map(String.init) ?? "" }
  }
}

extension NumberField {
  init(name: String, number: Binding<Int>) {
    self.init(
      name: name,
      number: Binding<Int?> {
        number.wrappedValue
      } set: {
        number.wrappedValue = $0 ?? 1
      })
  }
}

/// How far from the edge, in millimetres or inches as the Mac measures, with a field and small steps.
private struct DistanceField: View {
  @Binding var distance: CGFloat
  @State private var text = ""
  @Themed private var theme
  @FocusState private var isFocused: Bool
  @Environment(\.cancelsLabels) private var cancel

  private static var isMetric: Bool { Locale.current.measurementSystem == .metric }
  /// Points in one of the units.
  private static var unit: CGFloat { isMetric ? 72 / 25.4 : 72 }
  private static var step: CGFloat { isMetric ? 1 : 0.05 }
  private static let most: CGFloat = 720

  var body: some View {
    let words = Words.current.labels
    HStack(spacing: 6) {
      HStack(spacing: 4) {
        TextField(words.distance, text: $text)
          .textFieldStyle(.plain)
          .font(theme.font(.body).monospacedDigit())
          .foregroundStyle(theme.margin.text.color)
          .tint(Palette.find.color)
          .focused($isFocused)
          .onExitCommand { cancel.run() }
          .multilineTextAlignment(.trailing)
          .onSubmit { show() }
        Text(Self.isMetric ? words.millimetres : words.inches)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.soft.color)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 8)
      .frame(width: 92, height: theme.grown(28))
      .background { FieldGround(isFocused: isFocused) }
      Stepper(
        words.distance,
        onIncrement: { change(by: Self.step) },
        onDecrement: { change(by: -Self.step) }
      )
      .labelsHidden()
      .controlSize(.small)
    }
    .onAppear { show() }
    .onChange(of: distance) { _, _ in if !isFocused { show() } }
    .onChange(of: isFocused) { _, isHere in if !isHere { show() } }
    .onChange(of: text) { _, new in
      let value = Double(new.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
      guard let value, value.isFinite else { return }
      let points = min(max(CGFloat(value) * Self.unit, 0), Self.most)
      if abs(points - distance) > 0.01 { distance = points }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.distance)
  }

  private func change(by steps: CGFloat) {
    let value = ((distance / Self.unit / Self.step).rounded() * Self.step + steps) * Self.unit
    distance = min(max(value, 0), Self.most)
    show()
  }

  private func show() {
    let value = distance / Self.unit
    text = Self.isMetric ? String(format: "%.1f", value) : String(format: "%.2f", value)
  }
}

/// A box that is ticked or not, with what it means.
private struct Check: View {
  let title: String
  @Binding var isOn: Bool
  @Themed private var theme

  var body: some View {
    Button {
      isOn.toggle()
    } label: {
      HStack(spacing: 10) {
        MarginBox(isOn: isOn)
        Text(title)
          .font(theme.font(.body))
          .foregroundStyle(theme.margin.text.color)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(.leading, rowLabel)
      .frame(minHeight: theme.line(30))
      .contentShape(Rectangle())
    }
    .buttonStyle(MarginPlainStyle(corner: Corner.small))
    .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
  }
}

/// One of the three colours of the toolbar.
private struct ColourButton: View {
  let colour: LabelChoices.Colour
  let isOn: Bool
  let action: () -> Void
  @Themed private var theme
  @State private var isHovered = false

  private var swatch: Swatch {
    switch colour {
    case .black: .black
    case .blue: .blue
    case .rust: .rust
    }
  }

  var body: some View {
    Button(action: action) {
      Circle()
        .fill(swatch.tint.color)
        .frame(width: 18, height: 18)
        .overlay {
          Circle()
            .inset(by: -3.5)
            .strokeBorder(theme.margin.text.color, lineWidth: 1.5)
            .opacity(isOn ? 1 : isHovered ? 0.3 : 0)
        }
        .frame(width: 30, height: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(MarginPlainStyle(corner: 15))
    .onHover { isHovered = $0 }
    .animation(theme.animation(.hover), value: isHovered)
    .help(swatch.name)
    .accessibilityLabel(swatch.name)
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

/// Fonts that most Macs have, for words that aren't like the page.
enum Fonts {
  struct Font: Sendable {
    let name: String
    let postScript: String
  }

  static let common: [Font] = [
    "Helvetica Neue", "Helvetica", "Avenir Next", "Gill Sans", "Futura", "Optima", "Times New Roman", "Georgia",
    "Palatino", "Baskerville", "Menlo", "Courier New",
  ].compactMap { family in
    guard let font = NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: 12) else { return nil }
    return Font(name: family, postScript: font.fontName)
  }
}

/// Escape in a field of the panel is Cancel, as everywhere else in it.
struct CancelAction: @unchecked Sendable {
  private let action: () -> Void
  init(_ action: @escaping () -> Void) { self.action = action }
  func run() { action() }
}

extension EnvironmentValues {
  @Entry var cancelsLabels = CancelAction {}
}
