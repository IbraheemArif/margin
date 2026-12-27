import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// What lies over the paper and isn't on it: the frame round a selected mark with its handles, the
/// words that are selected or were found, and the selection and caret of text being typed. It is
/// measured on the desk, so it stays as fine as it is however large the page is shown, also while a
/// hand leads that and everything on the desk is seen larger than it is.
@MainActor
final class DeskOverlay {
  private let found = StillLayer()
  private let words = StillLayer()
  private let selection = StillLayer()
  /// Round the private place that the keys are at.
  private let place = StillLayer()
  private let frame = CAShapeLayer()
  /// Round each of several marks, inside the frame round all of them.
  private let single = CAShapeLayer()
  private let handles = CAShapeLayer()
  private let caret = StillLayer()
  private let composing = CAShapeLayer()
  private let drop = StillLayer()
  /// Round the printed line that can be changed where the pointer is.
  private let line = StillLayer()
  /// Round the text that is being typed.
  private let written = StillLayer()
  /// Dims what will be cut off.
  private let cut = CAShapeLayer()
  private(set) var caretFrame: CGRect?
  /// What going through proposes, pale in its blank. It lies on the page, so that it turns and moves with it.
  private var proposal: (shown: Proposal, layer: CALayer)?
  private struct Proposal: Equatable {
    let place: BlankPlace
    let value: String
    let blank: FormBlank
    let scale: CGFloat
  }
  /// Whether somebody asked their Mac for more contrast. A test says it itself.
  var isStrong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
  private var contrastChanges: Task<Void, Never>?
  /// How large a point of the screen is on the desk. It is one, but for the time that a hand leads the size.
  private var point: CGFloat = 1
  /// What is laid out again when that changes, because it has a measure of its own: how wide a line is, how round a corner,
  /// and how far something is from what it is round.
  private var measured: [Part: [Measured]] = [:]
  private enum Part { case marks, found, line, typing }
  private struct Measured {
    /// Where it is on the desk, if there can be so many that only those in sight are laid out again.
    let area: CGRect?
    let work: (_ point: CGFloat) -> Void
  }
  /// How wide a line is that has to be seen.
  private func width(_ usual: CGFloat) -> CGFloat { isStrong ? max(usual, 2) : usual }
  /// Colours the paper and leaves the letters as dark as they are.
  private static let ink = "multiplyBlendMode"

  /// These layers fade and glide by themselves otherwise.
  private static let still: [String: any CAAction] = [
    "path": NSNull(), "hidden": NSNull(), "onOrderIn": NSNull(), "position": NSNull(), "bounds": NSNull(),
    "lineWidth": NSNull(), "lineDashPattern": NSNull(),
  ]

  init(in host: CALayer) {
    for line in [frame, single, handles, composing] {
      line.actions = Self.still
      line.fillColor = nil
      line.strokeColor = Palette.find.cgColor
    }
    handles.fillColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    caret.backgroundColor = Palette.find.cgColor
    caret.isHidden = true
    drop.backgroundColor = Palette.sage.cgColor
    drop.cornerRadius = 1.5
    drop.isHidden = true
    for line in [line, written] {
      line.borderColor = Palette.find.cgColor
      line.cornerCurve = .continuous
      line.isHidden = true
    }
    cut.actions = Self.still
    cut.fillRule = .evenOdd
    cut.fillColor = Palette.shade.opacity(0.55).cgColor
    let all = [
      cut, found, place, words, selection, line, written, single, frame, handles, composing, caret, drop,
    ]
    for layer in all {
      host.addSublayer(layer)
    }
  }

  deinit { contrastChanges?.cancel() }

  /// It can be changed while a document is open.
  private func followContrast(_ desk: DeskController) {
    guard contrastChanges == nil else { return }
    let changes = NSWorkspace.shared.notificationCenter.notifications(
      named: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification
    ).map { _ in }
    contrastChanges = Task { [weak self, weak desk] in
      for await _ in changes {
        guard let self, let desk else { return }
        isStrong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        update(desk)
      }
    }
  }

  func update(_ desk: DeskController) {
    followContrast(desk)
    line.borderWidth = width(1) * point
    single.opacity = isStrong ? 1 : 0.35
    showSelectedMarks(desk)
    showSelectedWords(desk)
    showFound(desk)
    showCrop(desk)
    showProposal(desk)
  }

  // MARK: What keeps its measure

  /// While a hand leads the size of the pages, this lies under the same transform as they do. With each picture of the
  /// screen everything that has a measure of its own gets it back.
  ///
  /// - Parameter seen: What is seen of the desk as it is laid out. Once nothing leads any more, all of it gets its
  ///   measures back, because some of that was seen on the way.
  func keepMeasures(at point: CGFloat, in seen: CGRect) {
    self.point = point
    for thing in measured.values.joined() where point == 1 || thing.area.map(seen.intersects) ?? true {
      thing.work(point)
    }
  }

  private func measure(_ part: Part, at area: CGRect? = nil, _ work: @escaping (_ point: CGFloat) -> Void) {
    measured[part, default: []].append(Measured(area: area, work: work))
    work(point)
  }

  // MARK: What is proposed

  private func showProposal(_ desk: DeskController) {
    let model = desk.model
    guard let (place, value) = model.proposalInHand, let page = model.page(place.page),
      let blank = model.blank(at: place), let paper = desk.pageLayers[place.page]?.live,
      let sheet = desk.sheet(of: place.page)
    else {
      proposal?.layer.removeFromSuperlayer()
      proposal = nil
      return
    }
    let shown = Proposal(place: place, value: value, blank: blank, scale: desk.pixels * sheet.scale.width)
    if let proposal, proposal.shown == shown, proposal.layer.superlayer === paper { return }
    proposal?.layer.removeFromSuperlayer()
    proposal = nil
    let set = model.engines.forms.placement(of: value, in: blank, on: page)
    guard let letters = set.place,
      let layer = Mark(
        .answer(Answer(value, place: letters, area: set.area ?? blank.area, blank: blank.id, look: blank.look))
      )
      .picture(on: page, scale: shown.scale)
    else { return }
    // Pale enough that nobody takes it for written, and dark enough to be read.
    layer.opacity = 0.4
    paper.addSublayer(layer)
    proposal = (shown, layer)
  }

  private func showCrop(_ desk: DeskController) {
    guard let crop = desk.model.cropping, let sheet = desk.sheet(of: crop.page) else { return cut.path = nil }
    let area = sheet.onDesk(crop.area)
    let dim = CGMutablePath()
    dim.addRect(sheet.frame)
    dim.addRect(area)
    cut.path = dim
    frame.opacity = isStrong ? 1 : 0.75
    (frame.path, single.path) = (CGPath(rect: area, transform: nil), nil)
    // There is no frame round marks then.
    measured[.marks] = []
    measure(.marks) { [frame, handles, line = width(1), dot = width(1.5), places = crop.box.handles.values] point in
      (frame.lineWidth, handles.lineWidth) = (line * point, dot * point)
      handles.path = Self.dots(at: places.map(sheet.onDesk), across: 9 * point)
    }
  }

  private static func dots(at places: [CGPoint], across width: CGFloat) -> CGPath {
    let dots = CGMutablePath()
    for place in places {
      dots.addEllipse(in: CGRect(x: place.x - width / 2, y: place.y - width / 2, width: width, height: width))
    }
    return dots
  }

  // MARK: The selected marks

  /// A frame round it, or one round several of a page, because one drag takes all of them along. Also one round the black
  /// area that the pointer is on the note of.
  private func showSelectedMarks(_ desk: DeskController) {
    let singles = CGMutablePath()
    let picked = desk.model.pickedMarks
    let isSeveral = picked.count > 1
    var around: [Page.ID: CGRect] = [:]
    // Everything that has a frame round it, and how far that is from it.
    var framed: [(area: CGRect, room: CGFloat)] = []
    for (page, mark) in picked {
      // Lines are held at their ends, and a box round one would only be in the way.
      guard let sheet = desk.sheet(of: page.id), mark.hasFrame || isSeveral else { continue }
      let area = sheet.onDesk(mark.frame)
      if isSeveral {
        singles.addRect(area)
        around[page.id] = around[page.id, default: .null].union(area)
      } else {
        framed.append((area, Mark.room))
      }
    }
    if let (page, mark) = desk.model.pointedArea, let sheet = desk.sheet(of: page.id) {
      framed.append((sheet.onDesk(mark.frame), Mark.room))
    }
    framed += around.values.map { ($0, 6) }
    frame.opacity = isSeveral || isStrong ? 1 : 0.75
    single.path = singles
    // Several can be moved together, but not be resized.
    let held = picked.count == 1 ? desk.sheet(of: picked[0].page.id).map { (picked[0].mark, $0) } : nil
    measured[.marks] = []
    measure(.marks) { [frame, single, handles, line = width(isSeveral ? 1.5 : 1), dot = width(1.5)] point in
      let frames = CGMutablePath()
      for (area, room) in framed { frames.addRect(area.insetBy(dx: -room * point, dy: -room * point)) }
      (frame.lineWidth, single.lineWidth, handles.lineWidth) = (line * point, point, dot * point)
      let dots = held.map { mark, sheet in Array(mark.dots(on: sheet, room: Mark.room * point).values) } ?? []
      (frame.path, handles.path) = (frames, Self.dots(at: dots, across: 8 * point))
    }
  }

  /// The marks that have a frame of their own inside the one round all of them, and how wide the line round that is.
  var singleFrames: (count: Int, line: CGFloat) {
    var count = 0
    single.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { count += 1 } }
    return (count, frame.lineWidth)
  }

  /// How wide the frame round a mark is, how large the dots are that lie on it, and where it is on the desk.
  var measures: (line: CGFloat, dot: CGFloat, area: CGRect) {
    let area = framedArea ?? .null
    return (frame.lineWidth, (handles.path?.boundingBoxOfPath.width ?? 0) - area.width, area)
  }
  /// The caret as it is drawn now, on the desk.
  var caretSeen: CGRect { caret.frame }

  /// What has a frame round it, on the desk.
  var framedArea: CGRect? { frame.path.flatMap { $0.isEmpty ? nil : $0.boundingBoxOfPath } }

  // MARK: Selected words

  private func showSelectedWords(_ desk: DeskController) {
    words.sublayers?.forEach { $0.removeFromSuperlayer() }
    for (page, letters) in desk.model.selectedLetters {
      guard desk.pageLayers[page.id] != nil, let sheet = desk.sheet(of: page.id),
        let text = desk.model.texts.text(on: page)
      else { continue }
      for area in text.areas(of: letters, except: page.blackAreas) {
        add(sheet.onDesk(area), to: words)
      }
    }
  }

  private func add(_ area: CGRect, to layer: CALayer) {
    let chosen = StillLayer()
    chosen.frame = area
    chosen.backgroundColor = Palette.find.opacity(0.24).cgColor
    chosen.compositingFilter = Self.ink
    layer.addSublayer(chosen)
  }

  // MARK: What was found

  private func showFound(_ desk: DeskController) {
    found.sublayers?.forEach { $0.removeFromSuperlayer() }
    measured[.found] = []
    for change in desk.model.differences {
      guard desk.pageLayers[change.page] != nil, let sheet = desk.sheet(of: change.page) else { continue }
      for area in change.areas {
        let layer = StillLayer()
        measureWash(layer, over: sheet.onDesk(area))
        // Where something was only taken out there is nothing new to be lit.
        layer.backgroundColor = Palette.pencilOnGreen.opacity(change.after.isEmpty ? 0.12 : 0.34).cgColor
        layer.compositingFilter = Self.ink
        found.addSublayer(layer)
      }
    }
    place.sublayers?.forEach { $0.removeFromSuperlayer() }
    if let hiding = desk.model.hiding { return showPrivate(hiding, desk) }
    guard desk.model.find.isOpen else { return }
    let current = desk.model.currentFound
    // There can be thousands. Only those on pages near the window are drawn.
    for place in desk.model.foundPlaces {
      guard desk.pageLayers[place.page] != nil, let sheet = desk.sheet(of: place.page) else {
        continue
      }
      for area in place.areas {
        let layer = StillLayer()
        measureWash(layer, over: sheet.onDesk(area), line: place == current ? width(1.5) : 0)
        layer.backgroundColor =
          place == current
          ? Palette.found.opacity(0.34).cgColor : Palette.found.opacity(0.22).cgColor
        if place == current { layer.borderColor = Palette.find.cgColor }
        layer.compositingFilter = Self.ink
        found.addSublayer(layer)
      }
    }
  }

  /// A wash over words, a little larger than they are.
  private func measureWash(_ layer: CALayer, over words: CGRect, line: CGFloat = 0) {
    layer.cornerCurve = .continuous
    measure(.found, at: words) { point in
      layer.frame = words.insetBy(dx: -2 * point, dy: -point)
      (layer.cornerRadius, layer.borderWidth) = (2 * point, line * point)
    }
  }

  /// What will be black is dark already, and can still be read. What stays as it is has only a line round it. The one that
  /// was gone to is green, like a blank that is being filled in.
  private func showPrivate(_ hiding: Hiding, _ desk: DeskController) {
    // There can be a hundred thousand. Only those on pages near the window are asked for.
    for page in desk.pageLayers.keys {
      guard let sheet = desk.sheet(of: page) else { continue }
      for index in hiding.places(on: page) where hiding.isMarked(index) {
        let (item, isCovered, isInHand) = (hiding.found[index].place, hiding.isCovered(index), hiding.inHand == index)
        for (number, area) in item.areas.enumerated() {
          let place = sheet.onDesk(area)
          let gap = item.gaps.indices.contains(number) ? item.gaps[number] : FoundPlace.Gap()
          let layer = CAShapeLayer()
          layer.actions = Self.still
          let line = width(isInHand ? 2 : isCovered ? 1.5 : 1)
          measure(.found, at: place) { point in
            let frame = Self.frame(round: place, gap, scale: area.width > 0 ? place.width / area.width : 1, point)
            layer.frame = frame
            // The line lies inside, so that it never touches the next word.
            let inside = CGRect(origin: .zero, size: frame.size).insetBy(dx: line * point / 2, dy: line * point / 2)
            layer.path = RoundedRectangle.rounded(2.5 * point).path(in: inside).cgPath
            layer.lineWidth = line * point
            if !isCovered { layer.lineDashPattern = [4 * point, 3 * point].map { $0 as NSNumber } }
          }
          let colour = isInHand ? Palette.find : Palette.shade
          layer.fillColor = isCovered ? colour.opacity(isInHand ? 0.3 : 0.36).cgColor : nil
          layer.strokeColor = colour.opacity(isInHand ? 1 : isCovered ? 0.95 : 0.55).cgColor
          (isInHand ? self.place : found).addSublayer(layer)
        }
      }
    }
  }

  /// A little larger than the words, but only up to the middle of the gap to the next ones.
  private static func frame(round place: CGRect, _ gap: FoundPlace.Gap, scale: CGFloat, _ point: CGFloat) -> CGRect {
    func room(_ gap: CGFloat?) -> CGFloat { (gap.map { min(max($0 * scale / point / 2 - 0.25, 0.5), 3) } ?? 3) * point }
    let (before, after) = (room(gap.before), room(gap.after))
    return CGRect(
      x: place.minX - before, y: place.minY - 2 * point, width: place.width + before + after,
      height: place.height + 4 * point)
  }

  /// Where the keys are among the private places, on the desk.
  var placeInHand: [CGRect] { place.sublayers?.map(\.frame) ?? [] }

  var foundAreas: [CGRect] { found.sublayers?.map(\.frame) ?? [] }

  // MARK: A line to edit

  func showLine(_ area: CGRect?) {
    line.isHidden = area == nil
    measured[.line] = []
    if let area { measureFrame(line, round: area, line: width(1), as: .line) }
  }

  /// A thin line round words, with a little room between.
  private func measureFrame(_ layer: CALayer, round words: CGRect, line width: CGFloat = 1, as part: Part) {
    measure(part) { point in
      layer.frame = words.insetBy(dx: -4 * point, dy: -2.5 * point)
      (layer.cornerRadius, layer.borderWidth) = (3 * point, width * point)
    }
  }

  var typingFrame: CGRect? { written.isHidden ? nil : written.frame }

  var editableLine: CGRect? { line.isHidden ? nil : line.frame }

  // MARK: What is in hand

  /// What a click would put down, pale under the pointer, in the size and at the angle it will have.
  ///
  /// - Parameter point: Where the pointer is. Nil if it isn't over the desk.
  func showInHand(_ desk: DeskController, at point: DeskPoint?) {
    // Asked with every movement of the pointer, and nearly always there is nothing.
    guard let thing = desk.model.carried, let point, point.isOnPage, let paper = desk.pageLayers[point.page.id]?.live
    else {
      if inHand != nil {
        inHand?.layer.removeFromSuperlayer()
        inHand = nil
      }
      return
    }
    let scale = desk.pixels * point.scale
    // Near the place it was worked out for it only goes along.
    if var known = inHand, known.thing == thing, known.scale == scale, known.layer.superlayer === paper,
      hypot(known.at.x - point.point.x, known.at.y - point.point.y) < 16, known.mark.answer == nil
    {
      known.layer.position.x += point.point.x - known.now.x
      known.layer.position.y -= point.point.y - known.now.y
      known.now = point.point
      inHand = known
      return
    }
    inHand?.layer.removeFromSuperlayer()
    inHand = nil
    guard let mark = desk.model.carriedMark(at: point.point, on: point.page),
      let layer = mark.picture(on: point.page, scale: scale)
    else { return }
    layer.opacity = 0.4
    paper.addSublayer(layer)
    inHand = InHand(thing: thing, mark: mark, scale: scale, at: point.point, now: point.point, layer: layer)
  }

  private struct InHand {
    let thing: SavedThing.ID
    let mark: Mark
    let scale: CGFloat
    /// Where it was worked out for, and where it is now.
    let at: CGPoint
    var now: CGPoint
    let layer: CALayer
  }
  private var inHand: InHand?
  var markInHand: Mark? { inHand?.mark }

  // MARK: Files from outside

  /// A line across the paper where they will go.
  func showDrop(at line: CGRect?) {
    drop.isHidden = line == nil
    if let line { drop.frame = line }
  }

  var dropLine: CGRect? { drop.isHidden ? nil : drop.frame }

  // MARK: Typing

  /// - Parameters:
  ///   - area: What the text takes up. Nil in a blank, which has a colour of its own.
  ///   - caret: Nil while words are selected, or while nothing is typed.
  ///   - marked: Words an input method is still working on.
  ///   - blinksOn: Nobody typed or moved it. Only the paper lies elsewhere, and it goes on blinking as it did.
  func showTyping(
    in area: CGRect? = nil, caret place: Caret?, selected: [CGRect], marked: [CGRect], blinksOn: Bool = false
  ) {
    measured[.typing] = []
    written.isHidden = area == nil
    if let area { measureFrame(written, round: area, as: .typing) }
    selection.sublayers?.forEach { $0.removeFromSuperlayer() }
    for area in selected { add(area, to: selection) }
    measure(.typing) { [composing] point in
      let lines = CGMutablePath()
      for area in marked {
        let y = area.maxY + 0.5 * point
        lines.addLines(between: [CGPoint(x: area.minX, y: y), CGPoint(x: area.maxX - point, y: y)])
      }
      (composing.path, composing.lineWidth) = (lines, point)
    }
    caretFrame = place?.frame(at: 1)
    guard let place else {
      caret.isHidden = true
      caret.removeAnimation(forKey: "blink")
      return
    }
    let isNew = caret.isHidden
    caret.isHidden = false
    measure(.typing) { [caret] point in caret.frame = place.frame(at: point) }
    if isNew || !blinksOn { blink() }
  }

  /// The line where the next letter goes, on the desk, and how large the page is shown there. It gets a little wider with
  /// the letters, but never thick.
  struct Caret {
    let line: CGRect
    let scale: CGFloat

    func frame(at point: CGFloat) -> CGRect {
      let width = max(1.5, min(1.4 * scale / point, 3)) * point
      // Turned words have a caret that lies down.
      return line.height >= line.width
        ? CGRect(x: line.midX - width / 2, y: line.minY, width: width, height: line.height)
        : CGRect(x: line.minX, y: line.midY - width / 2, width: line.width, height: width)
    }
  }

  /// Solid while typing, and then on and off as everywhere on a Mac.
  private func blink() {
    caret.removeAnimation(forKey: "blink")
    guard !Glide.reducesMotion else { return }
    let blink = CAKeyframeAnimation(keyPath: "opacity")
    blink.values = [1, 1, 0]
    blink.keyTimes = [0, 0.5, 1]
    blink.calculationMode = .discrete
    blink.duration = 1.06
    blink.repeatCount = .infinity
    blink.beginTime = CACurrentMediaTime() + 0.1
    caret.add(blink, forKey: "blink")
  }
}

extension Mark {
  /// How far the frame round a selected mark is from it, in points of the screen.
  static let room: CGFloat = 4.5

  /// A line is held at its ends, and everything else by a frame.
  var hasFrame: Bool {
    switch kind {
    case .line, .arrow, .highlight: false
    default: true
    }
  }

  /// The dots for changing its size, where they are drawn and can be pressed. They lie outside the
  /// mark, so that one that is small can be moved as well.
  func dots(on sheet: DeskLayout.Sheet, room: CGFloat = Self.room) -> [Handle: CGPoint] {
    guard hasFrame else { return handles.mapValues(sheet.onDesk) }
    let area = sheet.onDesk(frame).insetBy(dx: -room, dy: -room)
    return Dictionary(
      uniqueKeysWithValues: handles.keys.map { handle in
        let (x, y) = handle.side
        return (
          handle,
          CGPoint(
            x: area.midX + area.width / 2 * CGFloat(x), y: area.midY - area.height / 2 * CGFloat(y))
        )
      })
  }
}

extension Palette {
  /// Words that were looked for, on white paper.
  static let found = Tint(0x7FC49B)
}
