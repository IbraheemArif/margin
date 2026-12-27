import AppKit
import MarginCore
import MarginUI

/// A blank that the paper comes close to, with the words printed for it.
public struct CloseStop: Equatable, Sendable {
  public var page: Page.ID
  /// On its page as it is seen, as blanks are measured.
  public var blank: CGRect
  /// The words printed for it, measured in the same way. Nil if nobody knows where they are.
  public var label: CGRect?
  /// How high that print is, in points of the page.
  public var print: CGFloat?
  /// How far what is proposed for it reaches into the blank, in points of the page.
  public var reach: CGFloat?

  public init(page: Page.ID, blank: CGRect, label: CGRect? = nil, print: CGFloat? = nil, reach: CGFloat? = nil) {
    (self.page, self.blank, self.label, self.print, self.reach) = (page, blank, label, print, reach)
  }
}

/// How a walk from blank to blank ends.
public enum CloseEnd: Equatable, Sendable {
  /// Back to exactly where one was: the same place and size, and a size that went with the window does so again.
  case whereItWas
  /// The size goes back, and this blank stays where it is seen.
  case keeping(CloseStop)
}

/// The paper has come close, for a walk from one blank to the next: large enough to read without leaning forward, and at
/// one size for the whole walk, because a size that changes each time makes people dizzy.
struct Camera {
  /// Where one was before, to go back there.
  struct Home {
    let rule: ZoomRule
    let layout: DeskLayout
    let origin: CGPoint
    /// What there was for the paper then. In another window the same place lies elsewhere.
    let room: CGSize
    /// The line that was in the upper third. Nil at the very top.
    let anchor: DeskController.Anchor?
    /// What was seen there. These pages stay on the desk as they were, so they are sharp when somebody comes back.
    let pages: Set<Page.ID>
  }

  let home: Home
  /// How large the pages are at every stop.
  let size: CGFloat
  /// The margin stands at the right edge for the whole walk, because it has no room beside the paper at that size. It
  /// takes that form at the beginning of the first way and keeps it wherever the paper is stopped.
  var stands = false
  /// Every blank of the walk, in its order.
  var stops: [CloseStop]
  /// The person scrolled, pinched or chose a size. From then on the stops keep the size there is, and the paper only
  /// moves as far as it has to.
  var isTheirs = false
  /// They chose a size themselves. It stays theirs when the walk ends as well.
  var sizeIsTheirs = false
  /// What will be seen at the stop after this one, on its page from its top left. It is drawn before anybody is there.
  var next: (page: Page.ID, area: CGRect)?

  /// On the screen, the print beside the blanks is this high.
  static let print: CGFloat = 20
  static let least: CGFloat = 1.4
  static let most: CGFloat = 2.4
  /// Where the middle of a blank lies, of the height of what is seen.
  static let height: CGFloat = 0.42
  /// From the left to a label that has no room in the middle, and the same in a window narrower than `narrow`.
  static let besideLabel: CGFloat = 48
  static let besideLabelNarrow: CGFloat = 32
  static let narrow: CGFloat = 1_100
  /// From the end of what is written to the margin, at least.
  static let besideBlank: CGFloat = 24
  /// As much of a long blank has to be in view from its beginning, in points of the page. Somebody writes there first,
  /// and its end may lie out of view.
  static let blankStart: CGFloat = 200
  /// Before the caret, on the screen, when the paper follows what is typed past the end of what is seen.
  static let beforeCaret: CGFloat = 60
  /// As much of a long label counts as belonging to its blank, in points of the page.
  static let labelStart: CGFloat = 120

  /// The pages that stay on the desk wherever it is scrolled to.
  var kept: Set<Page.ID> { next.map { home.pages.union([$0.page]) } ?? home.pages }

  /// How many pixels a page had before somebody came close.
  func farSize(of page: Page.ID, pixels: CGFloat) -> CGSize? {
    home.layout.index(of: page).map {
      let frame = home.layout.sheets[$0].frame
      return CGSize(width: (frame.width * pixels).rounded(), height: (frame.height * pixels).rounded())
    }
  }
}

extension CloseStop {
  /// The part of the blank that somebody writes in first: its first 200 points, or as far as what is proposed reaches,
  /// or all of a shorter one.
  fileprivate var start: CGRect {
    // A line that runs up or down the page, on one that was turned, counts as a whole.
    guard blank.width >= blank.height else { return blank }
    let needed = min(blank.width, max(Camera.blankStart, (reach ?? 0) + Camera.besideBlank))
    return CGRect(x: blank.minX, y: blank.minY, width: needed, height: blank.height)
  }

  /// What has to fit beside the margin: where the label starts, and where somebody writes first.
  fileprivate var both: CGRect {
    guard let label, label.width >= label.height else { return label.map(start.union) ?? start }
    return start.union(
      CGRect(x: label.minX, y: label.minY, width: min(label.width, Camera.labelStart), height: label.height))
  }

  /// The label and all of the blank.
  fileprivate var whole: CGRect { label.map(blank.union) ?? blank }
}

// Coming close to one blank after another, and finding the way back.
extension DeskController {
  /// Whether the person has taken over the size and the place while the paper was close.
  public var closeIsTheirs: Bool { camera?.isTheirs == true }
  /// How large the pages are at each stop of the walk. Nil if nobody is on one.
  public var closeSize: CGFloat? { camera?.size }

  /// Remembers where one is: the place, the size, and whether the size goes with the window. Works out the one size of
  /// the walk from all of its blanks.
  public func beginComingClose(to stops: [CloseStop]) {
    settleLead()
    guard camera == nil else {
      camera?.stops = stops
      return
    }
    guard closeUp == nil, !layout.sheets.isEmpty else { return }
    // A size on its way was chosen, and is where one was.
    finishFlight()
    if isZooming { glider.finish() }
    let place = resting
    let seen = layout.pages(from: place.y, to: place.y + viewport.height)
    let home = Camera.Home(
      rule: rule, layout: layout, origin: place, room: room, anchor: anchorForChange(from: place),
      pages: Set(seen.map { layout.sheets[$0].id }))
    var camera = Camera(home: home, size: closeSize(for: stops), stops: stops)
    camera.stands = makeLayout(zoom: camera.size).marginStands
    self.camera = camera
    // The pages as they are now are the pictures from far away.
    for (id, layer) in pageLayers {
      if let far = camera.farSize(of: id, pixels: pixels) { layer.keepFar(far) }
    }
  }

  /// The size at which the print beside the blanks is comfortable to read: never smaller than now, at least 1.4 times
  /// as large if at all, and never so large that the start of a label and what is written first in its blank have no
  /// room beside the margin.
  private func closeSize(for stops: [CloseStop]) -> CGFloat {
    let present = layout.zoom
    let prints = stops.compactMap(\.print).sorted()
    let wanted = Camera.print / max(prints.isEmpty ? 10 : prints[prints.count / 2], 1)
    // Whoever is that close already isn't moved closer.
    guard wanted > present else { return present }
    var size = min(max(wanted, present * Camera.least), present * Camera.most)
    if let widest = stops.map(\.both.width).max() {
      size = min(size, (wholeRoom.width - marginRoom - besideLabel) / max(widest, 1))
    }
    return min(max(size, present), CGFloat(ZoomScale.range.upperBound))
  }

  /// How far a label begins from the left when it has no room in the middle. A narrow window has less to give.
  private var besideLabel: CGFloat {
    (view.window?.frame.width ?? Camera.narrow) < Camera.narrow ? Camera.besideLabelNarrow : Camera.besideLabel
  }

  /// Comes close to a blank: its middle a little above the middle of the window, the blank and its label in the middle
  /// of the room, and its note beside it under the head of the margin. Letters that are typed on the way land in it,
  /// because the desk is laid out there at once.
  ///
  /// - Parameters:
  ///   - note: The note of the blank. Its room under the head of the margin comes first.
  ///   - noteHeight: How high that note will be, if not as high as the margin has it now.
  public func comeClose(to stop: CloseStop, note: NoteTarget? = nil, noteHeight: CGFloat? = nil) {
    settleLead()
    guard let camera, !camera.isTheirs, closeUp == nil, layout.index(of: stop.page) != nil else {
      // The size is theirs: only the least movement is made.
      if let note { return revealWithNote(stop.page, stop.blank, note) }
      return reveal(stop.page, stop.blank, isGentle: true)
    }
    // Whatever else moved the paper ends where it is.
    if isZooming { glider.finish() }
    glider.stop()
    if rule != .fixed(camera.size) { rule = .fixed(camera.size) }
    let next = makeLayout(zoom: camera.size)
    let point = place(for: stop, in: next, note: note, noteHeight: noteHeight)
    self.camera?.next = nil
    if let here = camera.stops.firstIndex(of: stop), camera.stops.indices.contains(here + 1) {
      let after = camera.stops[here + 1]
      if let sheet = next.index(of: after.page).map({ next.sheets[$0] }) {
        let seen = CGRect(origin: place(for: after, in: next, note: nil, noteHeight: nil), size: next.viewport)
        self.camera?.next = (after.page, part(of: sheet, in: seen))
      }
    }
    glide(to: next, at: point, around: stop.page, level: stop.blank.midY)
    // It is the page that is meant from now on, and it is in view as the desk is laid out.
    works(on: stop.page)
  }

  /// Where the desk is scrolled to for a stop, in a layout.
  private func place(for stop: CloseStop, in next: DeskLayout, note: NoteTarget?, noteHeight: CGFloat?) -> CGPoint {
    guard let sheet = next.index(of: stop.page).map({ next.sheets[$0] }) else { return origin }
    let blank = sheet.onDesk(stop.blank)
    let (start, both, whole) = (sheet.onDesk(stop.start), sheet.onDesk(stop.both), sheet.onDesk(stop.whole))
    let room = CGSize(width: next.viewport.width - next.margin, height: next.viewport.height)
    // The label and the blank in the middle of the room, if they fit whole. Otherwise the label begins near the left.
    var x = whole.width <= room.width - 2 * besideLabel ? whole.midX - room.width / 2 : both.minX - besideLabel
    // Where somebody writes comes before the label: the end of that is in view, and before that its beginning.
    x = min(max(x, start.maxX - room.width), blank.minX - Camera.besideBlank)
    var y = blank.midY - room.height * Camera.height
    if let note {
      let (head, height) = roomForNote(
        note, beside: blank.midY - next.paperTop, larger: next.zoom / layout.zoom, height: noteHeight)
      // All of the note is in view, with its buttons.
      y = max(y, blank.midY + height / 2 + 16 - room.height)
      // Scrolled further than this, the note would go under the head. That comes first.
      y = min(y, blank.midY - height / 2 - next.paperTop - head)
    }
    return CGPoint(x: x, y: y)
  }

  /// How much of the margin its head takes beside a place, with the notes that stay in view there, and how high the
  /// note is that belongs beside it.
  ///
  /// - Parameters:
  ///   - level: Where the place is, from the top of the first page, as the pages will lie.
  ///   - larger: How much larger they will be than they are.
  private func roomForNote(
    _ note: NoteTarget, beside level: CGFloat, larger: CGFloat, height: CGFloat?
  ) -> (head: CGFloat, height: CGFloat) {
    let (width, scale) = (place.marginWidth, margin.textScale)
    let own =
      height
      ?? margin.notes.first { $0.id == note.id }.map {
        MarginColumn.height(of: $0, isActive: $0.id == margin.active, width: width, textScale: scale)
      } ?? 0
    let highest = MarginColumn.highest(under: margin.head, width: width, textScale: scale)
    let staying = margin.notes.filter { $0.stays != nil }.map { note in
      var note = note
      note.stays = note.stays.map { ($0.lowerBound * larger)...($0.upperBound * larger) }
      return note
    }
    let held = MarginColumn.held(
      among: staying, at: level, besides: note.id, under: highest, width: width, textScale: scale)
    return (highest + held, own)
  }

  /// Ends the walk. The paper goes back to exactly where it was, or takes its size back around a blank. If the person
  /// chose a size meanwhile, it stays as they left it.
  public func endComingClose(_ end: CloseEnd) {
    guard let camera else { return }
    settleLead()
    self.camera = nil
    guard !camera.sizeIsTheirs, closeUp == nil else {
      // Only the margin lies again where it has room, and what was kept for the way back goes.
      lay(out: makeLayout(zoom: layout.zoom), keeping: anchorForChange(from: origin), moves: false)
      return showVisible()
    }
    if isZooming { glider.finish() }
    glider.stop()
    let home = camera.home
    if rule != home.rule { rule = home.rule }
    let next = makeLayout(zoom: home.rule.follows ? zoom(by: home.rule) : home.layout.zoom)
    if case .keeping(let stop) = end, let now = sheet(of: stop.page),
      let then = next.index(of: stop.page).map({ next.sheets[$0] })
    {
      // The blank stays where it is seen, as far as the paper can lie like that.
      let middle = CGPoint(x: stop.blank.midX, y: stop.blank.midY)
      let (seen, there) = (now.onDesk(middle), then.onDesk(middle))
      return glide(
        to: next, at: CGPoint(x: there.x - seen.x + origin.x, y: there.y - seen.y + origin.y), around: stop.page,
        level: middle.y, keepsSize: true)
    }
    var point = home.origin
    // In another window, or at another size, the line that was read is in the upper third again.
    if room != home.room || next != home.layout, let anchor = home.anchor,
      let sheet = next.index(of: anchor.page).map({ next.sheets[$0] })
    {
      point.y = sheet.onDesk(anchor.point).y - next.viewport.height / 3
    }
    guard let page = home.anchor?.page ?? next.nearestPage(to: point.y).map({ next.sheets[$0].id }) else {
      return showVisible()
    }
    // Whoever scrolls or presses on the way home lets it come home. Only a pinch or a size that is chosen fixes one.
    glide(to: next, at: point, around: page, level: home.anchor?.point.y, keepsSize: true)
  }

  /// The person moves the paper or changes its size by hand. What moved by itself stops where it is, and from now on
  /// the walk leaves the size alone.
  ///
  /// - Parameter size: They chose a size, and didn't only scroll.
  func takeOver(size: Bool = false) {
    guard camera != nil || flight != nil else { return }
    stopFlight()
    camera?.isTheirs = true
    if size { camera?.sizeIsTheirs = true }
  }
}
