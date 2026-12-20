import MarginCore
import MarginUI

// What the buttons of the toolbar stand for. What is in hand is said by `tool`, `inHand`, `carried` and `hiding`, and
// which button that lights is said here and nowhere else.

extension DocumentModel {
  /// The tool that is lit. One of them always is.
  public var litTool: ToolbarTool {
    if hiding != nil { return .findPrivate }
    if let carried {
      if carried == Self.today { return .date }
      if carried.hasPrefix(Self.stamp) { return .stamp }
    }
    return switch tool {
    case nil: .select
    case .fill: .fill
    case .text: .text
    case .sign: .sign
    case .draw: Self.tool(for: inHand.draw.shape)
    case .note: .note
    case .editText: .editText
    case .blackOut: inHand.cover == .paper ? .whiteOut : .blackOut
    }
  }

  /// The tool whose options are shown: the one that made the marks that are selected, or else the one that is lit.
  public var toldTool: ToolbarTool {
    guard let mark = styledMarks.first else { return litTool }
    return mark.isText ? .text : mark.isHighlighter ? .highlight : mark.shape == nil ? .draw : .shapes
  }

  private static func tool(for shape: DrawShape) -> ToolbarTool {
    switch shape {
    case .pen: .draw
    case .highlighter: .highlight
    case .arrow, .box, .circle, .line, .star, .hexagon, .bubble: .shapes
    }
  }

  /// A press on a tool. A second one puts it down again.
  public func press(_ tool: ToolbarTool) {
    if tool == .findPrivate, hiding != nil { return endHiding() }
    if carried != nil, tool == litTool { return thinkBetterOfCarried() }
    pickUp(tool == litTool ? .select : tool)
  }

  /// - Parameter opensPad: Whether Sign asks for a signature if there is none. A letter never opens a sheet.
  public func pickUp(_ tool: ToolbarTool, opensPad: Bool = true) {
    switch tool {
    case .select: choose(nil)
    case .fill: choose(.fill)
    case .text: choose(.text)
    case .sign: choose(.sign, opensPad: opensPad)
    case .highlight: choose(.highlighter)
    case .draw: choose(.pen)
    case .shapes: choose(lastShape)
    case .whiteOut: cover(with: .paper)
    case .blackOut: cover(with: .black)
    case .note: pickUpNote()
    case .editText: choose(.editText)
    case .date: carry(Self.today)
    case .stamp: carry(Self.stamp + lastStamp)
    case .findPrivate: beginHiding()
    }
  }

  /// A letter picks up its tool, unless it may be meant for something else. Returns false if it does nothing.
  func choose(letter: Character) -> Bool {
    guard let tool = ToolbarTool(key: letter), typing == nil, activeBlank == nil, selectedMarks.isEmpty,
      !hasSelectedWords || tool.takesSelectedWords
    else { return false }
    pickUp(tool, opensPad: false)
    return true
  }

  // MARK: Covering

  /// Each of the two colours remembers whether it covers words or areas.
  private func cover(with colour: CoverColour) {
    if inHand.cover != colour {
      (inHand.cover, inHand.blackOut, otherCovering) = (colour, otherCovering, inHand.blackOut)
    }
    choose(.blackOut)
  }

  // MARK: Writing beside something

  /// Words that can be seen to be selected have their note at once. Otherwise it waits for a drag over words, or a click.
  private func pickUpNote() {
    // The paper makes room now, and not under the hand that is about to press on it.
    if !marginIsOpen { switchMargin() }
    guard hasSelectedWords, desk?.seesSelectedWords != false else { return choose(.note) }
    // The next click is meant for the paper, and not for the tool that was in hand before.
    if tool != .fill { choose(nil) }
    remarkOnSelectedWords()
  }

  // MARK: Saved things

  /// The stamp that is taken, as it is called among the saved things.
  public var lastStamp: String { stampWord ?? Words.current.shelf.stampWords.first ?? "" }

  func takeStamp(_ word: String) {
    stampWord = word
    if carried != Self.stamp + word { carry(Self.stamp + word) }
  }

  private func carry(_ id: SavedThing.ID) {
    endCropping()
    endHiding()
    labels = nil
    leaveGrid()
    takeSaved(id)
  }
}
