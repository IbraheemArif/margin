import SwiftUI

/// Something to tell the person, inside the window.
public struct MarginMessage: Identifiable, Equatable, Sendable {
  public enum Kind: Sendable {
    /// Something happened, and nothing needs doing. It goes away by itself.
    case notice
    /// Something didn't work. It stays until it is closed or dealt with.
    case problem
  }

  public let id: String
  public var kind: Kind
  /// What happened.
  public var title: String
  /// What to do next.
  public var detail: String?
  /// The word on the button, if there is something to press.
  public var action: String?

  public init(id: String = UUID().uuidString, kind: Kind, title: String, detail: String? = nil, action: String? = nil) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.action = action
  }

  var spoken: String { [title, detail].compactMap { $0 }.joined(separator: " ") }
}

/// The one way the app shows a problem or a notice.
public struct MessageStrip: View {
  private let message: MarginMessage
  private let onAction: () -> Void
  private let onClose: () -> Void
  @Themed private var theme

  public init(message: MarginMessage, onAction: @escaping () -> Void, onClose: @escaping () -> Void) {
    self.message = message
    self.onAction = onAction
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
      .accessibilityValue(message.kind == .problem ? words.problem : "")
      .accessibilityAddTraits(.isStaticText)
      HStack(spacing: 6) {
        if let action = message.action {
          MarginButton(
            action, kind: message.kind == .problem ? .cream : .outlineOnGreen, size: .small, action: onAction)
        }
        QuietButton(name: words.close, size: CGSize(width: 28, height: 28), action: onClose) {
          Icon(.close, size: 14).foregroundStyle(theme.toolText.color)
        }
      }
    }
    .fixedSize()
    .padding(EdgeInsets(top: 10, leading: 18, bottom: 10, trailing: 9))
    .frame(minHeight: Measure.tray)
    .background { TrayPlate() }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.message)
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
  /// Shows a message at the top of this view, and takes a notice away after a while.
  ///
  /// - Parameter onAction: The message's button was pressed. The message is gone by then.
  public func marginMessage(
    _ message: Binding<MarginMessage?>, top: CGFloat = 14, onAction: @escaping (MarginMessage) -> Void
  ) -> some View {
    modifier(MessageHost(message: message, top: top, onAction: onAction))
  }
}

private struct MessageHost: ViewModifier {
  @Binding var message: MarginMessage?
  let top: CGFloat
  let onAction: (MarginMessage) -> Void

  @Themed private var theme
  @State private var isPointedAt = false
  @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver

  func body(content: Content) -> some View {
    content.overlay(alignment: .top) {
      ZStack {
        if let message {
          MessageStrip(message: message) {
            self.message = nil
            onAction(message)
          } onClose: {
            self.message = nil
          }
          .answersToPointer()
          .onHover { isPointedAt = $0 }
          .task(id: Wait(id: message.id, isPointedAt: isPointedAt)) { await leave(message) }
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

  private struct Wait: Equatable {
    var id: String
    var isPointedAt: Bool
  }

  /// A notice stays long enough to be read twice, and for as long as the pointer is on it.
  private func leave(_ message: MarginMessage) async {
    guard message.kind == .notice, !isPointedAt, !hasVoiceOver else { return }
    let length = message.title.count + (message.detail?.count ?? 0)
    try? await Task.sleep(for: .seconds(min(4 + Double(length) * 0.05, 10)))
    guard !Task.isCancelled, self.message?.id == message.id else { return }
    self.message = nil
  }
}
