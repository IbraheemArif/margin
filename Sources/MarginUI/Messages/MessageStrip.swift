import SwiftUI

/// Something to tell the person, inside the window.
public struct MarginMessage: Identifiable, Equatable, Sendable {
  public enum Kind: Sendable {
    /// Something happened, and nothing needs doing. It goes away by itself.
    case notice
    /// Something is still going on. It stays for as long as that does.
    case lasting
    /// Something didn't work. It stays until it is closed or dealt with.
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
  /// How often the same was said again. It stays for as long as before then, in its place.
  public var times = 0

  public init(
    id: String = UUID().uuidString, kind: Kind, title: String, detail: String? = nil, action: String? = nil,
    choices: [String] = [], otherAction: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.action = action
    self.choices = choices
    self.otherAction = otherAction
  }

  var spoken: String { [title, detail].compactMap { $0 }.joined(separator: " ") }
}

/// The one way the app shows a problem or a notice.
public struct MessageStrip: View {
  private let message: MarginMessage
  private let onAnswer: (MarginMessage.Answer) -> Void
  private let onClose: () -> Void
  @Themed private var theme
  @State private var list = MenuAnchor()

  public init(
    message: MarginMessage, onAnswer: @escaping (MarginMessage.Answer) -> Void, onClose: @escaping () -> Void
  ) {
    self.message = message
    self.onAnswer = onAnswer
    self.onClose = onClose
  }

  public var body: some View {
    let words = Words.current.general
    HStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 2) {
        Text(message.title)
          .font(theme.font(.name))
          .foregroundStyle(theme.text.color)
        if let detail = message.detail {
          Text(detail)
            .font(theme.font(.second))
            .foregroundStyle(theme.toolText.color)
        }
      }
      .modifier(AtMost(width: 380))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(message.spoken)
      .accessibilityValue(kind)
      .accessibilityAddTraits(.isStaticText)
      HStack(spacing: 6) {
        if let action = message.action {
          MarginButton(
            action, kind: message.kind == .notice ? .outlineOnGreen : .cream, size: .small,
            // Return answers a question, so that nobody has to reach for the pointer.
            key: message.kind == .question ? .main : nil, action: act
          )
          .background { MenuAnchorView(anchor: list) }
        }
        if let other = message.otherAction {
          MarginButton(other, kind: .outlineOnGreen, size: .small) { onAnswer(.otherAction) }
        }
        QuietButton(name: words.close, size: CGSize(width: 28, height: 28), action: onClose) {
          Icon(.close, size: 14).foregroundStyle(theme.toolText.color)
        }
      }
    }
    .fixedSize()
    .padding(EdgeInsets(top: 10, leading: 18, bottom: 10, trailing: 9))
    .frame(minHeight: Measure.message)
    .background { RaisedPlate() }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.message)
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

/// As wide as its words, up to a width where they go on to the next line.
private struct AtMost: ViewModifier {
  let width: CGFloat

  func body(content: Content) -> some View {
    Limit(width: width) { content }
  }

  private struct Limit: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      subviews.first?.sizeThatFits(fitting(subviews)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      subviews.first?.place(at: bounds.origin, proposal: fitting(subviews))
    }

    private func fitting(_ subviews: Subviews) -> ProposedViewSize {
      let ideal = subviews.first?.sizeThatFits(.unspecified).width ?? 0
      return ProposedViewSize(width: min(ideal, width), height: nil)
    }
  }
}

extension View {
  /// Shows a message at the top of this view.
  ///
  /// - Parameter onEnd: One of its buttons was pressed, or without an answer it was closed, or was there for as long as
  ///   a notice stays. Whoever has the message takes it away.
  public func marginMessage(
    _ message: MarginMessage?, top: CGFloat = 8,
    onEnd: @escaping (MarginMessage, MarginMessage.Answer?) -> Void
  ) -> some View {
    modifier(MessageHost(message: message, top: top, onEnd: onEnd))
  }
}

private struct MessageHost: ViewModifier {
  let message: MarginMessage?
  let top: CGFloat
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
          MessageStrip(message: message) { answer in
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
