import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Marks that are on a page already: how they look, where they are, and whether they stay.

extension DocumentModel {
  public var selected: (page: Page, mark: Mark)? {
    guard let id = selectedMark, let page = packet.page(with: id), let mark = page[id] else {
      return nil
    }
    return (page, mark)
  }

  // MARK: Style

  /// The tool whose options are shown: the one in hand, or the one that made the selected mark.
  public var styledTool: TrayTool? {
    if tool != nil, selectedMark == nil { return tool }
    guard let kind = selected?.mark.kind else { return tool }
    switch kind {
    case .pen, .highlighter, .line, .arrow, .box, .circle: return .draw
    case .text: return .text
    case .answer, .signature, .blackout: return nil
    }
  }

  /// The colours that go with what is being drawn.
  public var swatches: [Swatch] {
    let isHighlighter =
      if case .highlighter = selected?.mark.kind {
        true
      } else {
        selectedMark == nil && options.draw.shape == .highlighter
      }
    return isHighlighter && styledTool == .draw ? Swatch.forHighlighter : Swatch.standard
  }

  public func setOptions(_ new: ToolOptions) {
    let old = options
    guard new != old else { return }
    options = new
    if new.draw.shape != old.draw.shape {
      // A highlighter starts yellow, and nothing else can be.
      if new.draw.shape == .highlighter { options.draw.colour = .yellow }
      if old.draw.shape == .highlighter, options.draw.colour == .yellow {
        options.draw.colour = .rust
      }
    }
    restyleSelected(from: old)
    if typing?.target == .text { restyleTyped(from: old) }
    desk?.handChanged()
  }

  private func restyleSelected(from old: ToolOptions) {
    guard let mark = selected?.mark else { return }
    let draw = options.draw
    switch mark.kind {
    case .text:
      let text = options.text
      change {
        try $0.restyle(
          mark: mark.id, ink: text.colour == old.text.colour ? nil : text.colour.ink,
          textSize: text.size == old.text.size ? nil : CGFloat(text.size))
      }
    case .pen, .highlighter, .line, .arrow, .box, .circle:
      if draw.shape != old.draw.shape { return select(nil) }
      change {
        try $0.restyle(
          mark: mark.id, ink: draw.colour == old.draw.colour ? nil : draw.colour.ink,
          width: draw.width == old.draw.width ? nil : draw.lineWidth)
      }
    case .answer, .signature, .blackout: break
    }
  }

  private func restyleTyped(from old: ToolOptions) {
    let text = options.text
    textStart.size = CGFloat(text.size)
    guard let typing, page(typing.page)?[typing.mark] != nil else { return }
    typingPace.rest()
    change {
      try $0.restyle(
        mark: typing.mark, ink: text.colour == old.text.colour ? nil : text.colour.ink,
        textSize: text.size == old.text.size ? nil : CGFloat(text.size))
    }
    desk?.typedTextChanged()
  }

  /// Shows in the options how a mark looks, so that changing one thing leaves the rest.
  func takeStyle(of id: Mark.ID) {
    guard let mark = packet.page(with: id)?[id] else { return }
    var draw = options.draw
    switch mark.kind {
    case .text(let note):
      options.text.size = Int(note.size.rounded())
      if let colour = Swatch(mark.ink) { options.text.colour = colour }
      return
    case .pen: draw.shape = .pen
    case .highlighter: draw.shape = .highlighter
    case .line, .arrow: draw.shape = .arrow
    case .box: draw.shape = .box
    case .circle: draw.shape = .circle
    case .answer, .signature, .blackout: return
    }
    if let colour = Swatch(mark.ink) { draw.colour = colour }
    draw.width =
      LineWidth.allCases.min {
        abs(draw.with($0).lineWidth - mark.width) < abs(draw.with($1).lineWidth - mark.width)
      } ?? draw.width
    options.draw = draw
  }

  // MARK: Changing one

  public func add(_ mark: Mark, to page: Page.ID, during gesture: Packet.Gesture? = nil) {
    change { try $0.add(mark, to: page, during: gesture) }
  }

  public func move(_ mark: Mark.ID, by distance: CGSize, during gesture: Packet.Gesture) {
    change { try $0.move(mark: mark, by: distance, during: gesture) }
  }

  public func resize(
    _ mark: Mark.ID, _ handle: Mark.Handle, to point: CGPoint, keepingShape: Bool,
    during gesture: Packet.Gesture
  ) {
    change {
      try $0.resize(
        mark: mark, handle, to: point, keepingShape: keepingShape, during: gesture)
    }
  }

  public func cancel(_ gesture: Packet.Gesture) { change(moves: true) { $0.cancel(gesture) } }

  /// Moves the selected mark with the arrow keys.
  public func nudge(_ distance: CGSize, during gesture: Packet.Gesture?) {
    guard let mark = selectedMark else { return }
    change { try $0.move(mark: mark, by: distance, during: gesture) }
    if let (page, mark) = selected { desk?.reveal(page.id, mark.frame, isGentle: false) }
  }

  public func duplicateSelected() {
    guard let mark = selected?.mark, mark.answer == nil else { return }
    var twin: Mark.ID?
    change { twin = try $0.duplicate(mark: mark.id) }
    if let twin { select(twin) }
  }

  public func deleteSelected() {
    guard let mark = selectedMark else { return }
    selectedMark = nil
    change(moves: true) { $0.delete(marks: [mark]) }
    desk?.handChanged()
  }
}

extension DrawOptions {
  /// A highlighter is as wide as a line of print, and everything else as a pen.
  public var lineWidth: CGFloat {
    guard shape == .highlighter else { return width.points }
    return switch width {
    case .thin: 9
    case .medium: 14
    case .thick: 20
    }
  }

  func with(_ width: LineWidth) -> DrawOptions {
    var options = self
    options.width = width
    return options
  }
}
