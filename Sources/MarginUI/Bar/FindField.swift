import SwiftUI

/// What is being looked for, and what came of it.
public struct FindState: Equatable, Sendable {
  public enum Result: Equatable, Sendable {
    /// Nothing typed yet.
    case idle
    case looking
    case nothing
    case found(current: Int, total: Int)
  }

  public var isOpen: Bool
  public var text: String
  public var result: Result
  /// How much is read, from 0 to 1, while pages have to be read from their pictures.
  public var progress: Double?
  /// The search stopped at its most, and there is more than was found.
  public var hasMore = false

  public init(isOpen: Bool = false, text: String = "", result: Result = .idle) {
    self.isOpen = isOpen
    self.text = text
    self.result = result
  }
}

public enum FindStep: Sendable {
  case next, previous
}

/// The find field while something is looked for. It takes the place of `FindPlace`.
public struct FindField: View {
  public static let width: CGFloat = 300

  @Binding private var find: FindState
  private let press: DoublePress
  private let isShort: Bool
  private let onStep: (FindStep) -> Void

  @Themed private var theme
  @FocusState private var isFocused: Bool
  @Environment(\.controlPose) private var pose

  /// What a press on the cross and on the button that opens this is called. They lie in the same place, so a double
  /// click on one never does the opposite with its second half.
  static let press = "find"

  /// - Parameter isShort: There is no room for more than one word in it while it is empty.
  public init(
    find: Binding<FindState>, press: DoublePress = DoublePress(), isShort: Bool = false,
    onStep: @escaping (FindStep) -> Void
  ) {
    _find = find
    self.press = press
    self.isShort = isShort
    self.onStep = onStep
  }

  public var body: some View {
    let words = Words.current.bar
    let shape = RoundedRectangle.rounded(Corner.large)
    HStack(spacing: 0) {
      Icon(.find, size: 16)
        .foregroundStyle(theme.faint.color)
        .padding(.leading, 9)
        .padding(.trailing, 7)
      TextField(
        words.findInDocument, text: $find.text,
        prompt: Text(isShort ? words.find : words.findInDocument).foregroundStyle(theme.faint.color)
      )
      .textFieldStyle(.plain)
      .font(theme.font(.body))
      .foregroundStyle(theme.text.color)
      .tint(Palette.sage.color)
      .focused($isFocused)
      .accessibilityLabel(words.findInDocument)
      .onSubmit { step(.next) }
      .onKeyPress(.return, phases: .down) { press in
        guard press.modifiers.contains(.shift) else { return .ignored }
        step(.previous)
        return .handled
      }
      .onKeyPress(.downArrow) { stepped(.next) }
      .onKeyPress(.upArrow) { stepped(.previous) }
      count
        .padding(.leading, 8)
        .padding(.trailing, 4)
      arrow(.previous, name: words.previous, key: "⇧⌘G", step: .previous)
      arrow(.next, name: words.next, key: "⌘G", step: .next)
      QuietButton(name: words.closeFind, size: CGSize(width: 26, height: 26), corner: 5) {
        if !press.isSecond(on: Self.press) { close() }
      } label: {
        Icon(.close, size: 14).foregroundStyle(theme.soft.color)
      }
      .padding(.trailing, 3)
    }
    .frame(minWidth: 210, maxWidth: Self.width)
    .frame(height: theme.grown(32))
    .fieldGround(theme)
    .overlay(alignment: .bottomLeading) {
      if let progress = find.progress {
        Palette.sage.color
          .frame(height: 2)
          .scaleEffect(x: max(progress, 0.02), anchor: .leading)
          .animation(theme.animation(.slip), value: progress)
          .transition(.opacity)
          .accessibilityHidden(true)
      }
    }
    .clipShape(shape)
    .focusRing(isFocused || pose.contains(.focused), corner: Corner.large, on: .green)
    .onExitCommand(perform: close)
    .onAppear { isFocused = true }
    // The word it was opened with makes way for the next one that is typed.
    .background { SelectsWhatIsThere(hasFocus: isFocused) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.find)
  }

  @ViewBuilder private var count: some View {
    let words = Words.current.bar
    let text: String? =
      switch find.result {
      case .idle: nil
      case .looking: words.looking
      case .nothing: words.nothingFound
      case .found(let current, let total):
        find.hasMore
          ? words.countMore(current, total)
          : find.progress == nil ? words.count(current, total) : words.countSoFar(current, total)
      }
    if let text {
      Text(text)
        .font(theme.font(.second).monospacedDigit())
        .foregroundStyle(theme.soft.color)
        .fixedSize()
        .accessibilityAddTraits(.updatesFrequently)
    }
  }

  private func arrow(_ art: IconArt, name: String, key: String, step: FindStep) -> some View {
    QuietButton(
      name: name, help: Words.current.general.withKey(name, key), size: CGSize(width: 26, height: 26), corner: 5
    ) {
      self.step(step)
    } label: {
      Icon(art, size: 16).foregroundStyle(theme.soft.color)
    }
    .disabled(!canStep)
  }

  private var canStep: Bool {
    if case .found(_, let total) = find.result { return total > 0 }
    return false
  }

  private func step(_ step: FindStep) {
    if canStep { onStep(step) }
  }

  private func stepped(_ step: FindStep) -> KeyPress.Result {
    guard canStep else { return .ignored }
    onStep(step)
    return .handled
  }

  private func close() {
    find.isOpen = false
  }
}

/// The same field before anybody uses it. A press on it, or Command-F, makes it the real one.
struct FindPlace: View {
  let width: CGFloat
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.bar
    Button(action: action) {
      HStack(spacing: 7) {
        Icon(.find, size: 16).foregroundStyle(theme.faint.color)
        Text(words.find).font(theme.font(.body)).foregroundStyle(theme.soft.color)
        Spacer(minLength: 0)
      }
      .padding(.leading, 9)
      .frame(width: width, height: theme.grown(32))
      .contentShape(Rectangle())
    }
    .buttonStyle(FindPlaceStyle())
    .focusEffectDisabled()
    .help(Words.current.general.withKey(words.findInDocument, "⌘F"))
    .accessibilityLabel(words.find)
    .accessibilityHint(words.findInDocument)
  }
}

private struct FindPlaceStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Face(label: configuration.label) }

  private struct Face<Label: View>: View {
    let label: Label
    @Themed private var theme
    @Environment(\.isFocused) private var isFocused
    @Environment(\.controlPose) private var pose

    var body: some View {
      label.fieldGround(theme)
        .focusRing(isFocused || pose.contains(.focused), corner: Corner.large, on: .green)
    }
  }
}

extension View {
  /// What can be typed in lies a little deeper than the bar.
  func fieldGround(_ theme: Theme) -> some View {
    let shape = RoundedRectangle.rounded(Corner.large)
    return background {
      shape.fill(Palette.shade.opacity(theme.reducesTransparency ? 1 : 0.34).over(Palette.bar).color)
    }
    .overlay { shape.strokeBorder(theme.hairline.color).allowsHitTesting(false) }
  }
}
