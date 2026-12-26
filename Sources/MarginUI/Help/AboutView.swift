import SwiftUI

/// What this app is, which version, and on what terms.
public struct AboutView: View {
  public static let size = CGSize(width: 420, height: 492)

  private let name: String
  private let version: String
  private let day: String?
  private let icon: Image?
  private let licence: String?
  private let onSource: (() -> Void)?
  private let onNewer: (() -> Void)?

  @Themed private var theme
  @State private var isReading: Bool

  /// - Parameters:
  ///   - day: When the version was released. The app has no network and can't say that there is a newer one, so this is
  ///     what one can go by.
  ///   - licence: The whole licence of the font, which goes wherever the font goes.
  ///   - onSource: Nil if nobody knows where it is.
  ///   - onNewer: Shows all versions in the browser. Nil if nobody knows where they are.
  public init(
    name: String, version: String, day: String?, icon: Image?, licence: String?, onSource: (() -> Void)?,
    onNewer: (() -> Void)? = nil
  ) {
    self.init(
      name: name, version: version, day: day, icon: icon, licence: licence, isReading: false, onSource: onSource,
      onNewer: onNewer)
  }

  package init(
    name: String, version: String, day: String?, icon: Image?, licence: String?, isReading: Bool,
    onSource: (() -> Void)?, onNewer: (() -> Void)? = nil
  ) {
    self.name = name
    self.version = version
    self.day = day
    self.icon = icon
    self.licence = licence
    self.onSource = onSource
    self.onNewer = onNewer
    _isReading = State(initialValue: isReading)
  }

  public var body: some View {
    ZStack {
      if isReading, let licence {
        reader(licence).transition(.opacity)
      } else {
        // Larger text needs more room than the window has.
        ViewThatFits(in: .vertical) {
          about
          ScrollView { about }
        }
        .transition(.opacity)
      }
    }
    .animation(theme.animation(.hover), value: isReading)
    .frame(width: Self.size.width, height: Self.size.height)
    .background(Palette.paper.color)
    .environment(\.colorScheme, .light)
  }

  private var about: some View {
    let words = Words.current.about
    return VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center, spacing: 16) {
        if let icon {
          icon
            .resizable()
            .interpolation(.high)
            .frame(width: 72, height: 72)
            // Its picture has room round it, and what is seen of it begins where the words do.
            .padding(.leading, -7)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: 5) {
          DisplayLine(name, type: .sheet)
            .foregroundStyle(Palette.ink.color)
            .accessibilityAddTraits(.isHeader)
          Text(words.version(version, day))
            .font(theme.font(.second).monospacedDigit())
            .foregroundStyle(theme.paperSoft.color)
        }
      }
      .padding(.bottom, 20)
      Text(words.sentence)
        .font(theme.font(.body))
        .foregroundStyle(Palette.ink.color)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 18)
      theme.paperLine.color.frame(height: 1)
      notice(words.licence)
      theme.paperLine.color.frame(height: 1)
      notice(words.font)
      Spacer(minLength: 12)
      if let onNewer {
        MarginButton(words.newer, kind: .outlineOnPaper, action: onNewer).padding(.bottom, 8)
      }
      HStack(spacing: 8) {
        if let onSource { MarginButton(words.source, kind: .outlineOnPaper, action: onSource) }
        if licence != nil { MarginButton(words.readFont, kind: .outlineOnPaper) { isReading = true } }
      }
    }
    .padding(EdgeInsets(top: 44, leading: 32, bottom: 26, trailing: 32))
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }

  private func notice(_ text: String) -> some View {
    Text(text)
      .font(theme.font(.second))
      .foregroundStyle(theme.paperSoft.color)
      .lineSpacing(3)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.vertical, 13)
  }

  /// The same words without the line breaks of the file, which are for a wider window.
  static func reflowed(_ text: String) -> String {
    text.components(separatedBy: "\n\n").map { paragraph in
      let lines = paragraph.split(separator: "\n").filter { $0.contains { $0 != "-" } }
      return lines.enumerated().reduce("") { text, line in
        // A title has a line of its own.
        let isTitle = line.offset > 0 && !lines[line.offset - 1].contains(where: \.isLowercase)
        return text + (line.offset == 0 ? "" : isTitle ? "\n" : " ") + line.element
      }
    }.filter { !$0.isEmpty }.joined(separator: "\n\n")
  }

  private func reader(_ licence: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          DisplayLine(Words.current.about.readFont, type: .sheet)
            .foregroundStyle(Palette.ink.color)
            .accessibilityAddTraits(.isHeader)
          Text(Self.reflowed(licence))
            .font(theme.font(.second))
            .foregroundStyle(Palette.ink.color)
            .lineSpacing(2)
            .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 44, leading: 32, bottom: 20, trailing: 32))
      }
      HStack {
        Spacer()
        MarginButton(Words.current.general.done, kind: .deep, key: .main) { isReading = false }
      }
      .padding(.vertical, 14)
      .padding(.horizontal, 32)
      .background(Palette.paperFoot.color)
    }
    .closes { isReading = false }
  }
}
