import SwiftUI

/// Work on one document that is saved on this Mac.
public struct KeptDocument: Identifiable, Equatable, Sendable {
  public let id: String
  public var name: String
  /// When and how much: *Sent on Tuesday, two details blacked out*.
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
  case details, signatures, kept

  public var id: Self { self }

  var name: String {
    let words = Words.current.settings
    return switch self {
    case .details: words.details
    case .signatures: words.signatures
    case .kept: words.kept
    }
  }
}

/// Where finished PDFs go, as the settings show it.
public enum FinishedPlace: Equatable, Sendable {
  case notAsked, eachTime
  /// - Parameters:
  ///   - parent: The folder it is in.
  ///   - isThere: False if it can't be found now.
  case folder(name: String, parent: String, isThere: Bool = true)

  var name: String? { if case .folder(let name, _, _) = self { name } else { nil } }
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
          KeptSignatures(signatures: signatures, onUse: nil) {
            asking = Asking(request: .signature, thing: .signature($0))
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
      VStack(spacing: 14) {
        AgainRow(asks: $asksAboutWork)
        FinishedRow(place: finished, actions: finishedActions)
      }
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
  public var change: () -> Void = {}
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

/// Where finished PDFs go, in one line above the foot.
private struct FinishedRow: View {
  let place: FinishedPlace
  let actions: FinishedActions

  var body: some View {
    let words = Words.current.finished
    SettingRow(title: words.title, detail: detail, isLost: isLost) {
      if case .folder(_, _, let isThere) = place {
        MarginButton(words.show, kind: .outlineOnPaper, size: .small, action: actions.show).disabled(!isThere)
      }
      MarginButton(
        place.name == nil ? words.choose : words.change, kind: .outlineOnPaper, size: .small, action: actions.change)
      if place != .eachTime {
        MarginButton(words.eachTime, kind: .outlineOnPaper, size: .small, action: actions.chooseEachTime)
      }
    }
  }

  private var isLost: Bool { if case .folder(_, _, isThere: false) = place { true } else { false } }

  private var detail: String {
    let words = Words.current.finished
    return switch place {
    case .notAsked: words.notAsked
    case .eachTime: words.chosenEachTime
    case .folder(let name, _, isThere: false): words.gone(name).title
    case .folder(let name, let parent, _): words.place(name, parent)
    }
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
