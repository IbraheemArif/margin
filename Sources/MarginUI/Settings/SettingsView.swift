import SwiftUI

/// Work on one document that is saved on this Mac.
public struct KeptDocument: Identifiable, Equatable, Sendable {
  public let id: String
  public var name: String
  /// When and how much: *Sent on Tuesday, two areas blacked out*.
  public var detail: String
  /// A window shows it, and would close it if it were forgotten.
  public var isOpen: Bool
  /// How many other pieces of work on the same PDF would be forgotten with it.
  public var otherWork: Int

  public init(id: String, name: String, detail: String, isOpen: Bool = false, otherWork: Int = 0) {
    self.id = id
    self.name = name
    self.detail = detail
    self.isOpen = isOpen
    self.otherWork = otherWork
  }

  public var request: ForgetRequest { .document(name: name, isOpen: isOpen, otherWork: otherWork) }
}

public enum SettingsSection: String, CaseIterable, Identifiable, Sendable {
  case details, signatures, kept, finished

  public var id: Self { self }

  var name: String {
    let words = Words.current.settings
    return switch self {
    case .details: words.details
    case .signatures: words.signatures
    case .kept: words.kept
    case .finished: Words.current.finished.title
    }
  }
}

/// Where finished PDFs go, as the settings show it.
public struct FinishedPlace: Equatable, Sendable {
  public struct Folder: Equatable, Sendable {
    public var name: String
    /// The folder it is in.
    public var parent: String
    /// False if it can't be found now.
    public var isThere = true
  }

  /// The one that was chosen, also while the person is asked each time.
  public var folder: Folder?
  /// Copies go into the folder at once.
  public var isUsed = false
  /// The person said that they choose each time.
  public var asksEachTime = false

  /// Nobody chose yet. It is asked the first time a copy is saved.
  public static let notAsked = FinishedPlace()
  public static let eachTime = FinishedPlace(asksEachTime: true)

  public static func folder(name: String, parent: String, isThere: Bool = true, isUsed: Bool = true) -> FinishedPlace {
    FinishedPlace(folder: Folder(name: name, parent: parent, isThere: isThere), isUsed: isUsed, asksEachTime: !isUsed)
  }

  var name: String? { folder?.name }
}

/// The settings: the person's details, their signatures, what is saved on this Mac, and where finished PDFs go.
public struct SettingsView: View {
  /// The height is the least. A long list can have more.
  public static let size = CGSize(width: 760, height: 540)
  public static let highest: CGFloat = 900

  @Binding private var section: SettingsSection
  @Binding private var fields: [DetailField]
  private let signatures: [KeptSignature]
  private let documents: [KeptDocument]
  private let hasSetAside: Bool
  private let lastsAfterQuitting: Bool
  @Binding private var asksAboutWork: Bool
  private let finished: FinishedPlace
  private let finishedActions: FinishedActions
  private let onNewSignature: () -> Void
  private let onDeleteSignature: (KeptSignature.ID) -> Void
  private let onAskToForget: (KeptDocument.ID) -> Void
  private let onForget: (KeptDocument.ID) -> Void
  private let onOpen: (KeptDocument.ID) -> Void
  private let onTryAgain: (() -> Void)?
  private let onForgetSetAside: () -> Void
  private let onForgetEverything: () -> Void

  @Themed private var theme
  @State private var asking: Asking?
  /// What the documents are looked through for.
  @State private var sought = ""
  @Namespace private var space

  private struct Asking: Equatable {
    enum Thing: Equatable {
      case everything
      case setAside
      case document(KeptDocument.ID)
      case signature(KeptSignature.ID)
    }

    var request: ForgetRequest
    var thing: Thing
  }

  /// - Parameters:
  ///   - hasSetAside: Something is there that can't be opened any more. It has a row of its own.
  ///   - lastsAfterQuitting: False if everything kept is gone when the app quits, which it then says. What was saved
  ///     before can't be opened then, and can still be forgotten.
  ///   - asksAboutWork: Whether it is asked before earlier work on a PDF is shown.
  ///   - onAskToForget: Called when someone is asked about a document. It takes a moment to find out what else goes with
  ///     it, and the sheet says it as soon as `documents` does.
  ///   - onOpen: Opens a document that is listed, with the work on it.
  ///   - onTryAgain: Opens what was saved, if it can't be opened now and that may change.
  ///   - onForget: Called after the person has read what goes and agreed. Really delete it.
  public init(
    section: Binding<SettingsSection>, fields: Binding<[DetailField]>, signatures: [KeptSignature],
    documents: [KeptDocument], hasSetAside: Bool = false, lastsAfterQuitting: Bool = true,
    asksAboutWork: Binding<Bool> = .constant(true), finished: FinishedPlace = .notAsked,
    finishedActions: FinishedActions = FinishedActions(),
    onNewSignature: @escaping () -> Void,
    onDeleteSignature: @escaping (KeptSignature.ID) -> Void,
    onAskToForget: @escaping (KeptDocument.ID) -> Void = { _ in }, onForget: @escaping (KeptDocument.ID) -> Void,
    onForgetSetAside: @escaping () -> Void = {}, onForgetEverything: @escaping () -> Void,
    onOpen: @escaping (KeptDocument.ID) -> Void = { _ in }, onTryAgain: (() -> Void)? = nil
  ) {
    _section = section
    _fields = fields
    self.signatures = signatures
    self.documents = documents
    self.hasSetAside = hasSetAside
    self.lastsAfterQuitting = lastsAfterQuitting
    _asksAboutWork = asksAboutWork
    self.finished = finished
    self.finishedActions = finishedActions
    self.onNewSignature = onNewSignature
    self.onDeleteSignature = onDeleteSignature
    self.onAskToForget = onAskToForget
    self.onForget = onForget
    self.onForgetSetAside = onForgetSetAside
    self.onOpen = onOpen
    self.onTryAgain = onTryAgain
    self.onForgetEverything = onForgetEverything
  }

  public var body: some View {
    HStack(spacing: 0) {
      sections
        // Above the shadow of the paper, which would make the chosen one look dirty.
        .zIndex(1)
      ZStack(alignment: .topLeading) {
        Palette.paper.color
        page
          .padding(EdgeInsets(top: 34, leading: 36, bottom: 0, trailing: 36))
          .id(section)
          .transition(.opacity)
      }
      .environment(\.colorScheme, .light)
      .casting(CastShadow.page)
    }
    .disabled(asking != nil)
    .overlay {
      ZStack {
        if let asking {
          Veil { self.asking = nil }
            .transition(.opacity)
          ForgetSheet(request: request(asking)) {
            self.asking = nil
            switch asking.thing {
            case .everything: onForgetEverything()
            case .setAside: onForgetSetAside()
            case .document(let id): onForget(id)
            case .signature(let id): onDeleteSignature(id)
            }
          } onCancel: {
            self.asking = nil
          }
          .transition(theme.arrival(y: 8))
        }
      }
      .animation(theme.animation(.slip), value: asking)
    }
    .animation(theme.animation(.hover), value: section)
    .frame(width: Self.size.width)
    .frame(minHeight: Self.size.height, maxHeight: Self.highest)
    .background(Palette.desk.color)
  }

  private func request(_ asking: Asking) -> ForgetRequest {
    guard case .document(let id) = asking.thing else { return asking.request }
    return documents.first { $0.id == id }?.request ?? asking.request
  }

  private var sections: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(SettingsSection.allCases) { item in
        SectionButton(name: item.name, isOn: item == section, space: space) { section = item }
      }
      Spacer()
    }
    .padding(EdgeInsets(top: Measure.bar, leading: 12, bottom: 12, trailing: 12))
    .frame(width: 184)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.settings.settings)
  }

  @ViewBuilder private var page: some View {
    switch section {
    case .details: detailsPage
    case .signatures: signaturesPage
    case .kept: keptPage
    case .finished: finishedPage
    }
  }

  private var finishedPage: some View {
    let words = Words.current.finished
    return VStack(alignment: .leading, spacing: 24) {
      SheetHeading(title: words.title, detail: words.aboutFolder)
      WhereCopiesGo(place: finished, actions: finishedActions)
    }
  }

  private var detailsPage: some View {
    VStack(alignment: .leading, spacing: 24) {
      SheetHeading(
        title: Words.current.details.title,
        detail: lastsAfterQuitting ? Words.current.details.explanation : Words.current.details.forNowExplanation)
      list { DetailsEditor(fields: $fields).padding(.bottom, 24) }
    }
  }

  /// Everything in it ends where the page does, and the scroll bar lies in the room beside it.
  private func list(@ViewBuilder _ content: () -> some View) -> some View {
    MoreBelow(on: .paper, beside: Self.side) { content() }.padding(.trailing, -Self.side)
  }

  private static let side: CGFloat = 36

  private var signaturesPage: some View {
    let words = Words.current.signature
    let noneKept = lastsAfterQuitting ? words.noneKeptDetail : words.noneKeptForNowDetail
    return VStack(alignment: .leading, spacing: 24) {
      SheetHeading(
        title: Words.current.settings.signatures,
        detail: signatures.isEmpty ? noneKept : Words.current.settings.signaturesExplanation)
      if !signatures.isEmpty {
        ScrollView(.horizontal) {
          KeptSignatures(signatures: signatures, onUse: nil) { id in
            guard let kept = signatures.first(where: { $0.id == id }) else { return }
            asking = Asking(request: .signature(kept.strokes), thing: .signature(id))
          }
          .padding(8)
        }
        .scrollIndicators(.never)
        .padding(-8)
      }
      MarginButton(signatures.isEmpty ? words.first : words.new, kind: .outlineOnPaper, action: onNewSignature)
    }
  }

  /// Those that are called what somebody looks for.
  private var shown: [KeptDocument] {
    let sought = sought.trimmingCharacters(in: .whitespaces)
    guard isSearched, !sought.isEmpty else { return documents }
    return documents.filter { $0.name.localizedStandardContains(sought) }
  }
  /// Fewer are seen at a glance.
  private var isSearched: Bool { documents.count >= 12 }

  private var keptPage: some View {
    let words = Words.current.settings
    let details = fields.count { !$0.value.isEmpty }
    let canList = !documents.isEmpty || !signatures.isEmpty || details > 0
    // If nothing lasts, something was saved before that can't be listed, and that is what someone may want to be rid of.
    let isEmpty = !canList && !hasSetAside && lastsAfterQuitting
    let canForget = !isEmpty || finished.name != nil
    return VStack(alignment: .leading, spacing: 20) {
      SheetHeading(
        title: words.kept,
        detail: !lastsAfterQuitting
          ? words.keptForNowExplanation
          : documents.isEmpty && !hasSetAside ? words.nothingKeptDetail : words.keptExplanation)
      if !lastsAfterQuitting, let onTryAgain {
        MarginButton(Words.current.keeping.tryAgain, kind: .outlineOnPaper, action: onTryAgain)
      }
      if isSearched { SearchField(name: words.search, text: $sought) }
      list {
        LazyVStack(spacing: 0) {
          ForEach(shown) { document in
            KeptRow(
              name: document.name, detail: document.detail, help: words.forgetNamed(document.name),
              onOpen: { onOpen(document.id) }
            ) {
              asking = Asking(request: document.request, thing: .document(document.id))
              onAskToForget(document.id)
            }
            .transition(.opacity)
          }
          if shown.isEmpty, !documents.isEmpty {
            Text(words.noneFound)
              .font(theme.font(.body))
              .foregroundStyle(theme.paperSoft.color)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, 11)
          }
          if hasSetAside {
            KeptRow(name: words.setAside, detail: words.setAsideDetail, help: words.forgetSetAside) {
              asking = Asking(request: .setAside, thing: .setAside)
            }
            .transition(.opacity)
          }
        }
        .animation(theme.animation(.note), value: shown.map(\.id))
        .animation(theme.animation(.note), value: hasSetAside)
      }
      AgainChoice(asks: $asksAboutWork)
      HStack {
        Text(canList ? words.everythingSummary(documents.count, signatures.count, details) : "")
          .font(theme.font(.second).monospacedDigit())
          .foregroundStyle(theme.paperSoft.color)
        Spacer()
        MarginButton(words.forgetEverything, kind: .outlineOnPaper) {
          asking = Asking(
            request: .everything(
              documents: documents.count, signatures: signatures.count, details: details,
              open: documents.count(where: \.isOpen), hasSetAside: hasSetAside, isClosed: !lastsAfterQuitting,
              folder: finished.name),
            thing: .everything)
        }
        .disabled(!canForget)
      }
      .padding(.vertical, 15)
      .padding(.horizontal, Self.side)
      .background(Palette.paperFoot.color)
      .padding(.horizontal, -Self.side)
    }
  }
}

/// What can be done about where finished PDFs go.
public struct FinishedActions {
  public var show: () -> Void = {}
  /// Choose a folder in the Mac's own window.
  public var change: () -> Void = {}
  /// Copies go into the folder that was chosen, or into one that is chosen now.
  public var useFolder: () -> Void = {}
  public var chooseEachTime: () -> Void = {}

  public init() {}
}

/// What is asked in the settings, and under it the answers, one of which holds.
private struct SettingQuestion<Answers: View>: View {
  let title: String
  @ViewBuilder let answers: Answers
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title)
        .font(theme.font(.name))
        .foregroundStyle(Palette.ink.color)
        .accessibilityHidden(true)
      answers
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.top, 14)
    .overlay(alignment: .top) { theme.paperLine.color.frame(height: 1) }
  }
}

/// What happens when a PDF is opened again, under the list.
private struct AgainChoice: View {
  @Binding var asks: Bool

  var body: some View {
    let words = Words.current.again
    SettingQuestion(title: words.setting) {
      RadioRows(
        name: words.setting,
        rows: [.init(value: true, title: words.ask), .init(value: false, title: words.goOnAlways)],
        chosen: asks
      ) { asks = $0 }
    }
  }
}

/// Whether a copy goes into one folder or the person is asked each time, with the folder beside the first.
private struct WhereCopiesGo: View {
  let place: FinishedPlace
  let actions: FinishedActions
  @Themed private var theme

  private enum Way { case folder, eachTime }
  /// Nil until somebody has decided.
  private var way: Way? { place.isUsed ? .folder : place.asksEachTime ? .eachTime : nil }

  var body: some View {
    let words = Words.current.finished
    SettingQuestion(title: words.whenSaving) {
      RadioRows(
        name: words.whenSaving,
        rows: [.init(value: Way.folder, title: words.intoFolder), .init(value: .eachTime, title: words.askEachTime)],
        chosen: way
      ) {
        $0 == .folder ? actions.useFolder() : actions.chooseEachTime()
      } beside: { way in
        if way == .folder { buttons }
      } under: { way in
        if way == .folder { folder }
      }
      if way == nil { note(words.notAsked).padding(.top, 6) }
    }
  }

  @ViewBuilder private var folder: some View {
    let words = Words.current.finished
    let name = place.folder.map { words.place($0.name, $0.parent) } ?? words.noFolder
    let isLost = place.folder?.isThere == false
    note(name, isLost: isLost).lineLimit(1).truncationMode(.middle).help(name)
    if isLost { note(words.folderIsGone, isLost: true).fixedSize(horizontal: false, vertical: true) }
  }

  @ViewBuilder private var buttons: some View {
    let words = Words.current.finished
    if let folder = place.folder {
      MarginButton(words.show, kind: .outlineOnPaper, size: .small, action: actions.show).disabled(!folder.isThere)
        .fixedSize()
    }
    MarginButton(
      place.folder == nil ? words.choose : words.chooseAnother, kind: .outlineOnPaper, size: .small,
      action: actions.change
    )
    .fixedSize()
  }

  private func note(_ words: String, isLost: Bool = false) -> some View {
    Text(words)
      .font(theme.font(.second))
      .foregroundStyle((isLost ? Palette.marginRust : theme.paperSoft).color)
      .padding(.bottom, 2)
  }
}

/// Finds a document by its name.
private struct SearchField: View {
  let name: String
  @Binding var text: String
  @Themed private var theme
  @FocusState private var isFocused: Bool

  var body: some View {
    HStack(spacing: 7) {
      Icon(.find, size: 15).foregroundStyle(theme.paperSoft.color)
      TextField("", text: $text)
        .textFieldStyle(.plain)
        .font(theme.font(.body))
        .foregroundStyle(Palette.ink.color)
        .tint(Palette.find.color)
        .focused($isFocused)
        .accessibilityLabel(name)
        .background(alignment: .leading) {
          if text.isEmpty {
            Text(name).font(theme.font(.body)).foregroundStyle(theme.paperSoft.color).accessibilityHidden(true)
          }
        }
        .onExitCommand { text = "" }
    }
    .padding(.horizontal, 9)
    .frame(height: theme.grown(32))
    .background {
      let shape = RoundedRectangle.rounded(Corner.large)
      shape.fill(Tint.white.color)
      shape.strokeBorder((isFocused ? Palette.find : theme.signatureLine).color, lineWidth: isFocused ? 1.5 : 1)
    }
    .contentShape(Rectangle())
    .onTapGesture { isFocused = true }
  }
}

/// The name of a page, in the column beside it.
struct SectionButton: View {
  let name: String
  let isOn: Bool
  let space: Namespace.ID
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    QuietButton(
      name: name, help: "", size: CGSize(width: 160, height: 34), corner: Corner.large, action: action
    ) {
      Text(name)
        .font(theme.font(.tool))
        .foregroundStyle((isOn ? Tint.white : theme.toolText).color)
        .padding(.horizontal, 12)
        .frame(width: 160, height: 34, alignment: .leading)
        .background {
          if isOn {
            RoundedRectangle.rounded(Corner.large)
              .fill(
                LinearGradient(
                  colors: [Palette.plate.color, Palette.plateFoot.color], startPoint: .top, endPoint: .bottom)
              )
              .matchedGeometryEffect(id: "section", in: space)
          }
        }
    }
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct KeptRow: View {
  let name: String
  let detail: String
  /// What the word at its right does, for VoiceOver.
  let help: String
  /// Nil for what can't be opened.
  var onOpen: (() -> Void)?
  let onForget: () -> Void
  @Themed private var theme

  /// Its ground reaches a little further than its words, which begin where the heading begins.
  private static let reach: CGFloat = 8

  var body: some View {
    let words = Words.current.settings
    HStack(spacing: 8) {
      if let onOpen {
        Button(action: onOpen) { lines }
          .buttonStyle(RowStyle())
          .focusEffectDisabled()
          .accessibilityHint(words.openHint)
          .padding(.leading, -Self.reach)
      } else {
        lines.padding(.leading, -Self.reach).accessibilityElement(children: .combine)
      }
      Button(words.forget, action: onForget)
        .buttonStyle(ForgetStyle())
        .focusEffectDisabled()
        .accessibilityLabel(help)
    }
    .padding(.vertical, 5)
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
  }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(name)
        .font(theme.font(.name))
        .foregroundStyle(Palette.ink.color)
        .lineLimit(1)
        .truncationMode(.middle)
        .help(name)
      Text(detail)
        .font(theme.font(.second))
        .foregroundStyle(theme.paperSoft.color)
        .lineLimit(1)
    }
    .padding(.horizontal, Self.reach)
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A whole row on paper that is pressed.
private struct RowStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Face(label: configuration.label, isPressed: configuration.isPressed)
  }

  private struct Face<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Themed private var theme
    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    var body: some View {
      label
        .background {
          RoundedRectangle.rounded(Corner.small)
            .fill(theme.wash(Palette.deep, isPressed ? 0.1 : 0.06, on: Palette.paper))
            .opacity(isHovered || isPressed ? 1 : 0)
        }
        .focusRing(isFocused, corner: Corner.small, on: .paper)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(theme.animation(.hover), value: isHovered)
    }
  }
}

/// A quiet word at the end of a row. What it does is asked about first.
private struct ForgetStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Face(label: configuration.label, isPressed: configuration.isPressed)
  }

  private struct Face<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Themed private var theme
    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    var body: some View {
      label
        .font(.system(size: 12 * theme.textScale, weight: .semibold))
        .foregroundStyle((isHovered || isPressed ? Palette.ink : theme.margin.link).color)
        .padding(.horizontal, 8)
        .frame(height: theme.grown(Measure.press))
        .background {
          RoundedRectangle.rounded(Corner.small)
            .fill(theme.wash(Palette.deep, isPressed ? 0.12 : 0.08, on: Palette.paper))
            .opacity(isHovered || isPressed ? 1 : 0)
        }
        .focusRing(isFocused, corner: Corner.small, on: .paper)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .animation(theme.animation(.hover), value: isHovered)
        // The word ends where everything ends.
        .padding(.trailing, -8)
    }
  }
}
