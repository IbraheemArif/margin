import SwiftUI

/// What the title bar says about the open document.
public struct BarDocument: Equatable, Sendable {
  public var name: String
  /// One quiet word on how the work on it stands: *Saved*. Empty while there is nothing to say.
  public var status: String
  /// The work isn't safe, and the person should know.
  public var isAtRisk: Bool
  public var canSend: Bool
  /// False while something else in the window has the one bright button. It does the same as before.
  public var sendIsMain: Bool

  public init(
    name: String, status: String = Words.current.bar.saved, isAtRisk: Bool = false, canSend: Bool = true,
    sendIsMain: Bool = true
  ) {
    self.name = name
    self.status = status
    self.isAtRisk = isAtRisk
    self.canSend = canSend
    self.sendIsMain = sendIsMain
  }
}

/// Which page is in view, and of how many.
public struct BarPage: Equatable, Sendable {
  public var number: Int
  public var count: Int
  /// One page has the window for itself, so there is a way to the next one beside its number.
  public var isAlone: Bool
  /// False while all pages are shown, and none of them is in view.
  public var isEnabled: Bool

  public init(_ number: Int, of count: Int, isAlone: Bool = false, isEnabled: Bool = true) {
    self.number = number
    self.count = count
    self.isAlone = isAlone
    self.isEnabled = isEnabled
  }
}

/// One line of the menu under that word.
public enum StandingLine {
  /// Says something, and can't be chosen.
  case note(String)
  case command(String, () -> Void)
  /// Opens beside it.
  case list(String, [StandingLine])
  case divider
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
  /// What the menu under *Saved* has now. It is asked when that opens.
  public var standing: () async -> [StandingLine] = { [] }
  public var pages: () -> Void = {}
  public var margin: () -> Void = {}
  /// Opens the card with the ways to look at the pages, or closes it.
  public var view: (_ middle: CGFloat) -> Void = { _ in }
  /// Where the sign for it stands, as soon as that is known, so that it can be opened without a press.
  public var viewIsAt: (_ middle: CGFloat) -> Void = { _ in }
  /// Asks which page to go to.
  public var goToPage: () -> Void = {}
  public var pageStep: (FindStep) -> Void = { _ in }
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
  private let page: @MainActor () -> BarPage?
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
  ///   - window: Its size. Where there is little room some things are smaller, and *Saved* goes first.
  ///   - leading: Where the content starts. Make it smaller in full screen, where the window's buttons are gone.
  ///   - zoom: The size of the pages. It is set while someone drags the number, and follows the hand.
  ///   - fitted: Whether the pages fit the window, for the menu of sizes.
  ///   - page: Asked by the view that shows it alone, because it changes all the time while somebody leafs through.
  public init(
    document: BarDocument?, window: CGSize = Measure.openingWindow, leading: CGFloat = Measure.barLeading,
    find: Binding<FindState>, zoom: Binding<Double>, fitted: @escaping @MainActor () -> ZoomChoice? = { nil },
    page: @escaping @MainActor () -> BarPage? = { nil }, undo: BarStep = BarStep(Words.current.bar.undo),
    redo: BarStep = BarStep(Words.current.bar.redo),
    pagesAreOpen: Bool = true, marginIsOpen: Bool = true, cardIsOpen: Bool = false, actions: BarActions = BarActions()
  ) {
    self.document = document
    self.window = window
    self.leading = leading
    _find = find
    _zoom = zoom
    self.fitted = fitted
    self.page = page
    self.undo = undo
    self.redo = redo
    self.pagesAreOpen = pagesAreOpen
    self.marginIsOpen = marginIsOpen
    self.cardIsOpen = cardIsOpen
    self.actions = actions
  }

  /// Nil where there is only room for a sign. Where there is room for it, it is as wide as when it is open.
  private var findWidth: CGFloat? {
    window.width < 1120 ? nil : window.width < 1240 ? 150 : window.width < 1440 ? 210 : FindField.width
  }

  /// In a small window the numbers under the small pages say it already, and in the smallest *Saved* counts more.
  private var showsPage: Bool { window.width >= 1100 || !pagesAreOpen && window.width >= 960 }

  public var body: some View {
    HStack(spacing: 0) {
      if let document {
        side(.pagesSide, Words.current.bar.pages, "⌥⌘P", isOpen: pagesAreOpen, action: actions.pages)
          .answersToPointer()
        // In a small window the field needs all the room there is.
        if !find.isOpen || !isClose { title(document).padding(.leading, 8) }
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

  /// The name is never shorter than this for the sake of *Saved*.
  private static let leastName: CGFloat = 120

  private func title(_ document: BarDocument) -> some View {
    // Where room is short the name gets shorter first. Where there isn't room for both even then, the name counts more,
    // unless the work isn't safe.
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        name(document).fixedSize()
        standing(document)
      }
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        name(document).frame(minWidth: Self.leastName, idealWidth: Self.leastName, alignment: .leading)
        standing(document)
      }
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        name(document)
        if document.isAtRisk { standing(document) }
      }
    }
    .animation(theme.animation(.hover), value: document.status)
  }

  @ViewBuilder private func standing(_ document: BarDocument) -> some View {
    if !document.status.isEmpty {
      StandingButton(status: document.status, isAtRisk: document.isAtRisk, lines: actions.standing)
        .fixedSize()
        .answersToPointer()
        .transition(.opacity)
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
      hairline
      if showsPage { PagePlace(page: page, onGo: actions.goToPage, onStep: actions.pageStep) }
      size(.minus, words.smaller, "⌘−") { actions.zoom(.smaller) }
      ZoomControl(
        zoom: $zoom, fitted: fitted, onChoose: actions.zoom, onDragged: actions.zoomDragged, onTyped: actions.typed)
      size(.plus, words.larger, "⌘+") { actions.zoom(.larger) }
      ViewSign(isOpen: cardIsOpen, hasWord: window.width >= 1240, onOpen: actions.view, onPlace: actions.viewIsAt)
        .padding(.leading, 4)
      finding.padding(.horizontal, findWidth == nil && !find.isOpen ? 0 : 8)
      side(.marginSide, words.margin, "⌥⌘M", isOpen: marginIsOpen, action: actions.margin)
      hairline
      QuietButton(name: words.print, help: Words.current.general.withKey(words.print, "⌘P"), action: actions.print) {
        Icon(.print, size: theme.icon(19)).foregroundStyle(theme.soft.color)
      }
      .disabled(!document.canSend)
      MarginButton(words.save, kind: .outlineOnGreen, isClose: isClose, action: actions.save)
        .help(Words.current.general.withKey(words.saveHelp, "⌘S"))
        .disabled(!document.canSend)
        .padding(.leading, 8)
      MarginButton(
        words.send, kind: document.sendIsMain ? .cream : .outlineOnGreen, isClose: isClose,
        casts: document.sendIsMain ? [CastShadow(y: 2, blur: 6, strength: 0.4)] : [], action: actions.send
      )
      .disabled(!document.canSend)
      .padding(.leading, 8)
    }
    .answersToPointer()
  }

  /// Where room is short, what stands beside each other in the bar comes nearer.
  private var isClose: Bool { window.width < 1020 }

  private var hairline: some View {
    theme.hairline.color.frame(width: 1, height: 20).padding(.horizontal, isClose ? 5 : 8)
      .accessibilityHidden(true)
  }

  @ViewBuilder private var finding: some View {
    if find.isOpen {
      FindField(find: $find, press: press, isShort: isClose, onStep: actions.findStep)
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

/// The page in view, which leads to any other one.
private struct PagePlace: View {
  let page: @MainActor () -> BarPage?
  let onGo: () -> Void
  let onStep: (FindStep) -> Void
  @Themed private var theme

  var body: some View {
    if let page = page(), page.count > 1 {
      let words = Words.current.bar
      HStack(spacing: 0) {
        if page.isAlone { arrow(.previous, words.previousPage, "⌘↑", .previous, isEnabled: page.number > 1) }
        QuietButton(
          name: words.page, help: Words.current.general.withKey(words.goToPage, "⌥⌘G"),
          size: CGSize(width: 28, height: 28), action: onGo
        ) {
          ZStack {
            // As wide as the last one, so that nothing moves on the way there.
            Text(words.count(page.count, page.count)).hidden().accessibilityHidden(true)
            Text(words.count(page.number, page.count))
          }
          .font(SystemFont.font(size: 12.5 * theme.textScale, weight: 520).monospacedDigit())
          .foregroundStyle(theme.soft.color)
          .lineLimit(1)
          .padding(.horizontal, 7)
        }
        .fixedSize()
        .accessibilityValue(words.count(page.number, page.count))
        if page.isAlone { arrow(.next, words.nextPage, "⌘↓", .next, isEnabled: page.number < page.count) }
      }
      .disabled(!page.isEnabled)
      .padding(.trailing, 6)
    }
  }

  private func arrow(_ art: IconArt, _ name: String, _ key: String, _ step: FindStep, isEnabled: Bool) -> some View {
    QuietButton(
      name: name, help: Words.current.general.withKey(name, key), size: CGSize(width: 28, height: 28)
    ) {
      onStep(step)
    } label: {
      Icon(art, size: theme.icon(16)).foregroundStyle(theme.soft.color)
    }
    .disabled(!isEnabled)
    .buttonRepeatBehavior(.enabled)
  }
}

/// Says how the work stands, and opens a short menu about it. Quiet words, lighter while the pointer is on them.
private struct StandingButton: View {
  let status: String
  let isAtRisk: Bool
  let lines: () async -> [StandingLine]
  @Themed private var theme
  @State private var menu = MenuAnchor()
  @State private var isPointedAt = false
  /// Its lines are being looked up, which nobody notices. A second press meanwhile opens no second menu.
  @State private var isAsking = false

  var body: some View {
    let words = Words.current
    QuietButton(name: words.standing.name, help: words.standing.help, size: CGSize(width: 28, height: 28)) {
      guard !isAsking else { return }
      isAsking = true
      Task {
        let lines = await lines()
        isAsking = false
        menu.showFromTask(lines.map(\.item))
      }
    } label: {
      HStack(spacing: 4) {
        // Its place is there while something is being saved, so that the words stay where they are.
        if [words.bar.saved, words.bar.saving].contains(status) {
          Icon(.done, size: theme.icon(13)).opacity(status == words.bar.saved ? 1 : 0)
        }
        Text(status).font(theme.font(.second)).lineLimit(1).contentTransition(.opacity)
        Icon(.next, size: theme.icon(11))
      }
      .foregroundStyle(colour.color)
      .padding(.leading, 7)
      .padding(.trailing, 5)
    }
    .accessibilityValue(status)
    .onHover { isPointedAt = $0 }
    .animation(theme.animation(.hover), value: isPointedAt)
    .background { MenuAnchorView(anchor: menu) }
  }

  private var colour: Tint { isPointedAt ? theme.toolText : isAtRisk ? Palette.pencilOnGreen : theme.soft }
}

extension StandingLine {
  fileprivate var item: MenuAnchor.Item {
    switch self {
    case .note(let words): .note(words)
    case .command(let title, let action): .choice(title, isOn: false, action)
    case .list(let title, let lines): .list(title, lines.map(\.item))
    case .divider: .divider
    }
  }
}

/// The sign that the card with the ways to look at the pages hangs from.
private struct ViewSign: View {
  let isOpen: Bool
  /// Whether there is room for its name beside it.
  let hasWord: Bool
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
      HStack(spacing: 5) {
        Icon(.pages, size: theme.icon(19))
        if hasWord { Text(words.view).font(theme.font(.tool)).fixedSize() }
      }
      .foregroundStyle((isOpen ? theme.text : theme.soft).color)
      .padding(.horizontal, hasWord ? 8 : 0)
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
