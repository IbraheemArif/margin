import SwiftUI

/// Work on one document that is kept on this Mac.
public struct KeptDocument: Identifiable, Equatable, Sendable {
  public let id: String
  public var name: String
  /// When and how much: *Sent on Tuesday, two details held back*.
  public var detail: String
  /// A window shows it, and would close it if it were forgotten.
  public var isOpen: Bool

  public init(id: String, name: String, detail: String, isOpen: Bool = false) {
    self.id = id
    self.name = name
    self.detail = detail
    self.isOpen = isOpen
  }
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

/// The settings: the person's details, their signatures, and what is kept on this Mac.
public struct SettingsView: View {
  public static let size = CGSize(width: 760, height: 540)

  @Binding private var section: SettingsSection
  @Binding private var fields: [DetailField]
  private let signatures: [KeptSignature]
  private let documents: [KeptDocument]
  private let lastsAfterQuitting: Bool
  private let onNewSignature: () -> Void
  private let onDeleteSignature: (KeptSignature.ID) -> Void
  private let onForget: (KeptDocument.ID) -> Void
  private let onForgetEverything: () -> Void

  @Themed private var theme
  @State private var asking: Asking?
  @Namespace private var space

  private struct Asking: Equatable {
    enum Thing: Equatable {
      case everything
      case document(KeptDocument.ID)
      case signature(KeptSignature.ID)
    }

    var request: ForgetRequest
    var thing: Thing
  }

  /// - Parameters:
  ///   - lastsAfterQuitting: False if everything kept is gone when the app quits, which it then says.
  ///   - onForget: Called after the person has read what goes and agreed. Really delete it.
  public init(
    section: Binding<SettingsSection>, fields: Binding<[DetailField]>, signatures: [KeptSignature],
    documents: [KeptDocument], lastsAfterQuitting: Bool = true, onNewSignature: @escaping () -> Void,
    onDeleteSignature: @escaping (KeptSignature.ID) -> Void, onForget: @escaping (KeptDocument.ID) -> Void,
    onForgetEverything: @escaping () -> Void
  ) {
    _section = section
    _fields = fields
    self.signatures = signatures
    self.documents = documents
    self.lastsAfterQuitting = lastsAfterQuitting
    self.onNewSignature = onNewSignature
    self.onDeleteSignature = onDeleteSignature
    self.onForget = onForget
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
          ForgetSheet(request: asking.request) {
            self.asking = nil
            switch asking.thing {
            case .everything: onForgetEverything()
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
      DetailsEditor(fields: $fields)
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
    let isEmpty = documents.isEmpty && signatures.isEmpty && details == 0
    return VStack(alignment: .leading, spacing: 20) {
      SheetHeading(
        title: isEmpty ? words.nothingKept : words.kept,
        detail: !lastsAfterQuitting
          ? words.keptForNowExplanation : documents.isEmpty ? words.nothingKeptDetail : words.keptExplanation)
      ScrollView {
        LazyVStack(spacing: 0) {
          ForEach(documents) { document in
            KeptRow(document: document) {
              asking = Asking(
                request: .document(name: document.name, isOpen: document.isOpen), thing: .document(document.id))
            }
            .transition(.opacity)
          }
        }
        .animation(theme.animation(.note), value: documents.map(\.id))
      }
      .scrollIndicators(.automatic)
      HStack {
        Text(words.everythingSummary(documents.count, signatures.count, details))
          .font(theme.font(.second).monospacedDigit())
          .foregroundStyle(theme.paperSoft.color)
        Spacer()
        MarginButton(words.forgetEverything, kind: .outlineOnPaper) {
          asking = Asking(
            request: .everything(
              documents: documents.count, signatures: signatures.count, details: details,
              open: documents.count(where: \.isOpen)), thing: .everything)
        }
        .disabled(isEmpty)
      }
      .padding(.vertical, 15)
      .padding(.horizontal, 36)
      .background(Palette.paperFoot.color)
      .padding(.horizontal, -36)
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
            RoundedRectangle(cornerRadius: Corner.large, style: .circular)
              .fill(Palette.cream.color)
              .matchedGeometryEffect(id: "section", in: space)
          }
        }
    }
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

private struct KeptRow: View {
  let document: KeptDocument
  let onForget: () -> Void
  @Themed private var theme

  var body: some View {
    let words = Words.current.settings
    HStack(spacing: 16) {
      VStack(alignment: .leading, spacing: 2) {
        Text(document.name)
          .font(theme.font(.name))
          .foregroundStyle(Palette.ink.color)
          .lineLimit(1)
          .truncationMode(.middle)
          .help(document.name)
        Text(document.detail)
          .font(theme.font(.second))
          .foregroundStyle(theme.paperSoft.color)
          .lineLimit(1)
      }
      .accessibilityElement(children: .combine)
      Spacer(minLength: 0)
      MarginButton(words.forget, kind: .outlineOnPaper, size: .small, action: onForget)
        .accessibilityLabel(words.forgetNamed(document.name))
    }
    .padding(.vertical, 11)
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
    .padding(.trailing, 2)
  }
}
