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

/// What Undo or Redo would do now, in the words of the menu.
public struct BarStep: Equatable, Sendable {
  public var title: String
  public var isEnabled: Bool

  public init(_ title: String, isEnabled: Bool = false) {
    self.title = title
    self.isEnabled = isEnabled
  }
}

/// What the title bar can do. Everything here is in the menu bar too.
public struct BarActions {
  public var undo: () -> Void = {}
  public var redo: () -> Void = {}
  public var pages: () -> Void = {}
  public var margin: () -> Void = {}
  /// Opens the card with the ways to look at the pages, or closes it.
  public var view: (_ middle: CGFloat) -> Void = { _ in }
  /// Where the sign for it stands, as soon as that is known, so that it can be opened without a press.
  public var viewIsAt: (_ middle: CGFloat) -> Void = { _ in }
  public var zoom: (ZoomChoice) -> Void = { _ in }
  /// The number was let go.
  public var zoomDragged: () -> Void = {}
  /// A number was typed for the size, or wasn't after all. The keyboard can go back.
  public var typed: () -> Void = {}
  public var findStep: (FindStep) -> Void = { _ in }
  public var print: () -> Void = {}
  public var save: () -> Void = {}
  public var send: () -> Void = {}

  public init() {}
}

/// The content of the title bar. The window draws its own three buttons to the left of it.
public struct TitleBar: View {
  private let document: BarDocument?
  private let window: CGSize
  private let leading: CGFloat
  @Binding private var find: FindState
  @Binding private var zoom: Double
  private let fitted: @MainActor () -> ZoomChoice?
  private let undo: BarStep
  private let redo: BarStep
  private let pagesAreOpen: Bool
  private let marginIsOpen: Bool
  private let cardIsOpen: Bool
  private let actions: BarActions

  @Themed private var theme
  /// The cross that closes Find lies where the field was that opened it.
  @State private var press = DoublePress()

  /// - Parameters:
  ///   - document: Nil while the window is empty.
  ///   - window: Its size. Where there is little room some things are smaller, and *Kept on this Mac* goes first.
  ///   - leading: Where the content starts. Make it smaller in full screen, where the window's buttons are gone.
  ///   - zoom: The size of the pages. It is set while someone drags the number, and follows the hand.
  ///   - fitted: Whether the pages fit the window, for the menu of sizes.
  public init(
    document: BarDocument?, window: CGSize = Measure.openingWindow, leading: CGFloat = Measure.barLeading,
    find: Binding<FindState>, zoom: Binding<Double>, fitted: @escaping @MainActor () -> ZoomChoice? = { nil },
    undo: BarStep = BarStep(Words.current.bar.undo), redo: BarStep = BarStep(Words.current.bar.redo),
    pagesAreOpen: Bool = true, marginIsOpen: Bool = true, cardIsOpen: Bool = false, actions: BarActions = BarActions()
  ) {
    self.document = document
    self.window = window
    self.leading = leading
    _find = find
    _zoom = zoom
    self.fitted = fitted
    self.undo = undo
    self.redo = redo
    self.pagesAreOpen = pagesAreOpen
    self.marginIsOpen = marginIsOpen
    self.cardIsOpen = cardIsOpen
    self.actions = actions
  }

  /// Nil where there is only room for a sign.
  private var findWidth: CGFloat? {
    window.width < 1020 ? nil : window.width < 1240 ? 150 : Measure.isLarge(window) ? 280 : 210
  }

  public var body: some View {
    HStack(spacing: 0) {
      if let document {
        side(.pagesSide, Words.current.bar.pages, "⌥⌘P", isOpen: pagesAreOpen, action: actions.pages)
          .answersToPointer()
        // In a small window the field needs all the room there is.
        if !find.isOpen || findWidth != nil { title(document).padding(.leading, 8) }
        Spacer(minLength: 12)
        controls(document).layoutPriority(2)
      } else {
        Spacer()
      }
    }
    .animation(theme.animation(.hover), value: find.isOpen)
    .padding(.leading, leading)
    .padding(.trailing, 12)
    .frame(height: Measure.bar)
    .background { BarGround(casts: document == nil) }
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
  }

  private func title(_ document: BarDocument) -> some View {
    // Where there isn't room for both, the name counts more.
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        name(document).fixedSize()
        Text(document.status)
          .font(theme.font(.second))
          .foregroundStyle(theme.faint.color)
          .lineLimit(1)
          .fixedSize()
          .contentTransition(.opacity)
          .animation(theme.animation(.hover), value: document.status)
      }
      name(document)
    }
  }

  private func name(_ document: BarDocument) -> some View {
    Text(document.name)
      .font(theme.font(.name))
      .foregroundStyle(theme.text.color)
      .lineLimit(1)
      .truncationMode(.middle)
      .help(document.name)
      .accessibilityHint("")
      .accessibilityAddTraits(.isHeader)
  }

  private func controls(_ document: BarDocument) -> some View {
    let words = Words.current.bar
    return HStack(spacing: 0) {
      step(.undo, words.undo, undo, "⌘Z", action: actions.undo)
      step(.redo, words.redo, redo, "⇧⌘Z", action: actions.redo)
      theme.hairline.color.frame(width: 1, height: 20).padding(.horizontal, 8).accessibilityHidden(true)
      size(.minus, words.smaller, "⌘−") { actions.zoom(.smaller) }
      ZoomControl(
        zoom: $zoom, fitted: fitted, onChoose: actions.zoom, onDragged: actions.zoomDragged, onTyped: actions.typed)
      size(.plus, words.larger, "⌘+") { actions.zoom(.larger) }
      ViewSign(isOpen: cardIsOpen, onOpen: actions.view, onPlace: actions.viewIsAt).padding(.leading, 2)
      finding.padding(.horizontal, findWidth == nil && !find.isOpen ? 0 : 8)
      side(.marginSide, words.margin, "⌥⌘M", isOpen: marginIsOpen, action: actions.margin)
      QuietButton(name: words.print, help: Words.current.general.withKey(words.print, "⌘P"), action: actions.print) {
        Icon(.print, size: theme.icon(19)).foregroundStyle(theme.soft.color)
      }
      .disabled(!document.canSend)
      MarginButton(words.save, kind: .outlineOnGreen, action: actions.save)
        .help(Words.current.general.withKey(words.saveHelp, "⌘S"))
        .disabled(!document.canSend)
        .padding(.leading, 8)
      MarginButton(words.send, kind: .cream, casts: [CastShadow(y: 2, blur: 6, strength: 0.4)], action: actions.send)
        .disabled(!document.canSend)
        .padding(.leading, 8)
    }
    .answersToPointer()
  }

  @ViewBuilder private var finding: some View {
    if find.isOpen {
      FindField(find: $find, press: press, onStep: actions.findStep)
    } else if let findWidth {
      FindPlace(width: findWidth, action: openFind)
    } else {
      let words = Words.current.bar
      QuietButton(name: words.find, help: Words.current.general.withKey(words.find, "⌘F"), action: openFind) {
        Icon(.find, size: theme.icon(18)).foregroundStyle(theme.soft.color)
      }
    }
  }

  private func openFind() { if !press.isSecond(on: FindField.press) { find.isOpen = true } }

  private func step(_ art: IconArt, _ name: String, _ step: BarStep, _ key: String, action: @escaping () -> Void)
    -> some View
  {
    QuietButton(name: name, help: Words.current.general.withKey(step.title, key), action: action) {
      Icon(art, size: theme.icon(19)).foregroundStyle(theme.soft.color)
    }
    .disabled(!step.isEnabled)
  }

  private func size(_ art: IconArt, _ name: String, _ key: String, action: @escaping () -> Void) -> some View {
    QuietButton(
      name: name, help: Words.current.general.withKey(name, key), size: CGSize(width: 28, height: 30), action: action
    ) {
      Icon(art, size: theme.icon(17)).foregroundStyle(theme.soft.color)
    }
    .buttonRepeatBehavior(.enabled)
  }

  /// Opens and closes what stands at one side of the paper.
  private func side(_ art: IconArt, _ name: String, _ key: String, isOpen: Bool, action: @escaping () -> Void)
    -> some View
  {
    QuietButton(
      name: name, help: Words.current.general.withKey(Words.current.bar.sideHelp(name, isOpen), key), action: action
    ) {
      Icon(art, size: theme.icon(19)).foregroundStyle((isOpen ? theme.soft : theme.faint).color)
    }
    .accessibilityAddTraits(isOpen ? .isSelected : [])
  }
}

/// The sign that the card with the ways to look at the pages hangs from.
private struct ViewSign: View {
  let isOpen: Bool
  /// - Parameter middle: Of the sign, from the left of the window.
  let onOpen: (_ middle: CGFloat) -> Void
  let onPlace: (_ middle: CGFloat) -> Void
  @Themed private var theme
  @State private var middle: CGFloat = 0

  var body: some View {
    let words = Words.current.bar
    QuietButton(name: words.view, help: words.viewHelp, isOn: isOpen) {
      onOpen(middle)
    } label: {
      Icon(.pages, size: theme.icon(19)).foregroundStyle((isOpen ? theme.text : theme.soft).color)
    }
    .background {
      GeometryReader { room in
        Color.clear
          .onAppear { middle = room.frame(in: .global).midX }
          .onChange(of: room.frame(in: .global).midX) { middle = $1 }
      }
    }
    .onChange(of: middle) { onPlace($1) }
  }
}
