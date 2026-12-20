import AppKit
import SwiftUI

/// One line of serif that says how things stand, and one soft line under it.
public struct MarginHead: Equatable, Sendable {
  public var title: String
  public var detail: String
  /// What can be done at once, under the two lines.
  public var offers: [Offer]

  public struct Offer: Identifiable, Equatable, Sendable {
    public enum ID: Sendable { case fillIn, sign, notNeeded, chooseMore, chooseNone }
    public var id: ID
    public var title: String

    public init(id: ID, title: String) {
      self.id = id
      self.title = title
    }
  }

  public init(title: String, detail: String, offers: [Offer] = []) {
    self.title = title
    self.detail = detail
    self.offers = offers
  }
}

/// A note beside the thing it is about.
public struct MarginNote: Identifiable, Equatable {
  public enum Kind: Equatable {
    /// Something on the page waits for the person. It has an arrow.
    case waiting
    /// The same, and one of the person's details would fit.
    case suggestion(String)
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
    /// A page that was taken out, with its picture.
    case heldPage(Image?)
  }

  public let id: String
  public var kind: Kind
  public var title: String
  public var detail: String?
  /// The middle of the thing on the page, from the top of the first page, at the current zoom.
  public var anchor: CGFloat
  /// Where that is, in words: *page 2*. It is said when the note is out of view.
  public var place: String?
  /// Its page is still on the way to the margin, or back. The place for it is kept free.
  public var isAway: Bool
  /// Other things that were saved and would fit as well.
  public var others: [String]
  /// Of a page that was taken out: its height divided by its width.
  public var shape: CGFloat

  public init(
    id: String, kind: Kind, title: String, detail: String? = nil, anchor: CGFloat, place: String? = nil,
    isAway: Bool = false, others: [String] = [], shape: CGFloat = 1.3
  ) {
    self.id = id
    self.kind = kind
    self.title = title
    self.detail = detail
    self.anchor = anchor
    self.place = place
    self.isAway = isAway
    self.others = others
    self.shape = shape
  }

  var isHeld: Bool {
    switch kind {
    case .heldDetail, .heldPage: true
    case .waiting, .suggestion, .savable, .today, .marked, .writing, .chosen, .comment, .offer: false
    }
  }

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
    case .suggestion: Words.current.margin.use
    case .today: Words.current.margin.today
    case .savable: Words.current.margin.save
    case .heldDetail, .heldPage: Words.current.margin.putBack
    }
  }

  /// Whether it is about a blank, and can be chosen together with others.
  var waits: Bool {
    switch kind {
    case .waiting, .suggestion, .savable, .today: true
    default: false
    }
  }

  /// The second line. The note being worked on has room to say where its suggestion comes from.
  func secondLine(isActive: Bool) -> String? {
    if case .suggestion(let value) = kind {
      return isActive ? Words.current.margin.fromDetails(value) : value
    }
    if case .today(let date) = kind { return date }
    if kind == .savable { return Words.current.margin.saveForLater }
    return detail
  }
}

/// How high a note will be. The layout needs this before the note is on screen, so it is worked out and not measured
/// from the view.
@MainActor
final class NoteMeasure {
  static let pageWidth: CGFloat = 50
  static let pageHeight: CGFloat = 65

  /// How large the sheet of a page is in the room for it. One that lies on its side is as wide as the others, and lower.
  static func sheet(_ shape: CGFloat) -> CGSize {
    let shape = PageShape.shown(shape)
    let width = min(pageWidth, pageHeight / shape)
    return CGSize(width: width.rounded(), height: (width * shape).rounded())
  }

  static let gap: CGFloat = 12
  static let titleLine: CGFloat = 19
  /// The name of something with a value under it, and that value.
  static let label: CGFloat = 16
  static let value: CGFloat = 19
  static let smallest: CGFloat = 34
  /// One of many that wait, in a single line.
  static let row: CGFloat = 26

  private struct Key: Hashable {
    var text: String
    var size: CGFloat
    var weight: CGFloat
  }

  private var widths: [Key: CGFloat] = [:]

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
    default: break
    }
    let lines = isActive || !note.waits ? titleLines(of: note, scale: scale, width: width) : 1
    let hasSecond = note.secondLine(isActive: isActive) != nil
    var height = CGFloat(lines) * ((hasSecond ? Self.label : Self.titleLine) * scale).rounded()
    if hasSecond { height += (Self.value * scale).rounded() }
    if case .heldPage = note.kind { height = max(height, Self.pageHeight) }
    return max(height, ((note.waits && !isActive ? Self.row : Self.smallest) * scale).rounded())
  }

  /// What is held back has no cross, and its words need the room.
  static func trailing(of note: MarginNote) -> CGFloat {
    note.isHeld ? Measure.noteTrailing : Measure.noteCrossRoom
  }

  /// Names come from the page and can be long. Two lines are enough to know one by, and the tooltip has the rest.
  func titleLines(of note: MarginNote, scale: CGFloat, width margin: CGFloat) -> Int {
    var room = margin - Measure.noteLeading - Self.trailing(of: note)
    if let button = note.buttonTitle {
      room -= width(of: button, type: .button, scale: scale) + 2 * MarginButton.Size.small.padding + Self.gap
      if !note.others.isEmpty { room -= 26 }
    }
    if case .heldPage = note.kind { room -= Self.pageWidth + Self.gap }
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
