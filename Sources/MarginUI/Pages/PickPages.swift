import SwiftUI

/// Over all the pages, while some of them are picked for a PDF of their own: the question, and the answer in numbers.
public struct PickHead: View {
  @Binding private var text: String
  private let problem: PickedNumbers.Problem?
  private let count: Int
  private let isLarge: Bool
  private let isCovered: Bool
  private let isDone: Bool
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
  ///   - isDone: A PDF was made, and no page is picked for another. Otherwise leaving calls it off.
  ///   - onLeaveField: Nothing more is typed there, and the keys can go back to the pages.
  public init(
    text: Binding<String>, problem: PickedNumbers.Problem?, count: Int, isLarge: Bool = false, isCovered: Bool = false,
    isDone: Bool = false, onAll: @escaping () -> Void, onNone: @escaping () -> Void, onLeaveField: @escaping () -> Void,
    onDone: @escaping () -> Void
  ) {
    _text = text
    self.problem = problem
    self.count = count
    self.isLarge = isLarge
    self.isCovered = isCovered
    self.isDone = isDone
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
      VStack(alignment: .leading, spacing: 7) {
        HStack(spacing: 8) {
          PickField(
            name: words.numbers, text: $text, prompt: words.numbersHint, isWrong: problem != nil,
            onSubmit: onLeaveField, onEscape: onLeaveField
          )
          .frame(minWidth: 180, maxWidth: 220)
          MarginButton(words.all, kind: .outlineOnGreen, action: onAll).fixedSize()
          MarginButton(words.none, kind: .outlineOnGreen, action: onNone).fixedSize()
        }
        // Its room is there before it is needed, so that the pages never move for it.
        Text(problem.map { words.problem($0, count) } ?? " ")
          .font(theme.font(.second))
          .foregroundStyle(Palette.pencilOnGreen.color)
          .lineLimit(1)
          .fixedSize()
          .accessibilityHidden(problem == nil)
      }
      Spacer(minLength: 0)
      MarginButton(
        isDone ? Words.current.general.done : Words.current.general.cancel, kind: .outlineOnGreen, action: onDone
      )
      .fixedSize()
      .opacity(isCovered ? 0 : 1)
    }
    .overPages(theme)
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
        MarginButton(words.save, kind: .cream, action: onSave).fixedSize()
        MarginButton(words.send, kind: .outlineOnGreen, action: onSend).fixedSize()
      }
      .opacity(isCovered ? 0 : 1)
    }
    .disabled(count == 0)
    .underPages(theme, isLarge: isLarge)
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

/// Over all pages at a glance: their name, how many there are, and the way back.
public struct GlanceHead: View {
  private let count: Int
  private let leftOut: Int
  private let isLarge: Bool
  private let onDone: () -> Void
  @Themed private var theme

  /// - Parameter count: Of all pages, also those that are left out.
  public init(count: Int, leftOut: Int, isLarge: Bool, onDone: @escaping () -> Void) {
    (self.count, self.leftOut, self.isLarge, self.onDone) = (count, leftOut, isLarge, onDone)
  }

  public var body: some View {
    let words = Words.current.pages
    HStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 14) {
        DisplayLine(words.all, type: .margin, scale: isLarge ? 36 / DisplayType.margin.size : 1)
          .foregroundStyle(theme.text.color)
          .accessibilityAddTraits(.isHeader)
        Text(words.allCount(count, leftOut))
          .font(theme.font(.body).monospacedDigit())
          .foregroundStyle(theme.soft.color)
          .lineLimit(1)
      }
      Spacer(minLength: 0)
      MarginButton(Words.current.general.done, kind: .outlineOnGreen, action: onDone).fixedSize()
    }
    .frame(height: theme.grown(32))
    .overPages(theme)
    .accessibilityElement(children: .contain)
  }
}

/// Under them: how many are chosen, and what can be done with those.
public struct GlanceFoot: View {
  private let count: Int
  private let canGo: Bool
  private let isLarge: Bool
  private let onTurn: () -> Void
  private let onLeaveOut: () -> Void
  private let onDelete: () -> Void
  private let onSave: () -> Void
  /// The second half of a double click would be about the page that has its place then.
  @State private var press = DoublePress()
  @Themed private var theme

  /// - Parameter canGo: Whether any would be left for the copy without them.
  public init(
    count: Int, canGo: Bool, isLarge: Bool, onTurn: @escaping () -> Void, onLeaveOut: @escaping () -> Void,
    onDelete: @escaping () -> Void, onSave: @escaping () -> Void
  ) {
    (self.count, self.canGo, self.isLarge) = (count, canGo, isLarge)
    (self.onTurn, self.onLeaveOut, self.onDelete, self.onSave) = (onTurn, onLeaveOut, onDelete, onSave)
  }

  public var body: some View {
    let words = Words.current.pages
    HStack(spacing: 8) {
      Text(words.chosenPages(count))
        .font(theme.font(count == 0 ? .body : .name).monospacedDigit())
        .foregroundStyle((count == 0 ? theme.soft : theme.text).color)
        .lineLimit(1)
        .accessibilityAddTraits(.updatesFrequently)
      Spacer(minLength: 12)
      Group {
        MarginButton(words.turn, kind: .outlineOnGreen, action: onTurn)
        Group {
          MarginButton(words.leaveOutThese(1), kind: .outlineOnGreen) {
            if !press.isSecond(on: "leave out") { onLeaveOut() }
          }
          .help(words.leaveOutHelp(count))
          MarginButton(words.delete, kind: .outlineOnGreen) { if !press.isSecond(on: "delete") { onDelete() } }
        }
        .disabled(!canGo)
        MarginButton(Words.current.picking.save, kind: .outlineOnGreen, action: onSave).padding(.leading, 8)
      }
      .fixedSize()
      .disabled(count == 0)
    }
    .underPages(theme, isLarge: isLarge)
    .accessibilityElement(children: .contain)
  }
}

extension View {
  /// What stands over all pages at a glance, whether they are picked or not.
  fileprivate func overPages(_ theme: Theme) -> some View {
    padding(EdgeInsets(top: 20, leading: 40, bottom: 8, trailing: 40))
      .overlay(alignment: .bottom) { theme.hairline.color.frame(height: 1) }
  }

  /// And what stands under them.
  fileprivate func underPages(_ theme: Theme, isLarge: Bool) -> some View {
    padding(.horizontal, 40)
      .frame(height: isLarge ? 68 : 60)
      .background { Palette.shade.opacity(0.16).color }
      .overlay(alignment: .top) { theme.hairline.color.frame(height: 1) }
  }
}

/// One line to type in, on green.
private struct PickField: View {
  let name: String
  @Binding var text: String
  let prompt: String
  /// Something in it can't be understood.
  var isWrong = false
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
      .overlay {
        RoundedRectangle.rounded(Corner.large)
          .strokeBorder(Palette.pencilOnGreen.color)
          .opacity(isWrong ? 1 : 0)
          .allowsHitTesting(false)
      }
      .focusRing(isFocused, corner: Corner.large, on: .green)
      .opacity(isEnabled ? 1 : 0.5)
      .help(name)
  }
}

extension View {
  /// A page at a glance while pages are picked. A picked one has a ring and a tick, as everywhere where things are
  /// ticked, and the others step back a little.
  ///
  /// - Parameters:
  ///   - isAny: Whether any page is picked yet.
  ///   - isLeftOut: It isn't in the copy, and lies a little crooked as among the small pages.
  public func pickable(isPicked: Bool, isAny: Bool, isHovered: Bool, isLeftOut: Bool = false) -> some View {
    let tilt = isLeftOut ? TiltedPage.tilt : .zero
    return modifier(Pickable(isPicked: isPicked, isAny: isAny, isHovered: isHovered, tilt: tilt))
  }

  /// The ring round a page at a glance, outside the paper as among the small ones.
  public func pageRing(isCurrent: Bool, isHovered: Bool) -> some View {
    overlay {
      Rectangle()
        .inset(by: -(Measure.focusDistance + Pickable.ring))
        .strokeBorder(Palette.sage.color, lineWidth: Pickable.ring)
        .opacity(isCurrent ? 1 : isHovered ? 0.4 : 0)
        .allowsHitTesting(false)
    }
  }
}

private struct Pickable: ViewModifier {
  let isPicked: Bool
  let isAny: Bool
  let isHovered: Bool
  let tilt: Angle
  @Themed private var theme

  static let ring: CGFloat = 3

  func body(content: Content) -> some View {
    content
      .opacity(isPicked || isHovered || !isAny ? 1 : theme.increasesContrast ? 0.75 : 0.55)
      .overlay {
        Rectangle()
          .inset(by: -(Measure.focusDistance + Self.ring))
          .strokeBorder(Palette.sage.color, lineWidth: Self.ring)
          .opacity(isPicked ? 1 : isHovered ? 0.4 : 0)
      }
      // The ring lies as the paper does.
      .rotationEffect(tilt)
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
