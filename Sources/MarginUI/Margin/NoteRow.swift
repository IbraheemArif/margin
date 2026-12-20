import SwiftUI

/// One note. `MarginColumn` places it.
struct NoteRow: View, Equatable {
  let note: MarginNote
  let isActive: Bool
  let height: CGFloat
  /// It points at its place on the page. Only one at a time does, or a long form would be full of arrows.
  var hasArrow = false
  var isChosen = false
  /// Some are chosen, so that a press chooses or lets go of this one as well.
  var isChoosing = false
  /// Replaces the second line when the note is shown from out of view.
  var detail: String?
  let onGo: () -> Void
  let onButton: () -> Void
  /// Only for a page that is held back.
  var onDelete: () -> Void = {}
  /// One of the others was chosen.
  var onChoose: (String) -> Void = { _ in }
  var onEditDetails: () -> Void = {}
  /// Nothing belongs there.
  var onIgnore: () -> Void = {}
  var onChooseNote: (_ isRange: Bool) -> Void = { _ in }
  let onPoint: (Bool) -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false

  /// The closures only carry the note's name, so they never make a row different.
  nonisolated static func == (a: NoteRow, b: NoteRow) -> Bool {
    MainActor.assumeIsolated {
      a.note == b.note && a.isActive == b.isActive && a.height == b.height && a.detail == b.detail
        && a.hasArrow == b.hasArrow && a.isChosen == b.isChosen && a.isChoosing == b.isChoosing
    }
  }

  var body: some View {
    HStack(spacing: NoteMeasure.gap) {
      Button(action: press) {
        HStack(spacing: NoteMeasure.gap) {
          if case .heldPage(let image) = note.kind {
            TiltedSheet(image: image, shape: note.shape)
              .opacity(note.isAway ? 0 : 1)
          }
          lines
        }
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(NoteButtonStyle())
      .focusEffectDisabled()
      // Only names that may be cut short need to be shown again.
      .help(note.title.count > 24 ? note.title : "")
      .accessibilityLabel(label)
      .accessibilityValue(state)
      .accessibilityHint(Words.current.margin.goHint)
      .accessibilityAddTraits(isActive ? .isSelected : [])

      if let title = note.buttonTitle, !isChoosing || !note.waits {
        VStack(spacing: 4) {
          HStack(spacing: 2) {
            if note.waits, !isActive, !isPointedAt, detail == nil {
              // With a frame around each of them a long form would be a wall of buttons.
              Button(title, action: onButton).buttonStyle(CalmStyle()).accessibilityLabel(buttonLabel)
            } else {
              MarginButton(title, kind: isActive ? .cream : .outlineOnGreen, size: .small, action: onButton)
                .accessibilityLabel(buttonLabel)
            }
            if !note.others.isEmpty, detail == nil {
              OtherDetails(name: note.title, others: note.others, onChoose: onChoose, onEdit: onEditDetails)
            }
          }
          if isPage {
            Button(Words.current.margin.delete, action: onDelete)
              .buttonStyle(DeleteStyle())
              .accessibilityLabel(Words.current.margin.delete + ", " + note.title)
          }
        }
        .layoutPriority(1)
      }
    }
    .padding(.leading, Measure.noteLeading)
    .padding(.trailing, NoteMeasure.trailing(of: note))
    .frame(width: Measure.margin, height: height)
    .background {
      LinearGradient(
        stops: [
          .init(color: Palette.sage.opacity(0).color, location: 0),
          .init(color: Palette.sage.color, location: Measure.noteLeading / Measure.margin),
        ], startPoint: .leading, endPoint: .trailing
      )
      .padding(.vertical, -3)
      .opacity(isActive || isChosen ? (theme.increasesContrast ? 0.2 : 0.13) : isPointedAt ? 0.06 : 0)
      .accessibilityHidden(true)
    }
    .overlay(alignment: .leading) {
      if note.waits, detail == nil, isPointedAt || isChoosing {
        ChoiceMark(isChosen: isChosen) { onChooseNote(NSEvent.modifierFlags.contains(.shift)) }
          .accessibilityLabel(Words.current.margin.choose + ", " + note.title)
          .transition(.opacity)
      } else if note.isHeld ? false : hasArrow || isActive {
        NoteArrow().offset(x: -13, y: -1).transition(.opacity)
      }
    }
    .overlay(alignment: .trailing) {
      if !note.isHeld, detail == nil, !isChoosing, isActive || isPointedAt {
        NoteCross(name: Words.current.margin.ignore, what: note.title, action: onIgnore)
          .transition(.opacity)
      }
    }
    .onHover {
      isHovered = $0
      onPoint($0)
    }
    .animation(theme.animation(.hover), value: isHovered)
    .animation(theme.animation(.hover), value: isActive)
    .accessibilityElement(children: .contain)
  }

  /// With Shift or Command it is chosen, like a file in Finder.
  private func press() {
    let flags = NSEvent.modifierFlags
    guard note.waits, detail == nil, isChoosing || flags.contains(.shift) || flags.contains(.command) else {
      return onGo()
    }
    onChooseNote(flags.contains(.shift))
  }

  private var isPage: Bool {
    if case .heldPage = note.kind { detail == nil } else { false }
  }

  private var isPointedAt: Bool { isHovered || pose.contains(.hovered) }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(note.title)
        .font(theme.font(.name))
        .foregroundStyle(theme.text.color)
        .lineLimit(isActive || !note.waits ? 2 : 1)
        .lineSpacing(0)
        .truncationMode(.tail)
        .multilineTextAlignment(.leading)
        .frame(minHeight: theme.line(NoteMeasure.titleLine))
      if let second {
        ViewThatFits(in: .horizontal) {
          Text(second)
          // When there is no room for both, the words themselves matter more than where they come from.
          Text(suggestion ?? second)
        }
        .font(theme.font(.second).monospacedDigit())
        // The lit ground of the active note is too bright for soft text.
        .foregroundStyle((isActive ? theme.text : theme.softOnMargin).color)
        .lineLimit(1)
        .frame(height: theme.line(NoteMeasure.secondLine))
      }
    }
  }

  private var second: String? { detail ?? note.secondLine(isActive: isActive) }

  private var suggestion: String? {
    if case .suggestion(let value) = note.kind, detail == nil { return value }
    return nil
  }

  private var label: String { [note.title, second].compactMap { $0 }.joined(separator: ", ") }

  private var state: String {
    let words = Words.current.margin
    return note.isHeld ? words.heldBack : isActive ? words.beingFilled : words.waiting
  }

  private var buttonLabel: String {
    let words = Words.current.margin
    return switch note.kind {
    case .suggestion(let value), .today(let value): words.useNamed(value, note.title)
    case .savable: words.saveNamed(note.title)
    default: words.putBackNamed(note.title)
    }
  }
}

/// The small cross of a note, and of what lies over the notes. Laid over the right edge of the margin it is always in
/// the same place, in the room that `Measure.noteCrossRoom` leaves.
struct NoteCross: View {
  let name: String
  /// What it is about, for VoiceOver.
  var what: String?
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    Button(action: action) {
      Icon(.close, size: 14)
        .foregroundStyle(theme.softOnMargin.color)
        .frame(width: Measure.press, height: Measure.press)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(name)
    .accessibilityLabel([name, what].compactMap { $0 }.joined(separator: ", "))
    .padding(.trailing, Measure.noteCross - Measure.press / 2)
  }
}

/// The others that were saved, such as a second address.
private struct OtherDetails: View {
  /// Of the blank.
  let name: String
  let others: [String]
  let onChoose: (String) -> Void
  let onEdit: () -> Void
  @Themed private var theme
  @State private var isHovered = false

  var body: some View {
    let words = Words.current.margin
    Menu {
      ForEach(others, id: \.self) { value in Button(value) { onChoose(value) } }
      Divider()
      Button(words.editDetails, action: onEdit)
    } label: {
      Image(systemName: "chevron.down")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle((isHovered ? theme.text : theme.softOnMargin).color)
        .frame(width: 24, height: 28)
        .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .onHover { isHovered = $0 }
    .help(words.others)
    .accessibilityLabel(words.othersNamed(name))
  }
}

/// The round place in front of a note that chooses it.
private struct ChoiceMark: View {
  let isChosen: Bool
  let action: () -> Void
  @Themed private var theme

  var body: some View {
    Button(action: action) {
      ZStack {
        Circle().fill((isChosen ? Palette.cream : Palette.shade.opacity(0.12)).color)
        Circle().strokeBorder(Palette.sage.opacity(isChosen ? 0 : 0.75).color, lineWidth: 1.3)
        if isChosen { Icon(.done, size: 11, weight: 2.2).foregroundStyle(Palette.ink.color) }
      }
      .frame(width: 16, height: 16)
      .frame(width: Measure.noteLeading, height: 26)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// A word that can be pressed, without a frame.
private struct CalmStyle: ButtonStyle {
  @Themed private var theme

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(theme.font(.button))
      .foregroundStyle((configuration.isPressed ? theme.text : theme.softOnMargin).color)
      .padding(.horizontal, MarginButton.Size.small.padding)
      .frame(height: MarginButton.Size.small.height)
      .contentShape(Rectangle())
  }
}

/// Quieter than the button over it, because it is wanted less often.
private struct DeleteStyle: ButtonStyle {
  @Themed private var theme
  @State private var isHovered = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(theme.font(.second))
      .foregroundStyle((isHovered || configuration.isPressed ? theme.text : theme.softOnMargin).color)
      .padding(.horizontal, 10)
      .frame(minHeight: 24)
      .contentShape(Rectangle())
      .onHover { isHovered = $0 }
  }
}

private struct NoteButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    NoteButtonFace(label: configuration.label, isPressed: configuration.isPressed)
  }
}

private struct NoteButtonFace<Label: View>: View {
  let label: Label
  let isPressed: Bool
  @Environment(\.isFocused) private var isFocused
  @Themed private var theme

  var body: some View {
    label
      .opacity(isPressed ? 0.7 : 1)
      .animation(isPressed ? nil : theme.animation(.press), value: isPressed)
      .focusRing(isFocused, corner: 3, on: .green)
  }
}

/// The small arrow that crosses the edge of the paper towards a blank.
struct NoteArrow: View {
  @Themed private var theme

  var body: some View {
    Icon(.intoPage, size: 31, weight: theme.increasesContrast ? 1.35 : 1.05)
      .foregroundStyle(Palette.pencilOnGreen.color)
      .allowsHitTesting(false)
  }
}

/// A page held back, lying a little crooked beside the gap it left.
public struct TiltedSheet: View {
  public static let tilt = Angle.degrees(-1.6)
  private let image: Image?
  private let shape: CGFloat

  /// - Parameter shape: The height of the page divided by its width.
  public init(image: Image?, shape: CGFloat) { (self.image, self.shape) = (image, shape) }

  public var body: some View {
    let size = NoteMeasure.sheet(shape)
    PagePicture(image: image, whole: PageShape.whole(shape, filling: size))
      .frame(width: size.width, height: size.height)
      .casting(CastShadow.heldPage)
      .rotationEffect(Self.tilt, anchor: .center)
      .frame(width: NoteMeasure.pageWidth, height: NoteMeasure.pageHeight)
      .accessibilityHidden(true)
  }
}
