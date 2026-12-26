import SwiftUI

/// The tools that stand in the toolbar, in the order people need them. What is in hand for each is a `HandTool`.
public enum ToolbarTool: String, CaseIterable, Identifiable, Sendable {
  case select
  case fill, text, sign, date
  case highlight, note, draw, shapes, stamp
  case editText, whiteOut, blackOut, findPrivate

  public var id: Self { self }

  /// The letter that picks the tool up.
  public var key: Character? {
    switch self {
    case .select: "v"
    case .fill: "f"
    case .text: "t"
    case .sign: "s"
    case .highlight: "h"
    case .note: "n"
    case .draw: "d"
    case .editText: "e"
    case .whiteOut: "w"
    case .blackOut: "b"
    case .date, .shapes, .stamp, .findPrivate: nil
    }
  }

  public init?(key: Character) {
    guard let tool = Self.allCases.first(where: { $0.key.map(String.init) == key.lowercased() }) else { return nil }
    self = tool
  }

  public var name: String { Words.current.tools.names(self) }

  /// Whether it does something at once with words that were selected before.
  public var takesSelectedWords: Bool {
    switch self {
    case .highlight, .note, .editText, .whiteOut, .blackOut: true
    case .select, .fill, .text, .sign, .date, .draw, .shapes, .stamp, .findPrivate: false
    }
  }

  var icon: IconArt {
    switch self {
    case .select: .select
    case .fill: .fill
    case .text: .text
    case .sign: .sign
    case .date: .date
    case .highlight: .highlighter
    case .note: .note
    case .draw: .pen
    case .shapes: .shapes
    case .stamp: .stamp
    case .editText: .editText
    case .whiteOut: .whiteOut
    case .blackOut: .blackOut
    case .findPrivate: .findPrivate
    }
  }
}

/// What is going on, when that says more about what to do next than the tool in hand.
public enum ToolMoment: Sendable {
  /// Select is in hand, and there is nothing yet that could be moved.
  case nothingAdded
  case selected, severalSelected, highlight, words
  case typing, magnifier, cropping
}

/// Every button of the toolbar. Some of them are no tools: one opens and closes the column of saved things, and those at
/// the end are about the pages as a whole.
public enum ToolbarPlace: Hashable, Sendable {
  case tool(ToolbarTool)
  case yours
  /// Some of the pages become a PDF of their own.
  case pickPages
  case numbers, watermark
  /// The list of those that there is no room for.
  case further

  /// With a thin line between one group and the next.
  public static let groups: [[ToolbarPlace]] = [
    [.tool(.select)],
    [.tool(.fill), .tool(.text), .tool(.sign), .tool(.date), .yours],
    [.tool(.highlight), .tool(.note), .tool(.draw), .tool(.shapes), .tool(.stamp)],
    [.tool(.editText), .tool(.whiteOut), .tool(.blackOut), .tool(.findPrivate)], lastGroup,
  ]
  public static let all = groups.flatMap { $0 }
  /// The only ones that can be in the list, the last of them first. All others are always in sight.
  static let lastGroup: [ToolbarPlace] = [.pickPages, .numbers, .watermark]

  package var name: String {
    switch self {
    case .tool(let tool): tool.name
    case .yours: Words.current.shelf.title
    case .pickPages: Words.current.picking.tool
    case .numbers: Words.current.labels.numbersTool
    case .watermark: Words.current.labels.watermark
    case .further: Words.current.tools.further
    }
  }

  /// In the list, where everything is written as in the menu bar.
  var menuName: String {
    switch self {
    case .pickPages: Words.current.menus.pickPages
    case .numbers: Words.current.menus.pageNumbers
    case .watermark: Words.current.menus.watermark
    case .tool, .yours, .further: name
    }
  }

  var help: String {
    switch self {
    case .tool(let tool):
      tool.key.map { Words.current.general.withKey(tool.name, String($0).uppercased()) } ?? tool.name
    case .yours: Words.current.shelf.switchHelp
    case .pickPages: Words.current.picking.toolHelp
    case .numbers: Words.current.labels.numbersHelp
    case .watermark: Words.current.labels.watermarkHelp
    case .further: name
    }
  }

  package var icon: IconArt {
    switch self {
    case .tool(let tool): tool.icon
    case .yours: .yours
    case .pickPages: .pickPages
    case .numbers: .numbers
    case .watermark: .watermark
    case .further: .further
    }
  }

  /// Where an arrow key leads among those that are in sight. At the ends it stays.
  func next(_ step: Int, among all: [ToolbarPlace] = all) -> ToolbarPlace {
    let here = all.firstIndex(of: self) ?? 0
    return all[min(max(here + step, 0), all.count - 1)]
  }
}
