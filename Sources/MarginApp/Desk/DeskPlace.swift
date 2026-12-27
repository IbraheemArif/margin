import CoreGraphics
import MarginUI
import Observation

/// Where the desk is scrolled to and how large it is shown, for the views that lie over it.
@MainActor
@Observable
public final class DeskPlace {
  public internal(set) var zoom: Double = 1
  /// The point of the document at the top of the window, from the top of the first page.
  public internal(set) var scroll: CGFloat = 0
  /// How far the first page is from the top of the desk before anybody scrolls.
  public internal(set) var paperTop: CGFloat = 0
  /// Where the first page begins, from the top of what lies on the margin. Further up than somebody could see, it says no
  /// more, so that whoever only wants to know whether there is paper hears nothing of all the scrolling after that.
  public internal(set) var paperStart: CGFloat = 0
  static let farthestStart: CGFloat = -64
  /// Where the desk begins, from the left of the window.
  public internal(set) var left: CGFloat = 0
  /// From the left edge of the desk.
  public internal(set) var marginLeft: CGFloat = 0
  /// It stands alone, from the top of the desk to the foot of the window.
  public internal(set) var marginStands = false
  /// Whether that came with another size of the pages, so that the margin is seen taking its other form. It is asked when
  /// that changes, and is nothing that changes by itself.
  @ObservationIgnored var formIsSeen = false
  /// How wide what stands at the right edge in this way is, the margin or the last look. Nothing if it lies beside the
  /// paper.
  public internal(set) var aside: CGFloat = 0
  /// In a window of this size, whether or not it is open.
  public internal(set) var marginWidth: CGFloat = Measure.margin
  public internal(set) var paperMiddle: CGFloat = 0
  /// Whether the magnifier is in hand.
  public internal(set) var hasLens = false
}

/// What the margin shows. It is worked out when something changes, and not while scrolling.
@MainActor
@Observable
public final class MarginState {
  public internal(set) var head = MarginHead(title: "", detail: "")
  /// What the notes say. Where they are is in `levels`. What they know of it themselves is from when they were made, and
  /// only stays there so that nothing has to be made again when the pages lie elsewhere.
  public internal(set) var shown: [MarginNote] = [] { didSet { resting = nil } }
  /// Where that which each of them is about is seen at this moment. While the pages change their size it is somewhere else
  /// in every picture, and once they rest it is `atRest`.
  public internal(set) var levels: [NoteLevel] = []
  /// The same on the desk as it is laid out.
  @ObservationIgnored var atRest: [NoteLevel] = [] { didSet { resting = nil } }
  @ObservationIgnored private var resting: [MarginNote]?
  /// All of them, level with the desk as it is laid out. Whoever shows them goes by `shown` and `levels`.
  public var notes: [MarginNote] {
    if let resting { return resting }
    let notes = zip(shown, atRest).map { note, level in
      var note = note
      note.level = level
      return note
    }
    resting = notes
    return notes
  }
  public internal(set) var active: MarginNote.ID?
  public internal(set) var chosen: Set<MarginNote.ID> = []
  /// Whether the notes are level with what they are about, and not only would be if nobody looked from close by.
  public internal(set) var isLevel = true
  /// How much larger than usual the words are, as the margin was told.
  @ObservationIgnored var textScale: CGFloat = 1
  /// What the notes are about. They are listed by their names only once somebody does something with one of them.
  @ObservationIgnored var pages: [PageNotes] = [] { didSet { listed = nil } }
  @ObservationIgnored private var listed: [MarginNote.ID: NoteTarget]?
  var targets: [MarginNote.ID: NoteTarget] {
    if let listed { return listed }
    let targets = Dictionary(
      pages.lazy.flatMap { zip($0.shown, $0.facts) }.map { ($0.id, $1.target) }, uniquingKeysWith: { $1 })
    listed = targets
    return targets
  }
}
