import SwiftUI

/// What was found to be private, on the margin in the place of the notes, for as long as somebody looks at it. Nothing is
/// covered before the button at its foot is pressed, which comes after the reading.
public struct PrivateList: View {
  /// One kind, with the places it was found at.
  public struct Kind: Identifiable, Equatable, Sendable {
    public var kind: PrivateKind
    /// How many black areas they would make.
    public var count: Int
    public var isOn: Bool
    public var places: [Place]

    public var id: PrivateKind { kind }

    public init(_ kind: PrivateKind, count: Int, isOn: Bool, places: [Place]) {
      self.kind = kind
      self.count = count
      self.isOn = isOn
      self.places = places
    }
  }

  public struct Place: Identifiable, Equatable, Sendable {
    public let id: Int
    public var words: String
    /// Counted from 1.
    public var page: Int
    /// Whether it will be blacked out.
    public var isCovered: Bool

    public init(id: Int, words: String, page: Int, isCovered: Bool) {
      self.id = id
      self.words = words
      self.page = page
      self.isCovered = isCovered
    }
  }

  /// A line that the keys can be at.
  enum Line: Hashable {
    case kind(PrivateKind)
    case place(Int)
  }

  private let kinds: [Kind]
  private let covered: Int
  private let progress: Double?
  private let soFar: [PrivateKind: Int]?
  private let current: Place.ID?
  private let onKind: (PrivateKind) -> Void
  private let onPlace: (Place.ID) -> Void
  private let onShow: (Place.ID) -> Void
  private let onHide: () -> Void
  private let onCancel: () -> Void

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
  @FocusState private var isFocused: Bool
  /// Where the keys are, while they are here.
  @State private var line: Line?

  /// - Parameters:
  ///   - covered: How many areas will be blacked out.
  ///   - progress: How much was looked through so far, or nil when that is done.
  ///   - soFar: How many of each kind were found while it still looks. Nil until it has taken long enough to say so.
  ///   - current: The place that has the frame on its page.
  ///   - onPlace: Leaves a place as it is, or takes it again.
  ///   - onShow: Brings a place into view.
  public init(
    kinds: [Kind], covered: Int, progress: Double?, soFar: [PrivateKind: Int]? = nil, current: Place.ID? = nil,
    onKind: @escaping (PrivateKind) -> Void, onPlace: @escaping (Place.ID) -> Void,
    onShow: @escaping (Place.ID) -> Void, onHide: @escaping () -> Void, onCancel: @escaping () -> Void
  ) {
    self.kinds = kinds
    self.covered = covered
    self.progress = progress
    self.soFar = soFar
    self.current = current
    self.onKind = onKind
    self.onPlace = onPlace
    self.onShow = onShow
    self.onHide = onHide
    self.onCancel = onCancel
  }

  public var body: some View {
    let words = Words.current.hiding
    VStack(alignment: .leading, spacing: 0) {
      MarginTitle(title: words.question, detail: progress == nil ? words.questionDetail : words.looking)
        .padding(.leading, Measure.noteLeading)
        .padding(.trailing, Measure.noteTrailing)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
      if let progress {
        counts
          .overlay(alignment: .top) {
            MarginProgress(part: progress, name: words.looking)
              .padding(.leading, Measure.noteLeading)
              .padding(.trailing, Measure.noteTrailing + 2)
              .padding(.top, 8)
          }
        Spacer(minLength: 0)
      } else {
        list
      }
      VStack(spacing: 8) {
        if progress == nil {
          MarginButton(words.hide(covered), kind: .deep, size: .large, fillsWidth: true, casts: CastShadow.next) {
            onHide()
          }
          .disabled(covered == 0)
        }
        MarginButton(Words.current.margin.cancel, kind: .outlineOnMargin, fillsWidth: true, action: onCancel)
      }
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Measure.noteTrailing + 2)
      .padding(.top, 12)
      .padding(.bottom, 20)
    }
    .frame(width: marginWidth)
    .frame(maxHeight: .infinity, alignment: .top)
    .clipShape(.roundedAtRight(Corner.margin))
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.title)
  }

  // MARK: While it looks

  /// Every kind has its line from the beginning, where the list will have the first of them. So the numbers grow, and
  /// nothing moves.
  private var counts: some View {
    VStack(alignment: .leading, spacing: 0) {
      ForEach(PrivateKind.allCases, id: \.self) { kind in
        let count = soFar?[kind] ?? 0
        Text(PrivateList.title(kind, count))
          .font(SystemFont.font(size: 12.5 * theme.textScale, weight: 600).monospacedDigit())
          .foregroundStyle((count > 0 ? theme.margin.text : theme.margin.soft).color)
          .padding(.leading, Measure.noteLeading)
          .frame(height: theme.line(36))
          .padding(.top, 6)
      }
    }
    .padding(.top, 4)
    .frame(maxWidth: .infinity, alignment: .leading)
    .opacity(soFar == nil ? 0 : 1)
    .animation(theme.animation(.hover), value: soFar == nil)
    .accessibilityHidden(soFar == nil)
  }

  /// *Names, 12*, and only *Names* as long as there are none.
  fileprivate static func title(_ kind: PrivateKind, _ count: Int) -> String {
    let name = Words.current.hiding.kinds(kind)
    return count > 0 ? "\(name), \(count)" : name
  }

  // MARK: The list

  private var list: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical) {
        // There can be hundreds, and only those that can be seen are made.
        LazyVStack(alignment: .leading, spacing: 0) {
          ForEach(kinds) { kind in
            KindLine(kind: kind, hasFocus: isAt(.kind(kind.kind))) { onKind(kind.kind) }
              .id(Line.kind(kind.kind))
            if kind.isOn {
              ForEach(kind.places) { place in
                PlaceLine(
                  place: place, kind: kind.kind, isCurrent: place.id == current, hasFocus: isAt(.place(place.id)),
                  onToggle: { onPlace(place.id) }, onShow: { onShow(place.id) }
                )
                .equatable()
                .id(Line.place(place.id))
              }
            }
          }
        }
      }
      // A line that is gone to comes to rest above the soft edge.
      .contentMargins(.bottom, 14, for: .scrollContent)
      // A bar would push the switches aside on a Mac with a mouse. That it goes on is seen at the soft edge.
      .scrollIndicators(.never)
      .mask {
        VStack(spacing: 0) {
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
          Color.black
          LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
        }
      }
      .padding(.top, 4)
      // One stop for the keyboard, however many lines there are. The arrows go from line to line.
      .focusable()
      .focused($isFocused)
      .focusEffectDisabled()
      .onKeyPress(keys: [.upArrow, .downArrow, .home, .end], phases: [.down, .repeat]) { press in
        go(press.key, proxy)
        return .handled
      }
      .onKeyPress(.space) { toggle() }
      .onKeyPress(.return) {
        guard covered > 0 else { return .ignored }
        onHide()
        return .handled
      }
      .onChange(of: isFocused) { _, isHere in
        if isHere, line == nil { line = current.map(Line.place) ?? lines.first }
      }
      // Whoever goes round on the paper sees it here as well.
      .onChange(of: current) { _, place in if let place { proxy.scrollTo(Line.place(place)) } }
    }
  }

  private var lines: [Line] {
    kinds.flatMap { kind in [.kind(kind.kind)] + (kind.isOn ? kind.places.map { .place($0.id) } : []) }
  }

  private func isAt(_ line: Line) -> Bool { isFocused && self.line == line }

  private func go(_ key: KeyEquivalent, _ proxy: ScrollViewProxy) {
    let lines = lines
    guard !lines.isEmpty else { return }
    let here = (line ?? current.map(Line.place)).flatMap { lines.firstIndex(of: $0) } ?? 0
    let next =
      switch key {
      case .home: 0
      case .end: lines.count - 1
      case .upArrow: max(here - 1, 0)
      default: min(here + 1, lines.count - 1)
      }
    line = lines[next]
    proxy.scrollTo(lines[next])
    if case .place(let id) = lines[next] { onShow(id) }
  }

  private func toggle() -> KeyPress.Result {
    switch line {
    case .kind(let kind): onKind(kind)
    case .place(let id): onPlace(id)
    case nil: return .ignored
    }
    return .handled
  }
}

/// One kind, how often it was found, and the switch that decides about all of it.
private struct KindLine: View {
  let kind: PrivateList.Kind
  let hasFocus: Bool
  let onToggle: () -> Void
  @Themed private var theme

  var body: some View {
    let title = PrivateList.title(kind.kind, kind.count)
    Button(action: onToggle) {
      HStack(spacing: 8) {
        Text(title)
          .font(SystemFont.font(size: 12.5 * theme.textScale, weight: 600).monospacedDigit())
          .foregroundStyle((kind.isOn ? theme.margin.text : theme.margin.soft).color)
        Spacer(minLength: 0)
        MarginSwitch(isOn: kind.isOn)
      }
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, Measure.noteTrailing + 2)
      .frame(height: theme.line(36))
      .contentShape(Rectangle())
    }
    .buttonStyle(PrivateLineStyle(hasFocus: hasFocus))
    .focusable(false)
    .padding(.top, 6)
    .accessibilityRepresentation {
      Toggle(
        title,
        isOn: Binding {
          kind.isOn
        } set: { _ in
          onToggle()
        })
    }
  }
}

/// A place, with the box that decides about it. A press on its words shows where it is.
private struct PlaceLine: View, Equatable {
  let place: PrivateList.Place
  let kind: PrivateKind
  let isCurrent: Bool
  let hasFocus: Bool
  let onToggle: () -> Void
  let onShow: () -> Void
  @Themed private var theme

  /// The closures only carry its number.
  nonisolated static func == (a: PlaceLine, b: PlaceLine) -> Bool {
    MainActor.assumeIsolated { a.place == b.place && a.isCurrent == b.isCurrent && a.hasFocus == b.hasFocus }
  }

  var body: some View {
    let words = Words.current.hiding
    Button(action: onShow) {
      HStack(spacing: 8) {
        Text(place.words)
          .font(theme.font(.body))
          .foregroundStyle((place.isCovered || isCurrent ? theme.margin.text : theme.margin.soft).color)
          .lineLimit(1)
          .truncationMode(.middle)
        Spacer(minLength: 0)
      }
      .padding(.leading, Measure.noteLeading + Self.box)
      .padding(.trailing, Measure.noteTrailing)
      .frame(height: theme.line(30))
      .contentShape(Rectangle())
    }
    .buttonStyle(PrivateLineStyle(isCurrent: isCurrent, hasFocus: hasFocus))
    .focusable(false)
    .help(place.words.count > 24 ? place.words : "")
    .accessibilityLabel(words.show(place.words, place.page))
    .overlay(alignment: .leading) {
      Button(action: onToggle) {
        MarginBox(isOn: place.isCovered)
          .padding(.leading, Measure.noteLeading)
          // All the room in front of the words answers.
          .frame(width: Measure.noteLeading + Self.box, height: theme.line(30), alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .focusable(false)
      .accessibilityRepresentation {
        Toggle(
          [words.kind(kind), place.words].joined(separator: ", "),
          isOn: Binding {
            place.isCovered
          } set: { _ in
            onToggle()
          }
        )
        .accessibilityHint(place.isCovered ? words.goes : words.stays)
      }
      .accessibilitySortPriority(1)
    }
    .accessibilityElement(children: .contain)
  }

  /// From the edge of the words over the list to those beside a box.
  private static let box: CGFloat = 28
}

/// Lit under the pointer, dark again while it is pressed, and with the ring of the keyboard inside, because it reaches
/// from one edge of the margin to the other.
private struct PrivateLineStyle: ButtonStyle {
  var isCurrent = false
  let hasFocus: Bool

  func makeBody(configuration: Configuration) -> some View {
    PrivateLineFace(
      label: configuration.label, isPressed: configuration.isPressed, isCurrent: isCurrent, hasFocus: hasFocus)
  }
}

private struct PrivateLineFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  let isCurrent: Bool
  let hasFocus: Bool
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.small)
    label
      .background {
        ZStack {
          shape.fill(theme.wash(theme.margin.hovered, on: Palette.margin)).opacity(isHovered && !isPressed ? 1 : 0)
          shape.fill(theme.wash(theme.margin.chosen, on: Palette.margin)).opacity(isCurrent ? 1 : 0)
          shape.strokeBorder(Ground.warm.focus.color, lineWidth: Measure.focusWidth).opacity(hasFocus ? 1 : 0)
        }
        .padding(.leading, MarginLine.leading)
        .padding(.trailing, MarginLine.trailing)
      }
      .onHover { isHovered = $0 }
      .animation(theme.animation(.hover), value: isHovered)
  }
}

/// A box that is ticked or not.
struct MarginBox: View {
  let isOn: Bool
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(4.5)
    ZStack {
      shape.fill((isOn ? Palette.ink : Palette.paper.opacity(0.5)).color)
      shape.strokeBorder(theme.margin.box.color, lineWidth: 1.5).opacity(isOn ? 0 : 1)
      if isOn { Icon(.done, size: 12, weight: 2.4).foregroundStyle(Palette.cream.color) }
    }
    .frame(width: 17, height: 17)
  }
}

private struct MarginSwitch: View {
  let isOn: Bool
  @Themed private var theme

  var body: some View {
    Capsule()
      .fill((isOn ? Palette.find : theme.margin.off).color)
      .frame(width: 34, height: 20)
      .overlay(alignment: isOn ? .trailing : .leading) {
        Circle().fill(Tint.white.color)
          .shadow(color: Palette.shade.opacity(0.3).color, radius: 1, y: 1)
          .padding(2)
      }
      .animation(theme.animation(.hover), value: isOn)
  }
}
