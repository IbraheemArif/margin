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
  public static let size = CGSize(width: 760, height: 540)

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
  private let onForgetSetAside: () -> Void
  private let onForgetEverything: () -> Void

  @Themed private var theme
  @State private var asking: Asking?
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
  ///   - onForget: Called after the person has read what goes and agreed. Really delete it.
  public init(
    section: Binding<SettingsSection>, fields: Binding<[DetailField]>, signatures: [KeptSignature],
    documents: [KeptDocument], hasSetAside: Bool = false, lastsAfterQuitting: Bool = true,
    asksAboutWork: Binding<Bool> = .constant(true), finished: FinishedPlace = .notAsked,
    finishedActions: FinishedActions = FinishedActions(),
    onNewSignature: @escaping () -> Void,
    onDeleteSignature: @escaping (KeptSignature.ID) -> Void,
    onAskToForget: @escaping (KeptDocument.ID) -> Void = { _ in }, onForget: @escaping (KeptDocument.ID) -> Void,
    onForgetSetAside: @escaping () -> Void = {}, onForgetEverything: @escaping () -> Void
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
    .frame(width: Self.size.width, height: Self.size.height)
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
      VStack(spacing: 14) {
        FolderRow(place: finished, actions: finishedActions)
        UsingRow(place: finished, actions: finishedActions)
      }
    }
  }

  private var detailsPage: some View {
    VStack(alignment: .leading, spacing: 24) {
      SheetHeading(
        title: Words.current.details.title,
        detail: lastsAfterQuitting ? Words.current.details.explanation : Words.current.details.forNowExplanation)
      ScrollView {
        DetailsEditor(fields: $fields).padding(.bottom, 24)
      }
      .scrollIndicators(.automatic)
    }
  }

  private var signaturesPage: some View {
    let words = Words.current.signature
    let noneKept = lastsAfterQuitting ? words.noneKeptDetail : words.noneKeptForNowDetail
    return VStack(alignment: .leading, spacing: 24) {
      SheetHeading(
        title: signatures.isEmpty ? words.noneKept : Words.current.settings.signatures,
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
      MarginButton(words.new, kind: .outlineOnPaper, action: onNewSignature)
    }
  }

  private var keptPage: some View {
    let words = Words.current.settings
    let details = fields.count { !$0.value.isEmpty }
    let canList = !documents.isEmpty || !signatures.isEmpty || details > 0
    // If nothing lasts, something was saved before that can't be listed, and that is what someone may want to be rid of.
    let isEmpty = !canList && !hasSetAside && lastsAfterQuitting
    let canForget = !isEmpty || finished.name != nil
    return VStack(alignment: .leading, spacing: 20) {
      SheetHeading(
        title: isEmpty ? words.nothingKept : words.kept,
        detail: !lastsAfterQuitting
          ? words.keptForNowExplanation : documents.isEmpty ? words.nothingKeptDetail : words.keptExplanation)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(documents) { document in
            KeptRow(name: document.name, detail: document.detail, help: words.forgetNamed(document.name)) {
              asking = Asking(request: document.request, thing: .document(document.id))
              onAskToForget(document.id)
            }
            .transition(.opacity)
          }
          if hasSetAside {
            KeptRow(name: words.setAside, detail: words.setAsideDetail, help: words.forgetSetAside) {
              asking = Asking(request: .setAside, thing: .setAside)
            }
            .transition(.opacity)
          }
        }
        .animation(theme.animation(.note), value: documents.map(\.id))
        .animation(theme.animation(.note), value: hasSetAside)
      }
      .scrollIndicators(.automatic)
      AgainRow(asks: $asksAboutWork)
      HStack {
        Text(canList || isEmpty ? words.everythingSummary(documents.count, signatures.count, details) : "")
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
      .padding(.horizontal, 36)
      .background(Palette.paperFoot.color)
      .padding(.horizontal, -36)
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

/// What happens when a PDF is opened again, in one line under the list.
private struct AgainRow: View {
  @Binding var asks: Bool

  var body: some View {
    let words = Words.current.again
    SettingRow(title: words.setting, detail: words.settingMeans) {
      choice(words.ask, true)
      choice(words.goOn, false)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.setting)
  }

  private func choice(_ name: String, _ asks: Bool) -> some View {
    MarginButton(name, kind: self.asks == asks ? .deep : .outlineOnPaper, size: .small) { self.asks = asks }
      .accessibilityAddTraits(self.asks == asks ? .isSelected : [])
  }
}

/// A title with a few soft words under it, and what can be pressed at its right.
private struct SettingRow<Controls: View>: View {
  let title: String
  let detail: String
  var isLost = false
  @ViewBuilder let controls: Controls
  @Themed private var theme

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(theme.font(.name))
          .foregroundStyle(Palette.ink.color)
          .lineLimit(1)
        Text(detail)
          .font(theme.font(.second))
          .foregroundStyle((isLost ? Palette.pencil : theme.paperSoft).color)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(detail)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: 8)
      controls
    }
    .padding(.top, 14)
    .padding(.trailing, 2)
    .overlay(alignment: .top) { theme.paperLine.color.frame(height: 1) }
  }
}

/// The folder that finished PDFs go to, with its place, and what can be done with it.
private struct FolderRow: View {
  let place: FinishedPlace
  let actions: FinishedActions

  var body: some View {
    let words = Words.current.finished
    SettingRow(title: place.folder?.name ?? words.noFolder, detail: detail, isLost: isLost) {
      if let folder = place.folder {
        MarginButton(words.show, kind: .outlineOnPaper, size: .small, action: actions.show).disabled(!folder.isThere)
      }
      MarginButton(
        place.folder == nil ? words.choose : words.chooseAnother, kind: .outlineOnPaper, size: .small,
        action: actions.change)
    }
  }

  private var isLost: Bool { place.folder?.isThere == false }

  private var detail: String {
    let words = Words.current.finished
    guard let folder = place.folder else { return place.asksEachTime ? words.chosenEachTime : words.notAsked }
    return folder.isThere ? words.place(folder.parent) : words.gone(folder.name).title
  }
}

/// Whether a copy goes into the folder at once, or the person is asked each time.
private struct UsingRow: View {
  let place: FinishedPlace
  let actions: FinishedActions

  var body: some View {
    let words = Words.current.finished
    let detail =
      place.isUsed
      ? words.intoFolderMeans(place.folder?.name ?? "") : place.asksEachTime ? words.askMeans : words.notAskedShort
    SettingRow(title: words.whenSaving, detail: detail) {
      choice(words.intoFolder, isOn: place.isUsed, actions.useFolder)
      choice(words.askEachTime, isOn: place.asksEachTime, actions.chooseEachTime)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(words.whenSaving)
  }

  private func choice(_ name: String, isOn: Bool, _ action: @escaping () -> Void) -> some View {
    MarginButton(name, kind: isOn ? .deep : .outlineOnPaper, size: .small, action: action)
      .accessibilityAddTraits(isOn ? .isSelected : [])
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
        .foregroundStyle((isOn ? Palette.ink : theme.toolText).color)
        .padding(.horizontal, 12)
        .frame(width: 160, height: 34, alignment: .leading)
        .background {
          if isOn {
            RoundedRectangle.rounded(Corner.large)
              .fill(Palette.cream.color)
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
  /// What the button does, for VoiceOver.
  let help: String
  let onForget: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.settings
    HStack(spacing: 16) {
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
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      MarginButton(words.forget, kind: .outlineOnPaper, size: .small, action: onForget)
        .accessibilityLabel(help)
    }
    .padding(.vertical, 11)
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
    .padding(.trailing, 2)
  }
}
