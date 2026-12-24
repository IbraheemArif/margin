import CoreGraphics
import Foundation

/// The pages being worked on, in the order they will be sent.
///
/// The files they came from are never changed. Taking a page out or blacking something out only
/// changes what is on this list, and an export is made from this list alone. That is also why both
/// can always be put back.
///
/// It is a plain value: keep the one you change on the main thread, and hand a copy of it, or of
/// its pages, to whatever draws or exports in the background.
public struct Packet: Sendable {
  /// The pages that will be sent.
  public private(set) var pages: [Page]
  /// Those and the ones that were taken out. A page that was taken out keeps its place among its
  /// neighbours, so it goes back where it was however the others were moved meanwhile.
  private(set) var everyPage: [Page] { didSet { relabel() } }
  /// The page numbers and the watermark. Each page that is sent has its own from these, whatever is done to the pages.
  public internal(set) var labels = PageLabels() { didSet { if labels != oldValue { relabel() } } }
  /// Shown in the place of `labels` while somebody chooses how they look. It is no step of undo and isn't kept, and
  /// whoever makes a copy takes it away first.
  public var trial: PageLabels? { didSet { if trial != oldValue { relabel() } } }
  private var madeLabels: [Page.ID: PageLabels.Made] = [:]
  /// Every file that has been opened or added, including ones whose pages were taken out since.
  public private(set) var sources: [SourceFile]
  /// Other files that are never written to: the photos among the pages, and what was added before the
  /// work was brought back.
  private(set) var protected: [Original] = []
  var history = History()

  /// The pages of the document in their order, also the ones that were taken out of what is sent. Those that were deleted
  /// aren't among them.
  public var pagesInOrder: [Page] {
    let all = everyPage.filter { !$0.isGone }
    guard !shownLabels.isEmpty else { return all }
    // Those that are sent with their numbers and watermark.
    let sent = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0) })
    return all.map { sent[$0.id] ?? $0 }
  }

  public init(_ source: SourceFile) {
    everyPage = source.pages
    pages = everyPage
    sources = [source]
  }

  /// Photos or scans that are to be the pages, such as a form someone photographed.
  public init(_ pictures: [PagePicture]) throws {
    guard !pictures.isEmpty else { throw Problem.unreadablePicture }
    guard pictures.count <= Limits.pages else { throw Problem.tooManyPages }
    self.init(
      everyPage: pictures.map { Page(Sheet($0, size: $0.pageSize)) }, sources: [])
  }

  /// Says that a file was read for one of the pages, so that no copy can be saved over it.
  public mutating func protect(_ file: URL) { protect(Original(file)) }
  public mutating func protect(_ file: Original) { protected.append(file.identified) }

  /// The files that no copy may be saved over, for keeping them with the work.
  public var originals: [Original] {
    var seen: Set<String> = []
    // What came back from an earlier sitting has no place of its own, and is among the others.
    return (sources.map(\.original).filter { $0.identity != nil } + protected)
      .filter { seen.insert($0.url.path).inserted }
  }

  /// Whether a file is one that was opened or added, by whatever name it goes now.
  public func isOriginal(_ file: URL) -> Bool {
    sources.contains { $0.original.isSameFile(as: file) }
      || protected.contains { $0.isSameFile(as: file) }
  }

  init(everyPage: [Page], sources: [SourceFile]) {
    self.everyPage = everyPage
    pages = everyPage.filter(\.isSent)
    self.sources = sources
  }

  /// The labels that are seen: those that are tried, or else those that are there.
  public var shownLabels: PageLabels { trial ?? labels }

  /// Gives each page that is sent its number and watermark. Called by itself, except in an initialiser.
  mutating func relabel() {
    var sent = everyPage.filter(\.isSent)
    let shown = shownLabels
    guard !shown.isEmpty else {
      madeLabels = [:]
      return pages = sent
    }
    let all = everyPage.filter { !$0.isGone }
    let labelled = shown.onPages(sent, among: all, made: &madeLabels)
    for index in sent.indices {
      let here = labelled[sent[index].id]
      (sent[index].number, sent[index].watermark) = (here?.number, here?.watermark)
    }
    pages = sent
  }

  /// Puts page numbers or a watermark on the pages, changes them, or takes them away, in one step of undo.
  public mutating func setLabels(_ new: PageLabels, named name: String, during gesture: Gesture? = nil) {
    guard new != labels, new.isUsable else { return }
    perform(name, on: nil, [.labels(new)], during: gesture)
  }
  public func index(of id: Page.ID) -> Int? { pages.firstIndex { $0.id == id } }

  /// The page a mark is on, if that page will be sent. Nil for one that is cut off.
  public func page(with mark: Mark.ID) -> Page? { pages.first { $0[mark] != nil } }

  /// Whether a mark is on a page that will be sent, also where that was cut off.
  public func keeps(_ mark: Mark.ID) -> Bool {
    pages.contains { page in page[mark] != nil || page.cutOff.contains { $0.id == mark } }
  }
}

// MARK: - Pages

extension Packet {
  /// Adds the pages of another file at the end.
  public mutating func append(_ source: SourceFile) throws {
    try insert(source, at: pages.count)
  }

  /// Adds pages of another file, or all of them, so that the first one ends up at `index`.
  public mutating func insert(
    _ source: SourceFile, pages chosen: some Collection<Int>, at index: Int,
    during gesture: Gesture? = nil
  ) throws {
    let all = source.pages
    let new = chosen.filter(all.indices.contains).map { all[$0] }
    guard !new.isEmpty else { return }
    try insert(
      new, at: index, named: new.count == 1 ? "Insert Page" : "Insert Pages", during: gesture)
    sources.append(source)
  }

  public mutating func insert(
    _ source: SourceFile, at index: Int, during gesture: Gesture? = nil
  ) throws {
    try insert(source, pages: 0..<source.pageCount, at: index, during: gesture)
  }

  /// Adds a photo or a scan as a page. Without a `size` in points it becomes a letter-size one.
  public mutating func insert(
    _ picture: PagePicture, size: CGSize? = nil, at index: Int, during gesture: Gesture? = nil
  ) throws {
    let size = size ?? picture.pageSize
    guard Sheet.isUsable(size) else { throw Problem.pictureTooLarge }
    try insert(
      [Page(Sheet(picture, size: size))], at: index, named: "Insert Picture", during: gesture)
  }

  private mutating func insert(
    _ new: [Page], at index: Int, named name: String, during gesture: Gesture?
  ) throws {
    guard everyPage.count + new.count <= Limits.pages else { throw Problem.tooManyPages }
    let place = place(for: index, among: pages)
    perform(
      name, on: new.count == 1 ? new[0].id : nil,
      [
        .insert(new.enumerated().map { History.Placed(page: $0.element, index: place + $0.offset) })
      ],
      during: gesture)
  }

  public mutating func move(_ id: Page.ID, to target: Int) { move([id], to: target) }

  /// Moves pages so that the first of them ends up at `target` and the others follow it, in the
  /// order they had.
  public mutating func move(_ ids: [Page.ID], to target: Int) {
    let chosen = Set(ids)
    let moving = pages.filter { chosen.contains($0.id) }.map(\.id)
    let staying = pages.filter { !chosen.contains($0.id) }
    guard !moving.isEmpty, (0...staying.count).contains(target) else { return }
    var order = everyPage.map(\.id).filter { !chosen.contains($0) || index(of: $0) == nil }
    let place =
      target < staying.count
      ? order.firstIndex(of: staying[target].id) ?? order.count
      : staying.last.flatMap { order.firstIndex(of: $0.id) }.map { $0 + 1 } ?? 0
    order.insert(contentsOf: moving, at: place)
    let seen = Set(pages.map(\.id))
    guard order.filter(seen.contains) != pages.map(\.id) else { return }
    perform(
      moving.count == 1 ? "Move Page" : "Move Pages", on: moving.count == 1 ? moving[0] : nil,
      [.order(order)])
  }

  /// Turns pages clockwise by quarter turns, with everything on them.
  public mutating func turn(_ ids: [Page.ID], by turn: QuarterTurn = QuarterTurn(1)) {
    let edits = pages.filter { ids.contains($0.id) }.map { page in
      var sheet = page.sheet
      sheet.turn = sheet.turn + turn
      var original = page.original
      if let before = original?.turn { original?.turn = before + turn }
      return History.Edit.sheet(
        page.id, sheet, original: original, marks: page.everyMark.map { $0.turned(turn, on: page.size) }
      )
    }
    guard turn != .none, !edits.isEmpty else { return }
    perform(
      edits.count == 1 ? "Turn Page" : "Turn Pages", on: edits.count == 1 ? ids.first : nil, edits)
  }

  /// Shows a picture in place of what is on a page, such as the same page after straightening.
  ///
  /// The marks on it have to move with the content, or a black area could end up beside what it
  /// covers. `move` says where each point of the old page is on the new one. Without it, a page
  /// that has marks is refused.
  public mutating func replace(
    _ id: Page.ID, with picture: PagePicture, size: CGSize,
    movingMarksBy move: ((CGPoint) -> CGPoint)? = nil, during gesture: Gesture? = nil
  ) throws {
    guard let index = index(of: id) else { return }
    guard Sheet.isUsable(size) else { throw Problem.pictureTooLarge }
    try show(
      Sheet(picture, size: size), on: pages[index],
      original: pages[index].original ?? pages[index].sheet, named: "Straighten Page", move, during: gesture)
  }

  /// Keeps a part of each page and cuts off the rest. Marks move with the page. Those on what is cut off go out of
  /// sight with it, and are kept for when it comes back: what was blacked out must not be uncovered then.
  ///
  /// - Parameter areas: What is kept, measured on the page as it is seen.
  public mutating func crop(_ areas: [Page.ID: CGRect], during gesture: Gesture? = nil) throws {
    var edits: [History.Edit] = []
    for page in pages {
      guard let area = areas[page.id]?.intersection(CGRect(origin: .zero, size: page.size)), !area.isNull,
        area.width < page.size.width - 0.5 || area.height < page.size.height - 0.5
      else { continue }
      let sheet = page.sheet.trimmed(to: area)
      guard Sheet.isUsable(sheet.size), area.width >= 18, area.height >= 18 else { throw Problem.pictureTooLarge }
      let marks = page.everyMark.map { $0.moved(by: -area.minX, -area.minY) }
      edits.append(.sheet(page.id, sheet, original: page.original, marks: marks))
    }
    guard !edits.isEmpty else { return }
    perform(
      edits.count == 1 ? "Crop Page" : "Crop Pages", on: edits.count == 1 ? areas.keys.first : nil, edits,
      during: gesture)
  }

  /// Shows all of a page again that was cropped, with the marks where they belong on it.
  public mutating func uncrop(_ ids: [Page.ID]) {
    let edits = pages.filter { ids.contains($0.id) && $0.isTrimmed }.map { page -> History.Edit in
      var sheet = page.sheet
      sheet.trim = nil
      let corner = CGPoint.zero.applying(page.sheet.fromFile.inverted()).applying(sheet.fromFile)
      let marks = page.everyMark.map { $0.moved(by: corner.x, corner.y) }
      return .sheet(page.id, sheet, original: page.original, marks: marks)
    }
    if !edits.isEmpty { perform("Uncrop", on: ids.count == 1 ? ids.first : nil, edits) }
  }

  /// Shows again what was on the page before a picture took its place, also long after that.
  public mutating func restoreOriginal(
    of id: Page.ID, movingMarksBy move: ((CGPoint) -> CGPoint)? = nil
  ) throws {
    guard let index = index(of: id), let original = pages[index].original else { return }
    try show(original, on: pages[index], original: nil, named: "Use Original Page", move)
  }

  private mutating func show(
    _ sheet: Sheet, on page: Page, original: Sheet?, named name: String,
    _ move: ((CGPoint) -> CGPoint)?, during gesture: Gesture? = nil
  ) throws {
    guard page.everyMark.isEmpty || move != nil else { throw Problem.marksWouldShift }
    // The new picture only has what was left of a cropped page. What was cut off can't be read there any more.
    let marks =
      move.map { move in
        page.everyMark.map { ($0.blackout.map(page.reachesOverCrop) == true ? $0 : $0.elsewhere).followed(move) }
      } ?? []
    let cutOff = Set(page.cutOff.map(\.id))
    guard
      marks.allSatisfy({
        cutOff.contains($0.id) ? $0.isUsable(besides: sheet.size) : $0.isUsable(on: sheet.size)
      })
    else { throw Problem.marksWouldShift }
    perform(name, on: page.id, [.sheet(page.id, sheet, original: original, marks: marks)], during: gesture)
  }

  /// Where a page has to go in `everyPage` to become number `index` of the ones that are sent.
  private func place(for index: Int, among seen: [Page]) -> Int {
    if seen.indices.contains(index) {
      return everyPage.firstIndex { $0.id == seen[index].id } ?? everyPage.count
    }
    guard index > 0, let last = seen.last else { return 0 }
    return (everyPage.firstIndex { $0.id == last.id } ?? everyPage.count - 1) + 1
  }
}

// MARK: - Holding back

/// Something that will not be in the copy: a page that was taken out, or an area blacked out.
public struct HeldItem: Identifiable, Sendable {
  public enum Kind: Sendable {
    /// `gap` is the number it would have among the pages that are sent, for showing it beside the
    /// gap it left.
    case page(Page, gap: Int)
    case area(Blackout, page: Page.ID)
  }

  /// The identity of the page or mark.
  public let id: UUID
  public let kind: Kind
}

extension Packet {
  /// Everything held back, from the first page to the last. Pages that were deleted aren't among it.
  public var heldBack: [HeldItem] {
    var items: [HeldItem] = []
    var gap = 0
    for page in everyPage where !page.isGone {
      if page.isHeld {
        items.append(HeldItem(id: page.id, kind: .page(page, gap: gap)))
        continue
      }
      gap += 1
      for mark in page.marks {
        guard let blackout = mark.blackout else { continue }
        items.append(HeldItem(id: mark.id, kind: .area(blackout, page: page.id)))
      }
    }
    return items
  }

  public mutating func takeOut(_ id: Page.ID) throws { try takeOut([id]) }

  /// Takes pages out of what is sent. They stay in `heldBack`, with their marks.
  public mutating func takeOut(_ ids: [Page.ID]) throws {
    let chosen = pages.map(\.id).filter(ids.contains)
    guard !chosen.isEmpty else { return }
    guard chosen.count < pages.count else { throw Problem.lastPage }
    perform(
      chosen.count == 1 ? "Leave Out Page" : "Leave Out Pages",
      on: chosen.count == 1 ? chosen[0] : nil, [.held(chosen, true)])
  }

  /// Deletes pages for good, also some that were held back. Only undo brings them back. The file they came from still
  /// has them, because it is never changed.
  public mutating func delete(pages ids: [Page.ID], during gesture: Gesture? = nil) throws {
    let chosen = everyPage.filter { ids.contains($0.id) && !$0.isGone }.map(\.id)
    guard !chosen.isEmpty else { return }
    guard pages.contains(where: { !chosen.contains($0.id) }) else { throw Problem.lastPage }
    perform(
      chosen.count == 1 ? "Delete Page" : "Delete Pages", on: chosen.count == 1 ? chosen[0] : nil,
      [.gone(chosen, true)], during: gesture)
  }

  /// Puts back a page between others than the ones it was taken from.
  ///
  /// - Parameter gap: How many of the pages that are sent lie before it then.
  public mutating func putBack(_ id: Page.ID, at gap: Int) {
    guard let page = everyPage.first(where: { $0.id == id }), page.isHeld, !page.isGone,
      (0...pages.count).contains(gap)
    else { return }
    let before = everyPage.map(\.id)
    var order = before.filter { $0 != id }
    let place =
      gap < pages.count
      ? order.firstIndex(of: pages[gap].id)
      : pages.last.flatMap { order.firstIndex(of: $0.id) }.map { $0 + 1 }
    order.insert(id, at: place ?? order.count)
    perform("Put Back Page", on: id, [.held([id], false)] + (order == before ? [] : [.order(order)]))
  }

  /// Puts back a page or uncovers an area, whichever has this identity. A page comes back where it
  /// was among its neighbours, with everything that was on it.
  public mutating func putBack(_ id: HeldItem.ID) {
    if let page = everyPage.first(where: { $0.id == id }) {
      guard page.isHeld, !page.isGone else { return }
      perform("Put Back Page", on: id, [.held([id], false)])
    } else if let page = page(with: id), let mark = page[id], mark.isBlackout {
      perform(
        "Put Back", on: page.id, at: mark.frame, [.mark(id, on: page.id, nil, index: 0)])
    }
  }
}

// MARK: - The original

/// What going back to the original would take away, for saying it before.
public struct Departures: Equatable, Sendable {
  /// What is on the pages, also on those that are left out.
  public var made = WorkTally()
  /// Pages that came from elsewhere, by the name of their file. A blank page has none, and neither has a photo whose
  /// file isn't known.
  public var added: [(name: String?, count: Int)] = []
  /// Pages of the original were moved, turned, cropped, straightened or deleted.
  public var isRearranged = false
  /// The page numbers and the watermark that were added.
  public var labels = PageLabels()

  public var isEmpty: Bool { made == WorkTally() && added.isEmpty && !isRearranged && labels.isEmpty }

  public static func == (a: Departures, b: Departures) -> Bool {
    a.made == b.made && a.isRearranged == b.isRearranged && a.labels == b.labels
      && a.added.map(\.name) == b.added.map(\.name) && a.added.map(\.count) == b.added.map(\.count)
  }
}

extension Packet {
  /// A packet of the pages of this one followed by `pages`, as they come from their files and with nothing done to
  /// them: the beginning of a document that was joined from several files. Nothing in it can be undone.
  public func joined(with pages: [Page]) -> Packet {
    var all = pagesInOrder.map { Page($0.bare) }
    var files = sources
    for page in pages {
      let sheet = page.bare
      all.append(Page(sheet))
      if case .file(let file, _) = sheet.content, !files.contains(where: { $0 === file }) { files.append(file) }
    }
    var joined = Packet(everyPage: all, sources: files)
    joined.protected = protected
    return joined
  }

  /// Whether a page shows one of the pages of `original`, however it was turned, cropped or straightened since.
  private func isFrom(_ original: Packet, _ page: Page) -> Bool {
    original.everyPage.contains { $0.shows(sameAs: page) }
  }

  /// What would go with `revert(to:)`.
  public func departures(from original: Packet) -> Departures {
    var departures = Departures()
    departures.made = WorkTally(savedWork)
    let now = pagesInOrder
    let names = Dictionary(
      originals.compactMap { file in file.picture.map { ($0, file.url.lastPathComponent) } },
      uniquingKeysWith: { first, _ in first })
    for page in now where !isFrom(original, page) {
      let name: String? =
        switch (page.original ?? page.sheet).content {
        case .file(let file, _): file.isBlank ? nil : file.url.lastPathComponent
        case .picture(let picture): names[picture.digest]
        }
      if let index = departures.added.firstIndex(where: { $0.name == name }) {
        departures.added[index].count += 1
      } else {
        departures.added.append((name, 1))
      }
    }
    let own = now.filter { isFrom(original, $0) }
    departures.isRearranged = own.map(\.look) != original.pagesInOrder.map(\.look)
    departures.labels = labels
    return departures
  }

  /// Whether the pages are those of `original`, in its order and as they come from their files, with nothing on them
  /// and none left out.
  public func isLike(_ original: Packet) -> Bool {
    let now = everyPage.filter { !$0.isGone }
    return labels.isEmpty && now.map(\.look) == original.pagesInOrder.map(\.look)
      && now.allSatisfy { $0.isSent && $0.everyMark.isEmpty && $0.original == nil }
  }

  /// Puts the pages of `original` in the place of all there are, in its order and with nothing on them. It is one step
  /// for undo, which brings back every page as it was, with everything on it: also those that were added, left out or
  /// deleted. The files they come from stay among the sources.
  ///
  /// - Parameter aside: Says that this step is also about something that only the caller knows: `undo` and `redo`
  ///   return it as `Change.aside`, as for `note(aside:)`.
  public mutating func revert(to original: Packet, aside: UUID? = nil) {
    let fresh = original.pagesInOrder.map { Page($0.bare) }
    guard !fresh.isEmpty, fresh.count <= Limits.pages else { return }
    for file in original.sources where !sources.contains(where: { $0 === file }) { sources.append(file) }
    for file in original.protected where !isOriginal(file.url) { protected.append(file) }
    var edits: [History.Edit] = [
      .remove(everyPage.map(\.id)),
      .insert(fresh.enumerated().map { History.Placed(page: $0.element, index: $0.offset) }),
    ]
    if !labels.isEmpty { edits.append(.labels(PageLabels())) }
    let reverse = edits.map { apply($0) }
    history.record(
      Change(name: "Revert to Original", page: nil, area: nil, aside: aside), reverse, during: nil,
      startingFrom: nil
    ) { _, _ in nil }
  }
}

extension Page {
  /// What it showed before anything was done to it here.
  fileprivate var bare: Sheet {
    var sheet = original ?? sheet
    (sheet.turn, sheet.trim) = (.none, nil)
    return sheet
  }

  /// Whether both show the same page of the same file, or the same picture, before anything was done to them.
  fileprivate func shows(sameAs other: Page) -> Bool {
    switch ((original ?? sheet).content, (other.original ?? other.sheet).content) {
    case (.file(let file, let page), .file(let otherFile, let otherPage)): file === otherFile && page == otherPage
    case (.picture(let picture), .picture(let otherPicture)): picture.digest == otherPicture.digest
    default: false
    }
  }
}

// MARK: - Marks

extension Packet {
  /// Puts a mark on a page, or in place of the one with the same identity.
  ///
  /// Throws rather than ignoring a mark it can't keep, so a blackout is never lost quietly.
  public mutating func add(
    _ mark: Mark, to page: Page.ID, during gesture: Gesture? = nil
  ) throws {
    let existing = self.page(with: mark.id)
    guard existing == nil || existing?.id == page else { throw Problem.unusableMark }
    let name = mark.menuName.adding
    try put(mark, on: page, named: name, during: gesture)
  }

  /// Puts a changed mark in place of the one with the same identity, for changes that have no
  /// function of their own.
  public mutating func replace(
    _ mark: Mark, named name: String? = nil, during gesture: Gesture? = nil
  ) throws {
    guard let page = page(with: mark.id) else { throw Problem.unusableMark }
    let name = name ?? "Change " + mark.menuName.noun
    try put(mark, on: page.id, named: name, during: gesture)
  }

  /// Puts the mark that a drawing was tidied to in its place. It is called what drawing it at once
  /// is called.
  public mutating func tidy(_ mark: Mark) throws {
    try replace(mark, named: mark.menuName.adding)
  }

  /// `distance` counts from where the mark was when the gesture began, so that a drag can be passed
  /// on as it is and nothing adds up. The mark stays on a page with all of it.
  public mutating func move(
    mark id: Mark.ID, by distance: CGSize, during gesture: Gesture? = nil
  ) throws {
    _ = try move([id], by: distance, to: nil, during: gesture)
  }

  /// The same for several marks at once. They go on lying beside each other as they do.
  ///
  /// - Parameter page: Where they go. Nil leaves each on the page it is on. From one page to another
  ///   `distance` goes from the place on the first to the place on the second.
  /// - Returns: How far they have gone. That is less than `distance` if one of them reached the edge.
  @discardableResult
  public mutating func move(
    marks ids: [Mark.ID], by distance: CGSize, to page: Page.ID? = nil, during gesture: Gesture
  ) throws -> CGSize {
    try move(ids, by: distance, to: page, during: gesture)
  }

  private mutating func move(
    _ ids: [Mark.ID], by distance: CGSize, to page: Page.ID?, during gesture: Gesture?
  ) throws -> CGSize {
    let way = Mark.way(
      distance,
      for: try ids.map { id in
        let (now, _, target) = try find(id, goingTo: page)
        return (history.start(of: now, during: gesture), target.size)
      })
    for id in ids {
      try change(
        id, "Move", named: ids.count > 1 ? "Move Marks" : nil, to: page, during: gesture
      ) { mark, size in mark.elsewhere.moved(by: way.width, way.height).whole(on: size) }
    }
    return way
  }

  /// A mark, the page it is on and the one it goes to.
  private func find(_ id: Mark.ID, goingTo target: Page.ID?) throws -> (Mark, Page, Page) {
    guard let page = page(with: id), let mark = page[id],
      let target = target.map({ id in pages.first { $0.id == id } }) ?? page
    else { throw Problem.unusableMark }
    return (mark, page, target)
  }

  /// Drags a handle of a mark to `point`. Like a move, it starts from what the mark was when the
  /// gesture began, so that a drawing that is squeezed flat and pulled out again is as it was.
  public mutating func resize(
    mark id: Mark.ID, _ handle: Mark.Handle, to point: CGPoint, keepingShape: Bool = false,
    during gesture: Gesture? = nil
  ) throws {
    try change(id, "Resize", during: gesture) { mark, size in
      mark.elsewhere.resized(handle, to: point, keepingShape: keepingShape, on: size)
    }
  }

  /// Changes the colour, the width of the line or the size of the letters, whichever are given.
  public mutating func restyle(
    mark id: Mark.ID, ink: Mark.Ink? = nil, width: CGFloat? = nil, textSize: CGFloat? = nil,
    look: PrintLook?? = nil, during gesture: Gesture? = nil
  ) throws {
    guard let page = page(with: id), var mark = page[id] else { throw Problem.unusableMark }
    // A black area that is another colour would no longer be what it is.
    guard mark.cover == nil else { throw Problem.unusableMark }
    if let ink { mark.ink = ink }
    if let width { mark.width = width }
    if textSize != nil || look != nil, case .text(let note) = mark.kind {
      mark.kind = .text(note.with(size: textSize, look: look, on: page.size))
    }
    // One of the inks takes the place of the colour that was matched.
    if ink != nil, case .text(var note) = mark.kind, note.look?.colour != nil {
      note.look?.colour = nil
      mark.kind = .text(note)
    }
    let name = ink != nil && width == nil && textSize == nil ? "Change Colour" : "Change Style"
    try put(mark, on: page.id, named: name, during: gesture)
  }

  /// Changes what a text says. Pass the same gesture for each letter typed. Text with nothing left
  /// in it is gone, and `add` brings it back if typing goes on.
  /// Changes what stands beside a mark in the margin. Without any words, a mark that is only a place for them goes.
  public mutating func setRemark(of id: Mark.ID, to text: String?, during gesture: Gesture? = nil) throws {
    guard let page = page(with: id), var mark = page[id] else { throw Problem.unusableMark }
    let words = text.flatMap { $0.isEmpty ? nil : $0 }
    if words == nil, mark.isPlace { return delete(marks: [id], during: gesture) }
    mark.remark = words
    try put(mark, on: page.id, named: "Write Note", during: gesture)
  }

  public mutating func setText(
    of id: Mark.ID, to text: String, during gesture: Gesture? = nil
  ) throws {
    guard let page = page(with: id), var mark = page[id], case .text(let note) = mark.kind else {
      throw Problem.unusableMark
    }
    if text.isEmpty { return delete(marks: [id], during: gesture) }
    mark.kind = .text(note.with(text, on: page.size))
    try put(mark, on: page.id, named: "Typing", during: gesture)
  }

  /// Changes what is filled in, with the places for the new letters.
  ///
  /// - Parameter area: The blank, if it is longer or shorter now.
  public mutating func setAnswer(
    of id: Mark.ID, to value: String, at place: Answer.Place, in area: CGRect? = nil,
    look: PrintLook?? = nil, during gesture: Gesture? = nil
  ) throws {
    guard let page = page(with: id), var mark = page[id], var answer = mark.answer else {
      throw Problem.unusableMark
    }
    answer.value = value
    answer.place = place
    if let area { answer.area = area }
    if let look { answer.look = look }
    // New places are for the page as it is seen now.
    answer.turn = .none
    mark.kind = .answer(answer)
    try put(mark, on: page.id, named: "Typing", during: gesture)
  }

  /// Deletes marks, all on pages that will be sent. Uncovering a black area is `putBack`, and this
  /// does the same.
  public mutating func delete(marks ids: [Mark.ID], during gesture: Gesture? = nil) {
    var edits: [History.Edit] = []
    var found: [(page: Page.ID, mark: Mark)] = []
    for page in pages {
      for mark in page.marks where ids.contains(mark.id) {
        found.append((page.id, mark))
        edits.append(.mark(mark.id, on: page.id, nil, index: 0))
      }
    }
    guard let first = found.first else { return }
    let verb = first.mark.answer == nil ? "Delete " : "Clear "
    perform(
      found.count == 1 ? verb + first.mark.menuName.noun : "Delete",
      on: first.page, at: first.mark.frame, edits, during: gesture)
  }

  /// Puts a second one beside each and returns their identities.
  @discardableResult
  public mutating func duplicate(marks ids: [Mark.ID], during gesture: Gesture) throws -> [Mark.ID] {
    let marks = try ids.map { try find($0, goingTo: nil) }
    let way = Mark.way(CGSize(width: 12, height: -12), for: marks.map { ($0.0, $0.1.size) })
    return try marks.map { mark, page, _ in
      let twin = mark.twin.elsewhere.moved(by: way.width, way.height).whole(on: page.size)
      try put(twin, on: page.id, named: "Duplicate " + mark.menuName.noun, during: gesture)
      return twin.id
    }
  }

  private mutating func change(
    _ id: Mark.ID, _ verb: String, named name: String? = nil, to target: Page.ID? = nil,
    during gesture: Gesture?, _ change: (Mark, _ page: CGSize) -> Mark
  ) throws {
    let (now, page, target) = try find(id, goingTo: target)
    let start = history.start(of: now, during: gesture)
    try put(
      change(start, target.size), on: target.id, from: page.id,
      named: name ?? "\(verb) \(now.menuName.noun)", during: gesture, startingFrom: start)
  }

  /// - Parameter before: The page it is on now, if that is another one.
  private mutating func put(
    _ mark: Mark, on id: Page.ID, from before: Page.ID? = nil, named name: String,
    during gesture: Gesture?, startingFrom start: Mark? = nil
  ) throws {
    guard let page = pages.first(where: { $0.id == id }) else { throw Problem.unusableMark }
    var mark = mark
    if var blackout = mark.cover {
      let edges = [blackout.area.minX, blackout.area.minY, blackout.area.maxX, blackout.area.maxY]
      // Cutting it would turn a place that can't be known into one that looks right.
      guard edges.allSatisfy(\.isFinite) else { throw Problem.unusableMark }
      // One without an end is cut to what a page can have, so that it can be kept and turned.
      blackout.area = blackout.area.intersection(
        CGRect(origin: .zero, size: page.size)
          .insetBy(dx: -Limits.pageSide / 2, dy: -Limits.pageSide / 2))
      mark.kind = .blackout(blackout)
      mark.ink = .black
    } else {
      mark = mark.kept(on: page.size)
    }
    guard mark.isUsable(on: page.size) else { throw Problem.unusableMark }
    let existing = page[mark.id]
    // One that is cut off comes back some day, and must not have lost its place to another one.
    guard !page.cutOff.contains(where: { $0.id == mark.id }) else { throw Problem.unusableMark }
    guard existing != nil || page.everyMark.count < Limits.marksPerPage else {
      throw Problem.tooManyMarks
    }
    guard existing != mark else { return }
    var edits: [History.Edit] = []
    if let before, before != id { edits.append(.mark(mark.id, on: before, nil, index: 0)) }
    // Carried to another page and back, it lies between the same marks again.
    let index = history.index(of: mark.id, on: id, during: gesture) ?? page.everyMark.count
    edits.append(.mark(mark.id, on: id, mark, index: index))
    perform(name, on: id, at: mark.frame, edits, during: gesture, startingFrom: start)
  }
}

extension Mark {
  /// The same mark once more, with an identity of its own.
  public var twin: Mark {
    var twin = Mark(kind, ink: ink, width: width)
    (twin.fill, twin.isDashed) = (fill, isDashed)
    return twin
  }

  /// What it is called in the Edit menu, such as *Undo Draw Circle* and *Undo Move Circle*.
  fileprivate var menuName: (noun: String, adding: String) {
    switch kind {
    case .pen: ("Drawing", "Draw")
    case .highlighter, .highlight: ("Highlight", "Highlight")
    case .line: ("Line", "Draw Line")
    case .arrow: ("Arrow", "Draw Arrow")
    case .box: ("Box", "Draw Box")
    case .circle: ("Circle", "Draw Circle")
    case .figure(let figure):
      switch figure.form {
      case .star: ("Star", "Draw Star")
      case .hexagon: ("Hexagon", "Draw Hexagon")
      case .bubble: ("Speech Bubble", "Draw Speech Bubble")
      }
    case .stamp: ("Stamp", "Stamp")
    case .text: ("Text", "Add Text")
    case .answer: ("Answer", "Fill In")
    case .signature: ("Signature", "Sign")
    case .blackout(let area): area.paper == nil ? ("Black Area", "Black Out") : ("White Area", "White Out")
    case .place: remark == nil ? ("Bookmark", "Add Bookmark") : ("Note", "Write Note")
    }
  }
}

// MARK: - What is under black

extension Packet {
  /// Those with black that says nothing yet, in their order, also if they are left out.
  public var pagesWithBlind: [Page] { everyPage.filter { !$0.isGone && $0.hasBlind } }

  /// Writes down what is printed under black that says nothing yet. Nobody has done anything to the document with that: it
  /// is no step for undo, and what was undone can still be done again.
  ///
  /// - Parameter texts: Empty where nothing is printed, so that nobody has to look there again.
  public mutating func learn(_ texts: [Mark.ID: String]) {
    guard !texts.isEmpty else { return }
    var all = everyPage
    for place in all.indices where all[place].everyMark.contains(where: { texts[$0.id] != nil }) {
      all[place].everyMark = all[place].everyMark.map { mark in
        // One with more words than can be kept is read for each copy.
        guard var cover = mark.blackout, cover.text == nil, let text = texts[mark.id],
          text.utf8.count <= Limits.coveredTextLength
        else { return mark }
        cover.text = text
        var mark = mark
        mark.kind = .blackout(cover)
        return mark
      }
    }
    everyPage = all
  }

  /// The same with what was read to find out what is hidden, which can be on a part that was cropped off.
  public mutating func learn(from hidden: Hidden) { learn(hidden.read(in: self)) }
}

// MARK: - Changing the list

extension Packet {
  private mutating func perform(
    _ name: String, on page: Page.ID?, at area: CGRect? = nil, _ edits: [History.Edit],
    during gesture: Gesture? = nil, startingFrom start: Mark? = nil
  ) {
    let reverse = edits.map { apply($0) }
    history.record(
      Change(name: name, page: page, area: area), reverse, during: gesture, startingFrom: start
    ) { id, page in
      everyPage.first { $0.id == page }?.everyMark.first { $0.id == id }
    }
  }

  /// Carries out one edit and returns the one that takes it back.
  mutating func apply(_ edit: History.Edit) -> History.Edit {
    switch edit {
    case .mark(let id, let page, let mark, let index):
      guard let place = everyPage.firstIndex(where: { $0.id == page }) else { return edit }
      let marks = everyPage[place].everyMark
      let existing = marks.firstIndex { $0.id == id }
      switch (existing, mark) {
      case (let existing?, let mark?): everyPage[place].everyMark[existing] = mark
      case (let existing?, nil): everyPage[place].everyMark.remove(at: existing)
      case (nil, let mark?): everyPage[place].everyMark.insert(mark, at: min(index, marks.count))
      case (nil, nil): break
      }
      return .mark(id, on: page, existing.map { marks[$0] }, index: existing ?? index)

    case .sheet(let id, let sheet, let original, let marks):
      guard let place = everyPage.firstIndex(where: { $0.id == id }) else { return edit }
      let before = everyPage[place]
      var page = before
      (page.sheet, page.original) = (sheet, original)
      page.everyMark = marks
      everyPage[place] = page
      return .sheet(id, before.sheet, original: before.original, marks: before.everyMark)

    case .order(let ids):
      let before = everyPage.map(\.id)
      let byID = Dictionary(uniqueKeysWithValues: everyPage.map { ($0.id, $0) })
      let ordered = ids.compactMap { byID[$0] }
      guard ordered.count == everyPage.count else { return edit }
      everyPage = ordered
      return .order(before)

    case .held(let ids, let isHeld):
      var all = everyPage
      for index in all.indices where ids.contains(all[index].id) { all[index].isHeld = isHeld }
      everyPage = all
      return .held(ids, !isHeld)

    case .gone(let ids, let isGone):
      var all = everyPage
      for index in all.indices where ids.contains(all[index].id) { all[index].isGone = isGone }
      everyPage = all
      return .gone(ids, !isGone)

    case .insert(let placed):
      var all = everyPage
      for item in placed { all.insert(item.page, at: min(item.index, all.count)) }
      everyPage = all
      return .remove(placed.map(\.page.id))

    case .remove(let ids):
      let gone = everyPage.enumerated().filter { ids.contains($0.element.id) }
        .map { History.Placed(page: $0.element, index: $0.offset) }
      everyPage = everyPage.filter { !ids.contains($0.id) }
      return .insert(gone)

    case .labels(let new):
      let before = labels
      labels = new
      return .labels(before)

    case .aside: return .aside
    }
  }
}
