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
  /// Where the desk begins, from the left of the window.
  public internal(set) var left: CGFloat = 0
  /// From the left edge of the desk.
  public internal(set) var marginLeft: CGFloat = 0
  /// It stands alone, from the top of the desk to the foot of the window.
  public internal(set) var marginStands = false
  /// How wide what stands at the right edge in this way is, the margin or the last look. Nothing if it lies beside the
  /// paper.
  public internal(set) var aside: CGFloat = 0
  /// In a window of this size, whether or not it is open.
  public internal(set) var marginWidth: CGFloat = Measure.margin
  public internal(set) var paperMiddle: CGFloat = 0
  /// How much larger the paper is seen than it is laid out, while a hand changes its size. The notes of the margin were
  /// given their places for how it is laid out, and go along.
  public internal(set) var larger: CGFloat = 1
  /// Whether the magnifier is in hand.
  public internal(set) var hasLens = false
}

/// What the margin shows. It is worked out when something changes, and not while scrolling.
@MainActor
@Observable
public final class MarginState {
  public internal(set) var head = MarginHead(title: "", detail: "")
  public internal(set) var notes: [MarginNote] = []
  public internal(set) var active: MarginNote.ID?
  public internal(set) var chosen: Set<MarginNote.ID> = []
  /// Whether the notes are level with what they are about, and not only would be if nobody looked from close by.
  public internal(set) var isLevel = true
  /// The size of the pages changes under a hand or on its way to a step, and the notes hold still until it rests. They
  /// are paler meanwhile.
  public internal(set) var isHeld = false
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
