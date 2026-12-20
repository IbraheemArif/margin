import SwiftUI

/// What the title bar says about the open document.
public struct BarDocument: Equatable, Sendable {
  public var name: String
  /// One quiet word on how it stands: *Kept on this Mac*.
  public var status: String
  public var canSend: Bool

  public init(name: String, status: String = Words.current.bar.kept, canSend: Bool = true) {
    self.name = name
    self.status = status
    self.canSend = canSend
  }
}

/// The content of the title bar. The window draws its own three buttons to the left of it.
public struct TitleBar: View {
  private let document: BarDocument?
  private let leading: CGFloat
  @Binding private var find: FindState
  @Binding private var zoom: Double
  private let fitted: @MainActor () -> ZoomChoice?
  private let card: BarCard?
  private let onCard: (BarCard, _ middle: CGFloat) -> Void
  private let hasLens: Bool
  private let onLens: () -> Void
  private let onZoom: (ZoomChoice) -> Void
  private let onZoomDragged: () -> Void
  private let onTyped: () -> Void
  private let onFindStep: (FindStep) -> Void
  private let onSend: () -> Void

  @Themed private var theme
  /// The cross that closes Find lies where the button was that opened it.
  @State private var press = DoublePress()
  @State private var hasRoom = true

  /// - Parameters:
  ///   - document: Nil while the window is empty.
  ///   - leading: Where the name starts. Make it smaller in full screen, where the window's buttons are gone.
  ///   - zoom: The size of the pages. It is set while someone drags the number, and follows the hand.
  ///   - fitted: Whether the pages fit the window, for the menu of sizes.
  ///   - card: The one that hangs from the bar just now.
  ///   - onCard: One of the words was pressed, also the one whose card is open.
  ///   - hasLens: Whether the magnifier is in hand.
  ///   - onZoom: A size was chosen.
  ///   - onZoomDragged: The number was let go.
  ///   - onTyped: A number was typed for the size, or wasn't after all. The keyboard can go back.
  public init(
    document: BarDocument?, leading: CGFloat = Measure.barLeading, find: Binding<FindState>, zoom: Binding<Double>,
    fitted: @escaping @MainActor () -> ZoomChoice? = { nil },
    card: BarCard? = nil, onCard: @escaping (BarCard, _ middle: CGFloat) -> Void = { _, _ in },
    hasLens: Bool = false, onLens: @escaping () -> Void = {},
    onZoom: @escaping (ZoomChoice) -> Void,
    onZoomDragged: @escaping () -> Void = {}, onTyped: @escaping () -> Void = {},
    onFindStep: @escaping (FindStep) -> Void, onSend: @escaping () -> Void
  ) {
    self.document = document
    self.leading = leading
    _find = find
    _zoom = zoom
    self.fitted = fitted
    self.card = card
    self.onCard = onCard
    self.hasLens = hasLens
    self.onLens = onLens
    self.onZoom = onZoom
    self.onZoomDragged = onZoomDragged
    self.onTyped = onTyped
    self.onFindStep = onFindStep
    self.onSend = onSend
  }

  public var body: some View {
    let words = Words.current.bar
    HStack(spacing: 0) {
      if let document {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(document.name)
            .font(theme.font(.name))
            .foregroundStyle(theme.text.color)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(document.name)
            .accessibilityHint("")
            .accessibilityAddTraits(.isHeader)
          Text(document.status)
            .font(theme.font(.second))
            .foregroundStyle(theme.faint.color)
            .lineLimit(1)
            .layoutPriority(1)
            .contentTransition(.opacity)
            .animation(theme.animation(.hover), value: document.status)
        }
        Spacer(minLength: 16)
        // In a small window the find field needs the room.
        if !find.isOpen || hasRoom {
          CardWords(open: card, onOpen: onCard)
            .answersToPointer()
            .layoutPriority(2)
            .transition(.opacity)
          Spacer(minLength: 16)
        }
        HStack(spacing: 0) {
          if find.isOpen {
            FindField(find: $find, press: press, onStep: onFindStep)
              .transition(theme.arrival(x: 12))
          } else {
            QuietButton(name: words.find, help: Words.current.general.withKey(words.find, "⌘F")) {
              if !press.isSecond(on: FindField.press) { find.isOpen = true }
            } label: {
              Icon(.find, size: theme.icon(18)).foregroundStyle(theme.soft.color)
            }
            .transition(.opacity)
          }
          QuietButton(name: words.lens, help: words.lensHelp, isOn: hasLens, action: onLens) {
            Image(systemName: "plus.magnifyingglass").font(.system(size: 14 * theme.textScale))
              .foregroundStyle((hasLens ? theme.text : theme.soft).color)
          }
          .padding(.leading, 2)
          ZoomControl(
            zoom: $zoom, fitted: fitted, onChoose: onZoom, onDragged: onZoomDragged, onTyped: onTyped
          )
          .padding(.leading, 2)
          MarginButton(words.send, kind: .cream, casts: [CastShadow(y: 2, blur: 6, strength: 0.4)], action: onSend)
            .disabled(!document.canSend)
            .padding(.leading, 14)
        }
        .answersToPointer()
        .layoutPriority(2)
      } else {
        Spacer()
      }
    }
    .animation(theme.animation(.hover), value: find.isOpen)
    .padding(.leading, leading)
    .padding(.trailing, 12)
    .frame(height: Measure.bar)
    .onGeometryChange(for: Bool.self, of: { $0.size.width >= 1_120 }, action: { hasRoom = $0 })
    .background { BarGround() }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
  }
}
