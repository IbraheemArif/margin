import AppKit
import SwiftUI

/// One line of serif that says how things stand, and one soft line under it.
public struct MarginHead: Equatable, Sendable {
  public var title: String
  public var detail: String
  /// What can be done at once, under the two lines.
  public var offers: [Offer]
  /// What is good to know about them, under them: *Landlord stays empty.*
  public var note: String?

  public struct Offer: Identifiable, Equatable, Sendable {
    public enum ID: Sendable { case fillIn, useTheRest, stop, sign, notNeeded, chooseMore, chooseNone }
    public var id: ID
    public var title: String
    /// It stands as a quiet line, and not as the wide button: there is something to do before it, as nobody signs a
    /// form that is still empty, or something is being done already, such as going through the blanks.
    public var isQuiet: Bool
    /// What it says where the title has no room.
    public var shorter: Shorter?

    /// Fewer words, and the ones that are missing in the note under them.
    public struct Shorter: Equatable, Sendable {
      public var title: String
      public var note: String

      public init(title: String, note: String) { (self.title, self.note) = (title, note) }
    }

    public init(id: ID, title: String, isQuiet: Bool = false, shorter: Shorter? = nil) {
      self.id = id
      self.title = title
      self.isQuiet = isQuiet
      self.shorter = shorter
    }
  }

  /// What to do next, if any of it is.
  public var next: Offer? { offers.first.flatMap { $0.isQuiet ? nil : $0 } }
  public var others: [Offer] { next == nil ? offers : Array(offers.dropFirst()) }

  public init(title: String, detail: String, offers: [Offer] = [], note: String? = nil) {
    self.title = title
    self.detail = detail
    self.offers = offers
    self.note = note
  }
}

/// A note beside the thing it is about.
public struct MarginNote: Identifiable, Equatable {
  public enum Kind: Equatable {
    /// Something on the page waits for the person. It has an arrow.
    case waiting
    /// The same, and one of the person's details would fit.
    case suggestion(String)
    /// The blank in hand while going through, where that detail stands pale until it is used or left out.
    case proposal(String, Progress)
    /// What is typed there could be saved, and offered on other forms.
    case savable
    /// Highlighted words, with what the person wrote beside them, or a remark beside a place on the page.
    case marked(quote: String?, remark: String?)
    /// What somebody else wrote. `title` is their name.
    case comment(String)
    /// A remark that is being written. `title` is what it says so far.
    case writing(quote: String?)
    /// Words that are selected, and what can be done with them.
    case chosen(canEdit: Bool)
    /// Something that could be done with the page, and the word for it. It can be waved away.
    case offer(String)
    /// The same for a place that asks for a date, with today's in words.
    case today(String)
    /// Something blacked out. Nothing waits, so it has no arrow.
    case heldDetail
  }

  /// How far going through has come.
  public struct Progress: Equatable, Sendable {
    /// Of the one in hand, from 1.
    public var place: Int
    public var count: Int

    public init(place: Int, count: Int) {
      self.place = place
      self.count = count
    }
  }

  public let id: String
  public var kind: Kind
  public var title: String
  public var detail: String?
  /// The middle of the thing on the page, from the top of the first page, at the current zoom.
  public var anchor: CGFloat
  /// Where that is, in words: *page 2*. It is said when the note is out of view.
  public var place: String?
  /// From the top to the foot of its page, measured as `anchor` is, if it stays in view for as long as that page does. It
  /// is about all of the page then, and not about a place on it.
  public var stays: ClosedRange<CGFloat>?
  /// Other things that were saved and would fit as well.
  public var others: [String]

  public init(
    id: String, kind: Kind, title: String, detail: String? = nil, anchor: CGFloat, place: String? = nil,
    stays: ClosedRange<CGFloat>? = nil, others: [String] = []
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.anchor = anchor
    self.place = place
    self.stays = stays
    self.others = others
  }

  var isHeld: Bool { kind == .heldDetail }
  var isProposal: Bool { if case .proposal = kind { true } else { false } }

  /// Whether it is the person's own, and waits for nothing.
  var isOwn: Bool {
    switch kind {
    case .marked, .writing, .chosen, .comment, .offer: true
    default: false
    }
  }

  /// The word on its button, if it has one.
  var buttonTitle: String? {
    switch kind {
    case .waiting, .marked, .writing, .chosen, .comment, .offer: nil
    case .suggestion, .proposal: Words.current.margin.use
    case .today: Words.current.margin.today
    case .savable: Words.current.margin.save
    case .heldDetail: Words.current.margin.putBack
    }
  }

  /// Whether it is about a blank, and can be chosen together with others.
  var waits: Bool {
    switch kind {
    case .waiting, .suggestion, .proposal, .savable, .today: true
    default: false
    }
  }

  /// The second line. The note being worked on has room to say where its suggestion comes from.
  func secondLine(isActive: Bool) -> String? {
    if case .suggestion(let value) = kind {
      return isActive ? Words.current.margin.fromDetails(value) : value
    }
    if case .proposal(let value, _) = kind { return value }
    if case .today(let date) = kind { return date }
    if kind == .savable { return Words.current.margin.saveForLater }
    return detail
  }
}

/// How high a note will be. The layout needs this before the note is on screen, so it is worked out and not measured
/// from the view.
@MainActor
final class NoteMeasure {
  static let gap: CGFloat = 12
  static let titleLine: CGFloat = 19
  /// The name of something with a value under it, and that value.
  static let label: CGFloat = 16
  static let value: CGFloat = 19
  static let smallest: CGFloat = 34
  /// One of many that wait, in a single line.
  static let row: CGFloat = 26
  /// How far going through has come, under its buttons.
  static let progress: CGFloat = 24

  private struct Key: Hashable {
    var text: String
    var size: CGFloat
    var weight: CGFloat
  }

  private var widths: [Key: CGFloat] = [:]

  /// Everything that decides where the notes go. How far the document is scrolled isn't among it.
  private struct Arrangement: Equatable {
    var notes: [MarginNote]
    var active: MarginNote.ID?
    var scale: CGFloat
    var width: CGFloat
    var highest: CGFloat
  }

  /// The notes in their places, by their numbers among all notes.
  struct Placed {
    var places: [NoteLayout.Place<Int>] = []
    /// Those that stay in view with their page. They aren't among `places`.
    var staying: [NoteLayout.Staying<Int>] = []
    var ids: [MarginNote.ID] = []
    /// The first one that waits for the person.
    var waiting: MarginNote.ID?
    var active: Int?
  }

  private var kept: (for: Arrangement, placed: Placed)?

  /// Where all notes go. That is worked out once and kept while the document is scrolled, because there can be thousands.
  func placed(
    _ notes: [MarginNote], active: MarginNote.ID?, scale: CGFloat, width: CGFloat, under highest: CGFloat
  ) -> Placed {
    let now = Arrangement(notes: notes, active: active, scale: scale, width: width, highest: highest)
    if let kept, kept.for == now { return kept.placed }
    let number = active.flatMap { id in notes.firstIndex { $0.id == id } }
    let items = notes.enumerated().map { index, note in
      NoteLayout.Item(
        id: index, anchor: note.anchor, height: height(of: note, isActive: index == number, scale: scale, width: width))
    }
    var places = NoteLayout.places(for: items, active: number, top: highest)
    // They have a place among the others, so none of these moves when one of them is taken along.
    let staying = places.compactMap { place in notes[place.id].stays.map { (place, $0) } }
    if !staying.isEmpty { places.removeAll { notes[$0.id].stays != nil } }
    let placed = Placed(
      places: places, staying: NoteLayout.staying(staying, under: highest), ids: notes.map(\.id),
      waiting: notes.first(where: \.waits)?.id, active: number)
    kept = (now, placed)
    return placed
  }

  /// - Parameters:
  ///   - scale: How much larger than usual the words are.
  ///   - width: Of the margin.
  func height(of note: MarginNote, isActive: Bool, scale: CGFloat, width: CGFloat) -> CGFloat {
    switch note.kind {
    case .chosen, .offer: return (30 * scale).rounded()
    case .comment(let text):
      return RemarkRow.height(quote: nil, comment: text, scale: scale, width: width) + (18 * scale).rounded()
    case .marked(let quote, let remark):
      return RemarkRow.height(quote: quote, remark: remark, scale: scale, width: width)
    case .writing(let quote):
      return RemarkRow.height(
        quote: quote, remark: note.title.isEmpty ? " " : note.title, scale: scale, width: width) + 10
    case .proposal where isActive:
      // The name and what is proposed, the buttons, and how far it is.
      let lines = CGFloat(titleLines(of: note, scale: scale, width: width))
      return lines * (Self.label * scale).rounded() + (Self.value * scale).rounded() + 10
        + (MarginButton.Size.regular.height * scale).rounded() + (Self.progress * scale).rounded()
    default: break
    }
    let lines = isActive || !note.waits ? titleLines(of: note, scale: scale, width: width) : 1
    let hasSecond = note.secondLine(isActive: isActive) != nil
    var height = CGFloat(lines) * ((hasSecond ? Self.label : Self.titleLine) * scale).rounded()
    if hasSecond { height += (Self.value * scale).rounded() }
    return max(height, ((note.waits && !isActive ? Self.row : Self.smallest) * scale).rounded())
  }

  /// What is held back has no cross, and its words need the room.
  static func trailing(of note: MarginNote) -> CGFloat {
    note.isHeld ? Measure.noteTrailing : Measure.noteCrossRoom
  }

  /// Names come from the page and can be long. Two lines are enough to know one by, and the tooltip has the rest.
  func titleLines(of note: MarginNote, scale: CGFloat, width margin: CGFloat) -> Int {
    var room = margin - Measure.noteLeading - Self.trailing(of: note)
    // While going through, the buttons have a line of their own.
    if let button = note.buttonTitle, !note.isProposal {
      room -= width(of: button, type: .button, scale: scale) + 2 * MarginButton.Size.small.padding + Self.gap
      if !note.others.isEmpty { room -= 26 }
    }
    let isSmall = note.waits || note.secondLine(isActive: false) != nil
    return width(of: note.title, type: isSmall ? .second : .name, scale: scale) > room ? 2 : 1
  }

  private func width(of text: String, type: ControlType, scale: CGFloat) -> CGFloat {
    let key = Key(text: text, size: type.size * scale, weight: type.weight)
    if let known = widths[key] { return known }
    let font = SystemFont.nsFont(size: key.size, weight: key.weight)
    let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
    widths[key] = width
    return width
  }
}
