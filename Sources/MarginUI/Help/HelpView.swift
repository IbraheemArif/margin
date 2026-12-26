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
  /// As it opens, and as small as it can be made.
  public static let size = CGSize(width: 760, height: 680)
  public static let smallest = CGSize(width: 760, height: 560)

  @Binding private var section: HelpSection
  private let keys: [HelpKeyGroup]
  private let onPractice: (() -> Void)?
  private let onReport: (() -> Void)?

  @Themed private var theme
  @Namespace private var space
  @State private var letters = ""
  @FocusState private var isFinding: Bool

  /// - Parameters:
  ///   - keys: Every key in the menu bar, by menu. The ones that are in no menu are added here.
  ///   - onPractice: Opens the form that isn't real.
  ///   - onReport: Nil if nobody knows where to.
  public init(
    section: Binding<HelpSection>, keys: [HelpKeyGroup], onPractice: (() -> Void)? = nil, onReport: (() -> Void)?
  ) {
    _section = section
    self.keys = keys
    self.onPractice = onPractice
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
        if onPractice != nil || onReport != nil { foot }
      }
      .background(Palette.paper.color)
      .environment(\.colorScheme, .light)
      .casting(CastShadow.page)
    }
    .animation(theme.animation(.hover), value: section)
    .frame(
      minWidth: Self.smallest.width, maxWidth: .infinity, minHeight: Self.smallest.height, maxHeight: .infinity
    )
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
      if section == .keys { finding }
      HelpList {
        VStack(alignment: .leading, spacing: 0) {
          switch section {
          case .tools:
            ForEach(Array(ToolbarPlace.groups.enumerated()), id: \.offset) { index, group in
              ForEach(group, id: \.self) { HelpToolRow(place: $0) }
              // A little more room between one group and the next, as in the toolbar.
              if index < ToolbarPlace.groups.count - 1 { Color.clear.frame(height: 14) }
            }
          case .pages, .margin, .sending:
            ForEach(section.words.parts, id: \.name) { PartRow(part: $0) }
          case .keys:
            let groups = HelpKeyGroup.having(letters, in: allKeys)
            ForEach(groups) { KeyList(group: $0) }
            if groups.isEmpty {
              Text(Words.current.help.noKey(letters))
                .font(theme.font(.body))
                .foregroundStyle(theme.paperSoft.color)
                .padding(.top, 4)
            }
          }
        }
        .padding(EdgeInsets(top: 0, leading: 36, bottom: 24, trailing: 36))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
          if section != .keys { theme.paperLine.color.frame(height: 1).padding(.horizontal, 36) }
        }
      }
    }
  }

  private var finding: some View {
    TextField(
      Words.current.help.findKey, text: $letters,
      prompt: Text(Words.current.help.findKey).foregroundStyle(theme.paperSoft.color)
    )
    .textFieldStyle(.plain)
    .font(theme.font(.body))
    .foregroundStyle(Palette.ink.color)
    .tint(Palette.find.color)
    .focused($isFinding)
    .accessibilityLabel(Words.current.help.findKey)
    .onExitCommand { if letters.isEmpty { isFinding = false } else { letters = "" } }
    .padding(.horizontal, 10)
    .frame(height: theme.grown(32))
    .overlay {
      RoundedRectangle.rounded(Corner.large)
        .strokeBorder((theme.increasesContrast ? theme.paperOutline : Palette.signatureLine).color, lineWidth: 1)
        .allowsHitTesting(false)
    }
    .focusRing(isFinding, corner: Corner.large, on: .paper)
    .frame(maxWidth: 260)
    .padding(EdgeInsets(top: 0, leading: 36, bottom: 18, trailing: 36))
    .onAppear { isFinding = true }
  }

  private var allKeys: [HelpKeyGroup] {
    let words = Words.current.help
    let tools = ToolbarTool.allCases.compactMap { tool in
      tool.key.map { HelpKey(tool.name, String($0).uppercased()) }
    }
    return [HelpKeyGroup(words.tools.name, tools + words.toolKeys)] + words.otherKeys + keys
  }

  private var foot: some View {
    let words = Words.current.help
    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        if let onPractice { MarginButton(words.practice, kind: .outlineOnPaper, action: onPractice) }
        if let onReport { MarginButton(words.report, kind: .outlineOnPaper, action: onReport) }
      }
      if onReport != nil {
        Text(words.reportExplanation)
          .font(theme.font(.second))
          .foregroundStyle(theme.paperSoft.color)
          .lineSpacing(2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 14)
    .padding(.horizontal, 36)
    .background(Palette.paperFoot.color)
  }
}

extension HelpKeyGroup {
  /// Those with these letters in what they do, or in the name of the key: *delete*, *tab*.
  static func having(_ letters: String, in groups: [HelpKeyGroup]) -> [HelpKeyGroup] {
    let letters = letters.trimmingCharacters(in: .whitespaces)
    guard !letters.isEmpty else { return groups }
    return groups.compactMap { group in
      let keys = group.keys.filter {
        $0.name.localizedStandardContains(letters) || $0.key.localizedStandardContains(letters)
          || Words.current.help.spoken($0.key).localizedStandardContains(letters)
      }
      return keys.isEmpty ? nil : HelpKeyGroup(group.name, keys)
    }
  }
}

private enum HelpPlace: Hashable {
  case list, end
}

/// A page of the help that is scrolled. While something lies under what is seen it fades out there, and says so.
private struct HelpList<Content: View>: View {
  @ViewBuilder let content: Content
  @Themed private var theme
  @State private var hasMore = false

  var body: some View {
    GeometryReader { room in
      ScrollViewReader { proxy in
        ScrollView {
          VStack(spacing: 0) {
            content
            Color.clear.frame(height: 0).id(HelpPlace.end)
          }
          .onGeometryChange(for: Bool.self) { [height = room.size.height] in
            $0.frame(in: .named(HelpPlace.list)).maxY > height + 24
          } action: {
            hasMore = $0
          }
        }
        .scrollIndicators(.automatic)
        .coordinateSpace(.named(HelpPlace.list))
        .overlay(alignment: .bottom) {
          if hasMore { more { proxy.scrollTo(HelpPlace.end, anchor: .bottom) }.transition(.opacity) }
        }
        .animation(theme.animation(.hover), value: hasMore)
      }
    }
  }

  private func more(_ onGo: @escaping () -> Void) -> some View {
    VStack(spacing: 0) {
      LinearGradient(
        colors: [Palette.paper.opacity(0).color, Palette.paper.color], startPoint: .top, endPoint: .bottom
      )
      .frame(height: 18)
      .allowsHitTesting(false)
      Button {
        withAnimation(theme.reducesMotion ? nil : theme.movement(.travel), onGo)
      } label: {
        HStack(spacing: 5) {
          Text(Words.current.help.more)
          Icon(.next, size: 12)
        }
        .font(.system(size: 12 * theme.textScale, weight: .semibold))
        .foregroundStyle(theme.paperSoft.color)
        .frame(maxWidth: .infinity, minHeight: Measure.press)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .background(Palette.paper.color)
    }
    // The bar at the right stays free.
    .padding(.trailing, 16)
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
          written(key.key)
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

extension KeyList {
  /// Some signs aren't printed on every keyboard, so those keys have their name and then the sign.
  private func written(_ key: String) -> Text {
    guard key.contains(where: "⇥↩⌫".contains) else { return Text(key) }
    return Text(Words.current.help.spoken(key)) + Text("  " + key).foregroundStyle(theme.paperSoft.color)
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
      .overlay { shape.strokeBorder(theme.keyOutline.color, lineWidth: 1) }
      .accessibilityHidden(true)
  }
}
