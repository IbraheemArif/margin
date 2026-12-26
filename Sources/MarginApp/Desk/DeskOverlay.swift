import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// What lies over the paper and isn't on it: the frame round a selected mark with its handles, the
/// words that are selected or were found, and the selection and caret of text being typed. It is
/// measured on the desk, so it stays as fine as it is however large the page is shown.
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
  /// How wide a line is that has to be seen.
  private func width(_ usual: CGFloat) -> CGFloat { isStrong ? max(usual, 2) : usual }
  /// Colours the paper and leaves the letters as dark as they are.
  private static let ink = "multiplyBlendMode"

  init(in host: CALayer) {
    let none: [String: any CAAction] = [
      "path": NSNull(), "hidden": NSNull(), "onOrderIn": NSNull(), "position": NSNull(),
    ]
    for line in [frame, single, handles, composing] {
      line.actions = none
      line.fillColor = nil
      line.strokeColor = Palette.find.cgColor
    }
    single.lineWidth = 1
    handles.fillColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    composing.lineWidth = 1
    caret.backgroundColor = Palette.find.cgColor
    caret.isHidden = true
    drop.backgroundColor = Palette.sage.cgColor
    drop.cornerRadius = 1.5
    drop.isHidden = true
    for line in [line, written] {
      line.borderWidth = 1
      line.borderColor = Palette.find.cgColor
      line.cornerRadius = 3
      line.cornerCurve = .continuous
      line.isHidden = true
    }
    cut.actions = none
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
    (handles.lineWidth, line.borderWidth) = (width(1.5), width(1))
    single.opacity = isStrong ? 1 : 0.35
    showSelectedMarks(desk)
    showSelectedWords(desk)
    showFound(desk)
    showCrop(desk)
    showProposal(desk)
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
    let dots = CGMutablePath()
    for point in crop.box.handles.values.map(sheet.onDesk) {
      dots.addEllipse(in: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9))
    }
    (frame.lineWidth, frame.opacity) = (width(1), isStrong ? 1 : 0.75)
    (frame.path, single.path, handles.path) = (CGPath(rect: area, transform: nil), nil, dots)
  }

  // MARK: The selected marks

  /// A frame round it, or one round several of a page, because one drag takes all of them along. Also one round the black
  /// area that the pointer is on the note of.
  private func showSelectedMarks(_ desk: DeskController) {
    let (frames, singles, dots) = (CGMutablePath(), CGMutablePath(), CGMutablePath())
    let picked = desk.model.pickedMarks
    let isSeveral = picked.count > 1
    var around: [Page.ID: CGRect] = [:]
    for (page, mark) in picked {
      // Lines are held at their ends, and a box round one would only be in the way.
      guard let sheet = desk.sheet(of: page.id), mark.hasFrame || isSeveral else { continue }
      let area = sheet.onDesk(mark.frame)
      if isSeveral {
        singles.addRect(area)
        around[page.id] = around[page.id, default: .null].union(area)
      } else {
        frames.addRect(area.insetBy(dx: -Mark.room, dy: -Mark.room))
      }
    }
    if let (page, mark) = desk.model.pointedArea, let sheet = desk.sheet(of: page.id) {
      frames.addRect(sheet.onDesk(mark.frame).insetBy(dx: -Mark.room, dy: -Mark.room))
    }
    for area in around.values { frames.addRect(area.insetBy(dx: -6, dy: -6)) }
    (frame.lineWidth, frame.opacity) = (width(isSeveral ? 1.5 : 1), isSeveral || isStrong ? 1 : 0.75)
    single.path = singles
    // Several can be moved together, but not be resized.
    if picked.count == 1, let sheet = desk.sheet(of: picked[0].page.id) {
      for point in picked[0].mark.dots(on: sheet).values {
        dots.addEllipse(in: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8))
      }
    }
    (frame.path, handles.path) = (frames, dots)
  }

  /// The marks that have a frame of their own inside the one round all of them, and how wide the line round that is.
  var singleFrames: (count: Int, line: CGFloat) {
    var count = 0
    single.path?.applyWithBlock { if $0.pointee.type == .moveToPoint { count += 1 } }
    return (count, frame.lineWidth)
  }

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
    for change in desk.model.differences {
      guard desk.pageLayers[change.page] != nil, let sheet = desk.sheet(of: change.page) else { continue }
      for area in change.areas {
        let layer = StillLayer()
        layer.frame = sheet.onDesk(area).insetBy(dx: -2, dy: -1)
        layer.cornerRadius = 2
        layer.cornerCurve = .continuous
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
        layer.frame = sheet.onDesk(area).insetBy(dx: -2, dy: -1)
        layer.cornerRadius = 2
        layer.cornerCurve = .continuous
        layer.backgroundColor =
          place == current
          ? Palette.found.opacity(0.34).cgColor : Palette.found.opacity(0.22).cgColor
        if place == current {
          layer.borderWidth = width(1.5)
          layer.borderColor = Palette.find.cgColor
        }
        layer.compositingFilter = Self.ink
        found.addSublayer(layer)
      }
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
          let frame = Self.frame(round: place, gap, scale: area.width > 0 ? place.width / area.width : 1)
          layer.frame = frame
          let line = width(isInHand ? 2 : isCovered ? 1.5 : 1)
          // The line lies inside, so that it never touches the next word.
          let inside = CGRect(origin: .zero, size: frame.size).insetBy(dx: line / 2, dy: line / 2)
          layer.path = RoundedRectangle.rounded(2.5).path(in: inside).cgPath
          let colour = isInHand ? Palette.find : Palette.shade
          layer.fillColor = isCovered ? colour.opacity(isInHand ? 0.3 : 0.36).cgColor : nil
          layer.strokeColor = colour.opacity(isInHand ? 1 : isCovered ? 0.95 : 0.55).cgColor
          layer.lineWidth = line
          if !isCovered { layer.lineDashPattern = [4, 3] }
          (isInHand ? self.place : found).addSublayer(layer)
        }
      }
    }
  }

  /// A little larger than the words, but only up to the middle of the gap to the next ones.
  private static func frame(round place: CGRect, _ gap: FoundPlace.Gap, scale: CGFloat) -> CGRect {
    func room(_ gap: CGFloat?) -> CGFloat { gap.map { min(max($0 * scale / 2 - 0.25, 0.5), 3) } ?? 3 }
    let (before, after) = (room(gap.before), room(gap.after))
    return CGRect(
      x: place.minX - before, y: place.minY - 2, width: place.width + before + after, height: place.height + 4)
  }

  /// Where the keys are among the private places, on the desk.
  var placeInHand: [CGRect] { place.sublayers?.map(\.frame) ?? [] }

  var foundAreas: [CGRect] { found.sublayers?.map(\.frame) ?? [] }

  // MARK: A line to edit

  func showLine(_ area: CGRect?) {
    line.isHidden = area == nil
    if let area { line.frame = area.insetBy(dx: -4, dy: -2.5) }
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
  func showTyping(in area: CGRect? = nil, caret place: CGRect?, selected: [CGRect], marked: [CGRect]) {
    written.isHidden = area == nil
    if let area { written.frame = area.insetBy(dx: -4, dy: -2.5) }
    selection.sublayers?.forEach { $0.removeFromSuperlayer() }
    for area in selected { add(area, to: selection) }
    let lines = CGMutablePath()
    for area in marked {
      lines.addLines(
        between: [
          CGPoint(x: area.minX, y: area.maxY + 0.5), CGPoint(x: area.maxX - 1, y: area.maxY + 0.5),
        ])
    }
    composing.path = lines
    caretFrame = place
    guard let place else {
      caret.isHidden = true
      caret.removeAnimation(forKey: "blink")
      return
    }
    caret.isHidden = false
    caret.frame = place
    blink()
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
  func dots(on sheet: DeskLayout.Sheet) -> [Handle: CGPoint] {
    guard hasFrame else { return handles.mapValues(sheet.onDesk) }
    let area = sheet.onDesk(frame).insetBy(dx: -Self.room, dy: -Self.room)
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
