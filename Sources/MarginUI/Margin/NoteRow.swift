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
  /// One of the others was chosen.
  var onChoose: (String) -> Void = { _ in }
  var onEditDetails: () -> Void = {}
  /// Nothing belongs there.
  var onIgnore: () -> Void = {}
  /// While going through: nothing goes there now, and the next one comes.
  var onLeave: () -> Void = {}
  var onChooseNote: (_ isRange: Bool) -> Void = { _ in }
  let onPoint: (Bool) -> Void

  @Themed private var theme
  @Environment(\.marginWidth) private var marginWidth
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
    content
      .padding(.leading, Measure.noteLeading)
      .padding(.trailing, NoteMeasure.trailing(of: note))
      .frame(width: marginWidth, height: height)
      .background {
        if detail == nil {
          MarginLine(isHovered: isPointedAt, isActive: isActive || isChosen)
            .padding(.vertical, -Measure.noteSpacing / 2)
        }
      }
      .overlay(alignment: .leading) {
        if note.waits, detail == nil, isPointedAt || isChoosing {
          ChoiceMark(isChosen: isChosen) { onChooseNote(NSEvent.modifierFlags.contains(.shift)) }
            .accessibilityLabel(Words.current.margin.choose + ", " + note.title)
            // Clear of the ground of the note it chooses.
            .offset(x: -2)
            .transition(.opacity)
        } else if hasArrow {
          NoteArrow().offset(x: -13, y: -1).transition(.opacity)
        }
      }
      .overlay(alignment: proposed == nil ? .trailing : .topTrailing) {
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

  @ViewBuilder private var content: some View {
    if let (value, progress) = proposed {
      proposal(value, progress)
    } else {
      row
    }
  }

  /// What is proposed while going through, and how far it is, for the blank in hand.
  private var proposed: (String, MarginNote.Progress)? {
    guard case .proposal(let value, let progress) = note.kind, isActive, detail == nil else { return nil }
    return (value, progress)
  }

  private func proposal(_ value: String, _ progress: MarginNote.Progress) -> some View {
    let words = Words.current.margin
    return VStack(alignment: .leading, spacing: 0) {
      Button(action: press) {
        lines.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(MarginPlainStyle(corner: 3))
      .focusEffectDisabled()
      .help(note.title.count > 24 ? note.title : "")
      .accessibilityLabel(label)
      .accessibilityValue(words.progress(progress.place, progress.count))
      .accessibilityHint(Words.current.margin.goHint)
      .accessibilityAddTraits(.isSelected)
      HStack(spacing: 10) {
        HStack(spacing: 2) {
          MarginButton(words.use, kind: .deep, size: .regular, action: onButton)
            .help(words.useKey)
            .accessibilityLabel(words.useNamed(value, note.title))
          if !note.others.isEmpty {
            OtherDetails(name: note.title, others: note.others, onChoose: onChoose, onEdit: onEditDetails)
          }
        }
        Button(words.leaveEmpty, action: onLeave)
          .buttonStyle(MarginLinkStyle(padding: 7))
          .focusEffectDisabled()
          .help(words.leaveEmptyKey)
          .accessibilityLabel(words.leaveEmptyNamed(note.title))
      }
      .padding(.top, 10)
      Text(words.progress(progress.place, progress.count))
        .font(theme.font(.second).monospacedDigit())
        .foregroundStyle(soft.color)
        .frame(height: theme.line(NoteMeasure.progress))
        .accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }

  private var row: some View {
    HStack(spacing: NoteMeasure.gap) {
      Button(action: press) {
        lines
          .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(MarginPlainStyle(corner: 3))
      .focusEffectDisabled()
      // Only names that may be cut short need to be shown again.
      .help(note.title.count > 24 ? note.title : "")
      .accessibilityLabel(label)
      .accessibilityValue(state)
      .accessibilityHint(Words.current.margin.goHint)
      .accessibilityAddTraits(isActive ? .isSelected : [])

      if let title = note.buttonTitle, !isChoosing || !note.waits {
        HStack(spacing: 2) {
          if isLink {
            // With a frame around each of them a long form would be a wall of buttons.
            Button(title, action: onButton)
              .buttonStyle(MarginLinkStyle(padding: 7))
              .focusEffectDisabled()
              .accessibilityLabel(buttonLabel)
          } else {
            MarginButton(title, kind: isActive ? .deep : .outlineOnMargin, size: .small, action: onButton)
              .accessibilityLabel(buttonLabel)
          }
          if !note.others.isEmpty, detail == nil {
            OtherDetails(name: note.title, others: note.others, onChoose: onChoose, onEdit: onEditDetails)
          }
        }
        .layoutPriority(1)
        // On one line with what it would put there, and not with the name over that.
        .offset(y: isLink ? 7 : 0)
      }
    }
  }

  /// With Shift or Command it is chosen, like a file in Finder.
  private func press() {
    let flags = NSEvent.modifierFlags
    guard note.waits, detail == nil, isChoosing || flags.contains(.shift) || flags.contains(.command) else {
      return onGo()
    }
    onChooseNote(flags.contains(.shift))
  }

  private var isPointedAt: Bool { isHovered || pose.contains(.hovered) }

  /// What was written there, or could be, is what one reads, and the name over it is small. At the foot of the margin it
  /// is the other way round, because the second line only says where it is.
  private var hasValue: Bool { detail == nil && second != nil }
  private var isLink: Bool { hasValue && note.waits && !isActive }
  private var isSmall: Bool { hasValue || detail == nil && note.waits }

  private var lines: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(note.title)
        .font(theme.font(isSmall ? .second : .name))
        .foregroundStyle((isSmall ? soft : theme.margin.text).color)
        .lineLimit(isActive || !note.waits ? 2 : 1)
        .lineSpacing(0)
        .truncationMode(.tail)
        .multilineTextAlignment(.leading)
        .frame(minHeight: theme.line(hasValue ? NoteMeasure.label : NoteMeasure.titleLine))
      if let second {
        ViewThatFits(in: .horizontal) {
          Text(second)
          // When there is no room for both, the words themselves matter more than where they come from.
          Text(suggestion ?? second)
        }
        .font(theme.font(hasValue ? .body : .second).monospacedDigit())
        .foregroundStyle((note.isHeld ? theme.margin.text : soft).color)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: theme.line(NoteMeasure.value))
      }
    }
  }

  /// The ground of the active note is too dark for soft text.
  private var soft: Tint { isActive || isChosen ? theme.margin.text : theme.margin.soft }

  private var second: String? { detail ?? note.secondLine(isActive: isActive) }

  private var suggestion: String? {
    if case .suggestion(let value) = note.kind, detail == nil { return value }
    if case .proposal(let value, _) = note.kind, detail == nil { return value }
    return nil
  }

  private var label: String { [note.title, second].compactMap { $0 }.joined(separator: ", ") }

  private var state: String {
    let words = Words.current.margin
    return note.isHeld ? words.blackedOut : isActive ? words.beingFilled : words.waiting
  }

  private var buttonLabel: String {
    let words = Words.current.margin
    return switch note.kind {
    case .suggestion(let value), .today(let value), .proposal(let value, _): words.useNamed(value, note.title)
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
        .foregroundStyle(theme.margin.soft.color)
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
        .foregroundStyle((isHovered ? theme.margin.text : theme.margin.link).color)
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
        Circle().fill((isChosen ? Palette.deep : Palette.paper.opacity(0.5)).color)
        Circle().strokeBorder(theme.margin.box.opacity(isChosen ? 0 : 1).color, lineWidth: 1.3)
        if isChosen { Icon(.done, size: 11, weight: 2.2).foregroundStyle(Palette.cream.color) }
      }
      .frame(width: 16, height: 16)
      .frame(width: Measure.noteLeading, height: 26)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}

/// The small arrow that crosses the edge of the paper towards a blank.
struct NoteArrow: View {
  @Themed private var theme

  var body: some View {
    Icon(.intoPage, size: 31, weight: theme.increasesContrast ? 1.35 : 1.05)
      .foregroundStyle(theme.margin.rust.color)
      .allowsHitTesting(false)
  }
}
