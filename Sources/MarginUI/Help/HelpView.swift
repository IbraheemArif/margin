import SwiftUI

/// Something that can be done with a key, as the help lists it.
public struct HelpKey: Identifiable, Equatable, Sendable {
  public var name: String
  /// As the menus write it: *⇧⌘S*.
  public var key: String

  public var id: String { name + key }

  public init(_ name: String, _ key: String) {
    self.name = name
    self.key = key
  }
}

public struct HelpKeyGroup: Identifiable, Equatable, Sendable {
  public var name: String
  public var keys: [HelpKey]

  public var id: String { name }

  public init(_ name: String, _ keys: [HelpKey]) {
    self.name = name
    self.keys = keys
  }
}

public enum HelpSection: String, CaseIterable, Identifiable, Sendable {
  case tools, pages, margin, sending, keys

  public var id: Self { self }

  var words: Words.Help.Page {
    let words = Words.current.help
    return switch self {
    case .tools: words.tools
    case .pages: words.pages
    case .margin: words.margin
    case .sending: words.sending
    case .keys: words.keys
    }
  }
}

/// What the app can do, on a few short pages.
public struct HelpView: View {
  public static let size = CGSize(width: 760, height: 560)

  @Binding private var section: HelpSection
  private let keys: [HelpKeyGroup]
  private let onReport: (() -> Void)?

  @Themed private var theme
  @Namespace private var space

  /// - Parameters:
  ///   - keys: Every key in the menu bar, by menu. The ones that are in no menu are added here.
  ///   - onReport: Nil if nobody knows where to.
  public init(section: Binding<HelpSection>, keys: [HelpKeyGroup], onReport: (() -> Void)?) {
    _section = section
    self.keys = keys
    self.onReport = onReport
  }

  public var body: some View {
    HStack(spacing: 0) {
      sections
        .zIndex(1)
      VStack(spacing: 0) {
        page
          .id(section)
          .transition(.opacity)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        if let onReport { foot(onReport) }
      }
      .background(Palette.paper.color)
      .environment(\.colorScheme, .light)
      .casting(CastShadow.page)
    }
    .animation(theme.animation(.hover), value: section)
    .frame(width: Self.size.width, height: Self.size.height)
    .background(Palette.desk.color)
  }

  private var sections: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(HelpSection.allCases) { item in
        SectionButton(name: item.words.name, isOn: item == section, space: space) { section = item }
      }
      Spacer()
    }
    .padding(EdgeInsets(top: Measure.bar, leading: 12, bottom: 12, trailing: 12))
    .frame(width: 184)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Words.current.help.help)
  }

  private var page: some View {
    VStack(alignment: .leading, spacing: 0) {
      SheetHeading(title: section.words.title, detail: section.words.explanation)
        .padding(EdgeInsets(top: 34, leading: 36, bottom: 18, trailing: 36))
      // A list of keys is longer than the window, and larger text makes every page longer.
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          switch section {
          case .tools:
            ForEach(Self.places, id: \.self) { HelpToolRow(place: $0) }
          case .pages, .margin, .sending:
            ForEach(section.words.parts, id: \.name) { PartRow(part: $0) }
          case .keys:
            ForEach(allKeys) { KeyList(group: $0) }
          }
        }
        .padding(EdgeInsets(top: 0, leading: 36, bottom: 24, trailing: 36))
        .background(alignment: .top) {
          if section != .keys { theme.paperLine.color.frame(height: 1).padding(.horizontal, 36) }
        }
      }
      .scrollIndicators(section == .keys ? .automatic : .never)
    }
  }

  /// Select comes last: it is what is in hand when nothing else is.
  private static let places = ToolbarPlace.all.dropFirst() + ToolbarPlace.all.prefix(1)

  private var allKeys: [HelpKeyGroup] {
    let words = Words.current.help
    let tools = ToolbarTool.allCases.compactMap { tool in
      tool.key.map { HelpKey(tool.name, String($0).uppercased()) }
    }
    return [HelpKeyGroup(words.tools.name, tools + words.toolKeys)] + words.otherKeys + keys
  }

  private func foot(_ onReport: @escaping () -> Void) -> some View {
    let words = Words.current.help
    return HStack(spacing: 16) {
      Text(words.reportExplanation)
        .font(theme.font(.second))
        .foregroundStyle(theme.paperSoft.color)
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      MarginButton(words.report, kind: .outlineOnPaper, action: onReport)
    }
    .padding(.vertical, 14)
    .padding(.horizontal, 36)
    .background(Palette.paperFoot.color)
  }
}

/// A name, a sentence or two, and a line under them.
private struct HelpRow<Leading: View, Trailing: View>: View {
  let name: String
  let text: String
  @ViewBuilder let leading: Leading
  @ViewBuilder let trailing: Trailing
  @Themed private var theme

  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      leading
      VStack(alignment: .leading, spacing: 3) {
        Text(name)
          .font(theme.font(.name))
          .foregroundStyle(Palette.ink.color)
        Text(text)
          .font(.system(size: 12.5 * theme.textScale))
          .foregroundStyle(theme.paperSoft.color)
          .lineSpacing(2.5)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      trailing
    }
    .padding(.vertical, 11)
    .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
  }
}

private struct HelpToolRow: View {
  let place: ToolbarPlace

  var body: some View {
    let words = Words.current
    let (about, letter) =
      switch place {
      case .tool(let tool): (words.help.about(tool), tool.key)
      case .yours: (words.help.aboutYours, nil)
      case .pickPages: (words.help.aboutPicking, nil)
      case .numbers: (words.help.aboutNumbers, nil)
      case .watermark: (words.help.aboutWatermark, nil)
      case .further: (place.help, nil)
      }
    let key = letter.map { String($0).uppercased() }
    HelpRow(name: place.name, text: about) {
      Icon(place.icon, size: 20).foregroundStyle(Palette.ink.color)
    } trailing: {
      if let key { KeyCap(key: key) }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(place.name). \(about)")
    .accessibilityValue(key.map(words.help.spoken) ?? "")
    .accessibilityAddTraits(.isStaticText)
  }
}

private struct PartRow: View {
  let part: Words.Help.Part

  var body: some View {
    HelpRow(name: part.name, text: part.text) {
      EmptyView()
    } trailing: {
      EmptyView()
    }
    .accessibilityElement(children: .combine)
  }
}

private struct KeyList: View {
  let group: HelpKeyGroup
  @Themed private var theme

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(group.name)
        .font(theme.font(.name))
        .foregroundStyle(Palette.ink.color)
        .padding(.bottom, 8)
        .accessibilityAddTraits(.isHeader)
      theme.paperLine.color.frame(height: 1)
      ForEach(group.keys) { key in
        HStack(spacing: 16) {
          Text(key.name)
            .font(theme.font(.body))
            .foregroundStyle(theme.paperSoft.color)
          Spacer(minLength: 0)
          Text(key.key)
            .font(theme.font(.value))
            .foregroundStyle(Palette.ink.color)
        }
        .frame(minHeight: theme.line(30))
        .overlay(alignment: .bottom) { theme.paperLine.color.frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(key.name)
        .accessibilityValue(Words.current.help.spoken(key.key))
        .accessibilityAddTraits(.isStaticText)
      }
    }
    .padding(.bottom, 24)
  }
}

/// The letter of a tool, as it is on its key.
private struct KeyCap: View {
  let key: String
  @Themed private var theme

  var body: some View {
    let shape = RoundedRectangle.rounded(Corner.small)
    Text(key)
      .font(theme.font(.button))
      .foregroundStyle(Palette.ink.color)
      .frame(width: theme.line(26), height: theme.line(26))
      .overlay { shape.strokeBorder(theme.paperOutline.color, lineWidth: 1) }
      .accessibilityHidden(true)
  }
}
