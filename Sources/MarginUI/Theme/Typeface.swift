import AppKit
import SwiftUI
import os

/// The system font, as the design uses it.
public enum ControlType: Sendable {
  /// Names of notes and documents.
  case name
  /// Second lines and status.
  case second
  /// Words on buttons.
  case button
  /// Words on the large buttons on paper.
  case largeButton
  /// Names of tools.
  case tool
  /// Plain reading text on our own sheets.
  case body
  /// A value that answers a label.
  case value
  /// The same, when it isn't as it should be.
  case flaggedValue
  /// The paragraph in the empty window.
  case lead
  /// How many notes are out of view.
  case count
  /// Page numbers.
  case number
  case numberCurrent

  var size: CGFloat {
    switch self {
    case .name, .body, .value, .flaggedValue: 13.5
    case .second, .count: 12
    case .button, .tool: 13
    case .largeButton: 14
    case .lead: 15
    case .number, .numberCurrent: 11
    }
  }

  /// On the font's own scale, where the system's medium is 510 and its semibold 590. The design asks for medium names
  /// and draws them at 560, so that they still stand out from the second line when no weight is added to light text.
  var weight: CGFloat {
    switch self {
    case .second, .body, .lead, .number: 400
    case .name, .tool, .value, .count: 560
    case .button, .numberCurrent: 600
    case .largeButton, .flaggedValue: 620
    }
  }
}

/// The system font at any weight, not only the nine with names.
enum SystemFont {
  private struct Key: Hashable {
    var size: CGFloat
    var weight: CGFloat
  }

  private static let known = OSAllocatedUnfairLock(initialState: [Key: Font]())
  private static let weightAxis = NSNumber(value: "wght".utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })

  static func font(size: CGFloat, weight: CGFloat) -> Font {
    guard weight != 400 else { return .system(size: size) }
    let key = Key(size: size, weight: weight)
    if let font = known.withLock({ $0[key] }) { return font }
    let font = Font(nsFont(size: size, weight: weight))
    known.withLock { $0[key] = font }
    return font
  }

  static func nsFont(size: CGFloat, weight: CGFloat) -> NSFont {
    let named = NSFont.systemFont(ofSize: size, weight: weight < 450 ? .regular : weight < 580 ? .medium : .semibold)
    // The other axes keep what the system chose for this size.
    var axes = CTFontCopyVariation(named) as? [NSNumber: NSNumber] ?? [:]
    axes[weightAxis] = NSNumber(value: Double(weight))
    return NSFont(descriptor: named.fontDescriptor.addingAttributes([.variation: axes]), size: size) ?? named
  }
}

/// What the person writes in the margin looks as if they had written it there. Letters that the font doesn't have come
/// from another one by themselves.
enum HandFont {
  /// Its letters are small for their size, so it is larger than the words beside it.
  static let size: CGFloat = 17.5

  static func nsFont(size: CGFloat) -> NSFont {
    NSFont(name: "BradleyHandITCTT-Bold", size: size) ?? .systemFont(ofSize: size * 0.8)
  }

  static func font(size: CGFloat) -> Font { Font(nsFont(size: size)) }
}

/// Margin Display at the sizes the design allows.
public enum DisplayType: Sendable {
  case margin, slip, sheet, empty

  var size: CGFloat {
    switch self {
    case .margin: 28
    case .slip: 35
    case .sheet: 33
    case .empty: 78
    }
  }

  /// Larger letters sit closer together.
  var tracking: CGFloat {
    switch self {
    case .margin: -0.022
    case .slip: -0.03
    case .sheet: -0.028
    case .empty: -0.038
    }
  }

  var lineHeight: CGFloat {
    switch self {
    case .margin: 1.08
    case .slip: 1.02
    case .sheet: 1.05
    case .empty: 0.96
    }
  }
}
