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

  /// The button that is lit. Pages that are picked, numbered or given a watermark aren't a matter of the tool in hand.
  public var litPlace: ToolbarPlace {
    if picking != nil { return .pickPages }
    return switch labels?.kind {
    case .numbers: .numbers
    case .watermark: .watermark
    case nil: .tool(litTool)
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

  /// A press on a button of the toolbar. A second one takes it back.
  public func press(_ place: ToolbarPlace) {
    switch place {
    case .tool(let tool): press(tool)
    case .yours:
      // Nobody would see it under all pages.
      leaveGrid()
      switchYours()
    case .pickPages: if picking == nil { beginPicking() } else { leaveGrid() }
    case .numbers: if labels?.kind == .numbers { takeLabels() } else { beginLabels(.numbers) }
    case .watermark: if labels?.kind == .watermark { takeLabels() } else { beginLabels(.watermark) }
    case .further: break
    }
  }

  /// A press on a tool. A second one puts it down again.
  public func press(_ tool: ToolbarTool) {
    // The one that was in hand before is in hand again.
    if picking != nil, tool == litTool { return leaveGrid() }
    if tool == .findPrivate, hiding != nil { return endHiding() }
    if carried != nil, tool == litTool { return thinkBetterOfCarried() }
    // Whoever reaches for the tool that the app has just taken by itself wants it, and not to put it down.
    if tool == .fill, tookFillItself {
      tookFillItself = false
      return
    }
    pickUp(tool == litTool ? .select : tool)
  }

  /// - Parameter opensPad: Whether Sign asks for a signature if there is none. A letter never opens a sheet.
  public func pickUp(_ tool: ToolbarTool, opensPad: Bool = true) {
    if picking != nil { leaveGrid() }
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
    takeLabels()
    leaveGrid()
    takeSaved(id)
  }
}
