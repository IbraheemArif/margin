import SwiftUI

/// The five tools, in the order they always lie in.
public enum TrayTool: String, CaseIterable, Identifiable, Sendable {
  case draw, text, fill, sign, blackOut

  public var id: Self { self }

  /// The letter that picks the tool up.
  public var key: Character {
    switch self {
    case .draw: "d"
    case .text: "t"
    case .fill: "f"
    case .sign: "s"
    case .blackOut: "b"
    }
  }

  public init?(key: Character) {
    guard let tool = Self.allCases.first(where: { String($0.key) == key.lowercased() }) else { return nil }
    self = tool
  }

  public var name: String {
    let words = Words.current.tray
    return switch self {
    case .draw: words.draw
    case .text: words.text
    case .fill: words.fill
    case .sign: words.sign
    case .blackOut: words.blackOut
    }
  }

  var icon: IconArt {
    switch self {
    case .draw: .draw
    case .text: .text
    case .fill: .fill
    case .sign: .sign
    case .blackOut: .blackOut
    }
  }

}

public enum DrawShape: String, CaseIterable, Identifiable, Sendable {
  case pen, highlighter, arrow, box, circle
  /// These are behind the last button of the row.
  case line, star, hexagon, bubble

  public static let first: [DrawShape] = [.pen, .highlighter, .arrow, .box, .circle]
  public static let more: [DrawShape] = [.line, .star, .hexagon, .bubble]

  /// Whether it has an inside that can be filled.
  public var isClosed: Bool { [.box, .circle, .star, .hexagon, .bubble].contains(self) }
  /// Whether its line can be dashed.
  public var isShape: Bool { self != .pen && self != .highlighter }

  public var id: Self { self }

  public var name: String {
    let words = Words.current.tray
    return switch self {
    case .pen: words.pen
    case .highlighter: words.highlighter
    case .arrow: words.arrow
    case .box: words.box
    case .circle: words.circle
    case .line: words.line
    case .star: words.star
    case .hexagon: words.hexagon
    case .bubble: words.bubble
    }
  }

  var icon: IconArt {
    switch self {
    case .pen: .pen
    case .highlighter: .highlighter
    case .arrow: .arrow
    case .box: .box
    case .circle: .circle
    case .line: .line
    case .star: .star
    case .hexagon: .hexagon
    case .bubble: .bubble
    }
  }
}

public enum LineWidth: String, CaseIterable, Identifiable, Sendable {
  case thin, medium, thick

  public var id: Self { self }

  /// How wide the line is on a page, in points of that page.
  public var points: CGFloat {
    switch self {
    case .thin: 1.4
    case .medium: 2.3
    case .thick: 4
    }
  }

  public var name: String {
    let words = Words.current.tray
    return switch self {
    case .thin: words.thin
    case .medium: words.medium
    case .thick: words.thick
    }
  }
}

/// A colour to draw or write with.
public struct Swatch: Identifiable, Hashable, Sendable {
  public let id: String
  /// For VoiceOver and the tooltip, because a colour can't name itself.
  public var name: String
  public var tint: Tint

  public init(id: String, name: String, tint: Tint) {
    self.id = id
    self.name = name
    self.tint = tint
  }

  public static let rust = Swatch(id: "rust", name: Words.current.tray.rust, tint: Palette.swatchRust)
  public static let blue = Swatch(id: "blue", name: Words.current.tray.blue, tint: Palette.swatchBlue)
  public static let black = Swatch(id: "black", name: Words.current.tray.black, tint: Palette.swatchBlack)
  /// What answers are written in if nobody chose anything else and the form doesn't say.
  public static let pen = Swatch(id: "pen", name: Words.current.tray.pen, tint: Palette.pen)
  /// For the highlighter only. A dark colour would hide the words it is drawn over.
  public static let yellow = Swatch(id: "yellow", name: Words.current.tray.yellow, tint: Tint(0xFFCC00))
  public static let standard = [rust, blue, black]
  public static let forHighlighter = [yellow, rust, blue]
  public static let forAnswers = [pen, rust, blue, black]
}

/// The parts of the strip for drawing. For marks that are there already, only those are shown that change them.
public enum DrawOption: CaseIterable, Sendable {
  case shape, width, colour
}

public struct DrawOptions: Equatable, Sendable {
  public var shape: DrawShape
  /// Nil if several marks are selected that differ, and the same for their colour.
  public var width: LineWidth?
  public var colour: Swatch?
  public var isDashed = false
  public var fill = TextOptions.Ground.none

  public init(shape: DrawShape = .pen, width: LineWidth? = .medium, colour: Swatch? = .rust) {
    self.shape = shape
    self.width = width
    self.colour = colour
  }
}

public struct TextOptions: Equatable, Sendable {
  public static let sizes = 6...72

  public var size: Int
  public var colour: Swatch?
  /// New text looks like the print it stands beside.
  public var matches: Bool
  /// The family, such as *Georgia*. Nil for the Mac's own.
  public var font: String?
  public var isBold = false
  public var isItalic = false
  public var alignment = Alignment.left
  public var ground = Ground.none

  public enum Alignment: String, CaseIterable, Sendable { case left, centre, right }
  /// What lies behind the words.
  public enum Ground: String, CaseIterable, Sendable { case none, white, yellow, green, blue }

  /// What people look for, from plain to handwritten. All others are in a list of their own.
  public static let fonts = [
    "Helvetica", "Arial", "Avenir Next", "Verdana", "Times New Roman", "Georgia", "Baskerville", "Palatino",
    "Courier New", "Noteworthy", "Bradley Hand",
  ]

  public init(size: Int = 13, colour: Swatch? = .black, matches: Bool = true, font: String? = nil) {
    self.size = size
    self.colour = colour
    self.matches = matches
    self.font = font
  }
}

public enum BlackOutMode: String, CaseIterable, Identifiable, Sendable {
  case words, area

  public var id: Self { self }
}

/// What people often have to hold back, all over a document.
public enum PrivateKind: String, CaseIterable, Sendable {
  case name, phone, email, address, number, date, amount

  /// What nearly always has to be held back. A date or an amount rarely says who somebody is.
  public var isUsuallyPrivate: Bool { self != .date && self != .amount }
}

/// What is seen in the place of something that was covered.
public enum CoverColour: String, CaseIterable, Identifiable, Sendable {
  case black
  /// Like the paper around it, so that something else can be written there.
  case paper

  public var id: Self { self }
}

/// Everything the strip above the tray can change.
public struct ToolOptions: Equatable, Sendable {
  public var draw: DrawOptions
  public var text: TextOptions
  public var blackOut: BlackOutMode
  public var cover: CoverColour

  public init(
    draw: DrawOptions = .init(), text: TextOptions = .init(), blackOut: BlackOutMode = .words,
    cover: CoverColour = .black
  ) {
    self.cover = cover
    self.draw = draw
    self.text = text
    self.blackOut = blackOut
  }
}
