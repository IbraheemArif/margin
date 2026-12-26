import SwiftUI

/// Something to tell the person, inside the window.
public struct MarginMessage: Identifiable, Equatable, Sendable {
  public enum Kind: Sendable {
    /// Something happened, and nothing needs doing. It goes away by itself.
    case notice
    /// Something is still going on. It stays for as long as that does, and its one button ends it: *Cancel*, or what
    /// `action` says.
    case lasting
    /// Something didn't work. It stays until it is closed or dealt with, and is the only kind with a sign.
    case problem
    /// Something only the person can decide. It stays until they have, or until they close it.
    case question
  }

  /// What the person pressed.
  public enum Answer: Equatable, Sendable {
    case action
    case otherAction
    /// One of `choices`, counted from 0.
    case choice(Int)
  }

  public let id: String
  public var kind: Kind
  /// What happened.
  public var title: String
  /// What to do next.
  public var detail: String?
  /// The word on the button, if there is something to press.
  public var action: String?
  /// If there are any, the first button opens them as a list.
  public var choices: [String]
  /// The word on a second, quieter button.
  public var otherAction: String?
  /// How much of something that is still going on is done, from 0 to 1. Nil if nobody knows.
  public var progress: Double?
  /// How often the same was said again. It stays for as long as before then, in its place.
  public var times = 0

  public init(
    id: String = UUID().uuidString, kind: Kind, title: String, detail: String? = nil, action: String? = nil,
    choices: [String] = [], otherAction: String? = nil, progress: Double? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.action = action
    self.choices = choices
    self.otherAction = otherAction
    self.progress = progress
  }

  var spoken: String { [title, detail].compactMap { $0 }.joined(separator: " ") }
}

/// The one way the app shows a problem or a notice.
///
/// The main button is the last one, as on every sheet, and only the cross stands after it.
public struct MessageStrip: View {
  private let message: MarginMessage
  private let most: CGFloat?
  private let onAnswer: (MarginMessage.Answer) -> Void
  private let onClose: () -> Void
  @Themed private var theme
  @State private var list = MenuAnchor()

  /// - Parameters:
  ///   - most: How wide it may be. If its words and its buttons don't fit beside each other, the buttons go under them.
  ///   - onClose: It was closed, or what is going on was called off.
  public init(
    message: MarginMessage, most: CGFloat? = nil, onAnswer: @escaping (MarginMessage.Answer) -> Void,
    onClose: @escaping () -> Void
  ) {
    self.message = message
    self.most = most
    self.onAnswer = onAnswer
    self.onClose = onClose
  }

  private static let edges = EdgeInsets(top: 10, leading: 18, bottom: 10, trailing: 9)
  private static let sign: CGFloat = 18

  public var body: some View {
    StripLayout(
      room: most.map { $0 - Self.edges.leading - Self.edges.trailing } ?? .infinity, isOneRow: !message.hasButton
    ) {
      words
      buttons
    }
    .fixedSize()
    .padding(Self.edges)
    .frame(minHeight: Measure.message)
    .background { RaisedPlate() }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.general.message)
  }

  private var words: some View {
    HStack(alignment: .top, spacing: 12) {
      if message.kind == .problem {
        AttentionSign(size: theme.icon(Self.sign)).frame(height: theme.line(17))
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(message.title)
          .font(message.kind == .lasting ? theme.font(.name).monospacedDigit() : theme.font(.name))
          .foregroundStyle(theme.text.color)
        if let detail = message.detail {
          Text(detail)
            .font(theme.font(.second))
            .foregroundStyle(theme.toolText.color)
        }
        if let progress = message.progress { ProgressTrack(part: progress).padding(.top, 5) }
      }
      .frame(minWidth: message.progress == nil ? nil : 200, alignment: .leading)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(message.spoken)
    .accessibilityValue(kind)
    .accessibilityAddTraits(.isStaticText)
  }

  private var buttons: some View {
    let words = Words.current.general
    return HStack(spacing: 6) {
      if let other = message.otherAction {
        MarginButton(other, kind: .outlineOnGreen, size: .small) { onAnswer(.otherAction) }
      }
      if let action = message.action {
        MarginButton(
          action, kind: message.hasMainButton ? .cream : .outlineOnGreen, size: .small,
          // Return answers a question, so that nobody has to reach for the pointer.
          key: message.kind == .question ? .main : nil, action: act
        )
        .background { MenuAnchorView(anchor: list) }
      } else if message.kind == .lasting {
        MarginButton(words.cancel, kind: .outlineOnGreen, size: .small, action: onClose)
      }
      if message.kind != .lasting {
        QuietButton(name: words.close, size: CGSize(width: 28, height: 28), action: onClose) {
          Icon(.close, size: 14).foregroundStyle(theme.toolText.color)
        }
      }
    }
    .fixedSize()
    // Without a cross the button keeps as much from the edge at the side as over and under it.
    .padding(.trailing, message.kind == .lasting ? 2 : 0)
  }

  private var kind: String {
    let words = Words.current.general
    return switch message.kind {
    case .notice, .lasting: ""
    case .problem: words.problem
    case .question: words.question
    }
  }

  private func act() {
    guard !message.choices.isEmpty else { return onAnswer(.action) }
    list.show(
      message.choices.enumerated().map { index, choice in
        .choice(choice, isOn: false) { onAnswer(.choice(index)) }
      })
  }
}

extension MarginMessage {
  /// Something with words on it, and not only the cross.
  fileprivate var hasButton: Bool { action != nil || otherAction != nil || kind == .lasting }

  /// Whether one of its buttons is the answer. That is so for a question, and where there are two to choose from.
  fileprivate var hasMainButton: Bool { kind == .question || kind == .problem && otherAction != nil }
}

/// Something needs a look. Its colour is on no other thing that is said.
private struct AttentionSign: View {
  let size: CGFloat
  @Environment(\.displayScale) private var displayScale

  private static let lines = [
    IconArt.Line(ellipse: CGRect(x: 3, y: 3, width: 18, height: 18)), IconArt.Line(data: ["M12 7.6v5.2M12 16.3h.01"]),
  ]

  var body: some View {
    ZStack {
      ForEach(Array(Self.lines.enumerated()), id: \.offset) { _, line in
        IconLine(line: line, canvas: CGSize(width: 24, height: 24), displayScale: displayScale)
          .fill(Tint(0xF0AB91).color)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// How far something is, as a line under the words that say it.
struct ProgressTrack: View {
  /// From 0 to 1. Nil if nobody knows: then a part of it is lit that goes to and fro.
  let part: Double?
  var ground = Palette.line.opacity(0.16)
  var light = Palette.sage
  @Themed private var theme

  static let height: CGFloat = 2

  var body: some View {
    Capsule().fill(ground.color)
      .frame(height: Self.height)
      .overlay(alignment: .leading) {
        GeometryReader { room in
          if let part {
            Capsule().fill(light.color).frame(width: max(room.size.width * min(max(part, 0), 1), 4))
          } else if !theme.reducesMotion {
            Capsule().fill(light.color).frame(width: room.size.width * 0.3)
              .phaseAnimator([0, 0.7]) {
                $0.offset(x: room.size.width * $1)
              } animation: { _ in
                .easeInOut(duration: 1.1)
              }
          }
        }
      }
      .animation(theme.animation(.hover), value: part)
      // The words over it say the same.
      .accessibilityHidden(true)
  }
}

/// The words and the buttons beside each other, or if there is no room for that the buttons under the words, at the
/// right. It is as wide as its words, up to a width where they go on to the next line.
private struct StripLayout: Layout {
  let room: CGFloat
  /// The cross alone never needs a row of its own. The words make room for it.
  let isOneRow: Bool

  /// Lines of words don't get longer than this, however much room there is.
  private static let words: CGFloat = 380
  private static let gap: CGFloat = 14
  private static let between: CGFloat = 10

  private struct Sizes {
    var words: CGSize
    var buttons: CGSize
    var isStacked: Bool
  }

  private func sizes(_ subviews: Subviews) -> Sizes {
    let buttons = subviews[1].sizeThatFits(.unspecified)
    let beside = room - Self.gap - buttons.width
    let ideal = min(subviews[0].sizeThatFits(.unspecified).width, Self.words)
    let isStacked = !isOneRow && ideal > beside
    let width = min(ideal, isStacked ? room : beside)
    var words = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
    words.width = max(words.width, width)
    return Sizes(words: words, buttons: buttons, isStacked: isStacked)
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = sizes(subviews)
    let (words, buttons) = (sizes.words, sizes.buttons)
    return sizes.isStacked
      ? CGSize(width: max(words.width, buttons.width), height: words.height + Self.between + buttons.height)
      : CGSize(width: words.width + Self.gap + buttons.width, height: max(words.height, buttons.height))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let sizes = sizes(subviews)
    let top = sizes.isStacked ? bounds.minY : bounds.midY - sizes.words.height / 2
    subviews[0].place(
      at: CGPoint(x: bounds.minX, y: top), proposal: ProposedViewSize(width: sizes.words.width, height: nil))
    subviews[1].place(
      at: CGPoint(x: bounds.maxX, y: sizes.isStacked ? bounds.maxY : bounds.midY),
      anchor: sizes.isStacked ? .bottomTrailing : .trailing, proposal: .unspecified)
  }
}

extension View {
  /// Shows a message at the top of this view.
  ///
  /// - Parameters:
  ///   - most: How wide it may be.
  ///   - onEnd: One of its buttons was pressed, or without an answer it was closed or called off, or was there for as long
  ///     as a notice stays. Whoever has the message takes it away.
  public func marginMessage(
    _ message: MarginMessage?, top: CGFloat = 8, most: CGFloat? = nil,
    onEnd: @escaping (MarginMessage, MarginMessage.Answer?) -> Void
  ) -> some View {
    modifier(MessageHost(message: message, top: top, most: most, onEnd: onEnd))
  }
}

private struct MessageHost: ViewModifier {
  let message: MarginMessage?
  let top: CGFloat
  let most: CGFloat?
  let onEnd: (MarginMessage, MarginMessage.Answer?) -> Void

  @Themed private var theme
  /// The message that the pointer is on. Another one that comes into its place isn't pointed at because of that.
  @State private var pointedAt: MarginMessage.ID?
  /// Once a message is closed the next one may lie in its place, with its buttons under the pointer.
  @State private var press = DoublePress()
  @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver

  func body(content: Content) -> some View {
    content.overlay(alignment: .top) {
      ZStack {
        if let message {
          MessageStrip(message: message, most: most) { answer in
            if !press.isSecond(on: Self.press) { onEnd(message, answer) }
          } onClose: {
            if !press.isSecond(on: Self.press) { onEnd(message, nil) }
          }
          .answersToPointer()
          .onHover { if $0 { pointedAt = message.id } else if pointedAt == message.id { pointedAt = nil } }
          .task(id: Wait(message: message, isPointedAt: pointedAt == message.id)) { await leave(message) }
          .id(message.id)
          .transition(theme.arrival(y: -12))
        }
      }
      .padding(.top, top)
      .animation(theme.animation(.note), value: message?.id)
    }
    .onChange(of: message?.id, initial: true) {
      guard let message else { return }
      AccessibilityNotification.Announcement(message.spoken).post()
    }
  }

  private static let press = "message"

  private struct Wait: Equatable {
    var message: MarginMessage
    var isPointedAt: Bool
  }

  /// A notice stays long enough to be read, a little longer if there is something to press, and for as long as the
  /// pointer is on it.
  private func leave(_ message: MarginMessage) async {
    guard message.kind == .notice, pointedAt != message.id, !hasVoiceOver else { return }
    try? await Task.sleep(for: .seconds(message.action == nil ? 5 : 8))
    guard !Task.isCancelled else { return }
    onEnd(message, nil)
  }
}
