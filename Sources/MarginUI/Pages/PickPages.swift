import SwiftUI

/// Over all the pages, while some of them are picked for a PDF of their own: the question, and the answer in numbers.
public struct PickHead: View {
  @Binding private var text: String
  private let problem: PickedNumbers.Problem?
  private let count: Int
  private let isLarge: Bool
  private let isCovered: Bool
  private let onAll: () -> Void
  private let onNone: () -> Void
  private let onLeaveField: () -> Void
  private let onDone: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - text: The pages that are picked, as numbers.
  ///   - problem: What can't be understood of what was typed.
  ///   - count: How many pages there are.
  ///   - isCovered: The last look lies over the right side. What would look out from under it goes for that time.
  ///   - onLeaveField: Nothing more is typed there, and the keys can go back to the pages.
  public init(
    text: Binding<String>, problem: PickedNumbers.Problem?, count: Int, isLarge: Bool = false, isCovered: Bool = false,
    onAll: @escaping () -> Void, onNone: @escaping () -> Void, onLeaveField: @escaping () -> Void,
    onDone: @escaping () -> Void
  ) {
    _text = text
    self.problem = problem
    self.count = count
    self.isLarge = isLarge
    self.isCovered = isCovered
    self.onAll = onAll
    self.onNone = onNone
    self.onLeaveField = onLeaveField
    self.onDone = onDone
  }

  public var body: some View {
    let words = Words.current.picking
    let height = theme.grown(32)
    HStack(alignment: .top, spacing: 24) {
      DisplayLine(words.question, type: .margin, scale: isLarge ? 36 / DisplayType.margin.size : 1)
        .foregroundStyle(theme.text.color)
        .frame(height: height)
        .accessibilityAddTraits(.isHeader)
        .layoutPriority(1)
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          PickField(
            name: words.numbers, text: $text, prompt: words.numbersHint, onSubmit: onLeaveField, onEscape: onLeaveField
          )
          .frame(minWidth: 110, maxWidth: 220)
          MarginButton(words.all, kind: .outlineOnGreen, action: onAll).fixedSize()
          MarginButton(words.none, kind: .outlineOnGreen, action: onNone).fixedSize()
        }
        // Its room is there before it is needed, so that the pages never move for it.
        Text(problem.map { words.problem($0, count) } ?? " ")
          .font(theme.font(.second))
          .foregroundStyle(theme.soft.color)
          .lineLimit(1)
          .accessibilityHidden(problem == nil)
      }
      Spacer(minLength: 0)
      MarginButton(Words.current.general.done, kind: .outlineOnGreen, action: onDone).fixedSize().opacity(
        isCovered ? 0 : 1)
    }
    .padding(EdgeInsets(top: 20, leading: 40, bottom: 8, trailing: 40))
    .overlay(alignment: .bottom) { theme.hairline.color.frame(height: 1) }
    .animation(theme.animation(.hover), value: isCovered)
    .accessibilityElement(children: .contain)
  }
}

/// Under them, always in sight: how many are picked, what the new PDF is called, and the two ways for it to go.
public struct PickFoot: View {
  private let count: Int
  private let leftOut: [Int]
  @Binding private var name: String
  private let usualName: String
  private let said: String?
  private let isLarge: Bool
  private let isCovered: Bool
  private let onSave: () -> Void
  private let onSend: () -> Void
  private let onLeaveField: () -> Void

  @Themed private var theme

  /// - Parameters:
  ///   - count: How many pages are picked.
  ///   - leftOut: The numbers of those among them that somebody has left out of the copy.
  ///   - usualName: What it is called if nobody gives it another name. Empty while no page is picked.
  ///   - said: What became of the one before.
  public init(
    count: Int, leftOut: [Int], name: Binding<String>, usualName: String, said: String?, isLarge: Bool = false,
    isCovered: Bool = false,
    onSave: @escaping () -> Void, onSend: @escaping () -> Void, onLeaveField: @escaping () -> Void
  ) {
    self.count = count
    self.leftOut = leftOut
    _name = name
    self.usualName = usualName
    self.said = said
    self.isLarge = isLarge
    self.isCovered = isCovered
    self.onSave = onSave
    self.onSend = onSend
    self.onLeaveField = onLeaveField
  }

  public var body: some View {
    let words = Words.current.picking
    HStack(spacing: 8) {
      status
      Spacer(minLength: 12)
      HStack(spacing: 8) {
        PickField(
          name: words.name, text: $name, prompt: usualName.isEmpty ? words.name : usualName, onSubmit: onSave,
          onEscape: onLeaveField
        )
        .frame(minWidth: 180, idealWidth: isLarge ? 420 : 300, maxWidth: isLarge ? 420 : 300)
        .padding(.trailing, 6)
        MarginButton(words.save, kind: .raised, action: onSave).fixedSize()
        MarginButton(words.send, kind: .outlineOnGreen, action: onSend).fixedSize()
      }
      .opacity(isCovered ? 0 : 1)
    }
    .disabled(count == 0)
    .padding(.horizontal, 40)
    .frame(height: isLarge ? 68 : 60)
    .background { Palette.shade.opacity(0.16).color }
    .overlay(alignment: .top) { theme.hairline.color.frame(height: 1) }
    .animation(theme.animation(.hover), value: isCovered)
    .onChange(of: said) { if let said = $1 { AccessibilityNotification.Announcement(said).post() } }
    .accessibilityElement(children: .contain)
  }

  private var status: some View {
    HStack(spacing: 7) {
      if count == 0, said != nil { Icon(.done, size: 15).foregroundStyle(Palette.sage.color) }
      Text((count == 0 ? said : nil) ?? Words.current.picking.count(count, leftOut))
        .font(theme.font(count == 0 ? .body : .name).monospacedDigit())
        .foregroundStyle((count == 0 && said == nil ? theme.soft : theme.text).color)
        .lineLimit(leftOut.isEmpty ? 1 : 2)
        .truncationMode(.middle)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits([.isStaticText, .updatesFrequently])
  }
}

/// One line to type in, on green.
private struct PickField: View {
  let name: String
  @Binding var text: String
  let prompt: String
  let onSubmit: () -> Void
  let onEscape: () -> Void

  @Themed private var theme
  @FocusState private var isFocused: Bool
  @Environment(\.isEnabled) private var isEnabled

  var body: some View {
    TextField(name, text: $text, prompt: Text(prompt).foregroundStyle(theme.faint.color))
      .textFieldStyle(.plain)
      .font(theme.font(.body).monospacedDigit())
      .foregroundStyle(theme.text.color)
      .tint(Palette.sage.color)
      .focused($isFocused)
      .onSubmit(onSubmit)
      .onExitCommand(perform: onEscape)
      .accessibilityLabel(name)
      .padding(.horizontal, 10)
      .frame(height: theme.grown(32))
      .fieldGround(theme)
      .focusRing(isFocused, corner: Corner.large, on: .green)
      .opacity(isEnabled ? 1 : 0.5)
      .help(name)
  }
}

extension View {
  /// A page at a glance while pages are picked. A picked one has a ring and a tick, as everywhere where things are
  /// ticked, and the others step back a little.
  ///
  /// - Parameter isAny: Whether any page is picked yet.
  public func pickable(isPicked: Bool, isAny: Bool, isHovered: Bool) -> some View {
    modifier(Pickable(isPicked: isPicked, isAny: isAny, isHovered: isHovered))
  }
}

private struct Pickable: ViewModifier {
  let isPicked: Bool
  let isAny: Bool
  let isHovered: Bool
  @Themed private var theme

  private static let ring: CGFloat = 3

  func body(content: Content) -> some View {
    content
      .opacity(isPicked || isHovered || !isAny ? 1 : theme.increasesContrast ? 0.75 : 0.55)
      .overlay {
        Rectangle()
          .inset(by: -(Measure.focusDistance + Self.ring))
          .strokeBorder(Palette.sage.color, lineWidth: Self.ring)
          .opacity(isPicked ? 1 : isHovered ? 0.4 : 0)
      }
      .overlay(alignment: .topTrailing) {
        Icon(.done, size: 16, weight: 1.3)
          .foregroundStyle(Palette.ink.color)
          .frame(width: 26, height: 26)
          .background(Palette.sage.color, in: .circle)
          .overlay { Circle().strokeBorder(Palette.desk.color, lineWidth: 2).padding(-2) }
          .offset(x: 13 + 1, y: -13 - 1)
          .opacity(isPicked ? 1 : 0)
      }
      .animation(theme.animation(.hover), value: isPicked)
      .animation(theme.animation(.hover), value: isAny)
      .animation(theme.animation(.hover), value: isHovered)
  }
}
