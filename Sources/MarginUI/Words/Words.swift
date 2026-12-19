import Foundation

/// Every word the interface says.
///
/// Each language is one file that fills this in, so nothing can be left out and whole sentences can be written the way
/// that language counts. To add one, copy `Words+English.swift`, translate it and add it to `all`.
public struct Words: Sendable {
  public var bar: Bar
  public var tray: Tray
  public var pages: Pages
  public var margin: Margin
  public var look: Look
  public var signature: Signature
  public var password: Password
  public var empty: Empty
  public var details: Details
  public var settings: Settings
  public var keeping: Keeping
  public var general: General

  /// By language code.
  static let all: [String: Words] = ["en": .english]

  /// The first language the person reads that there are words for.
  public static let current: Words = {
    for language in Locale.preferredLanguages {
      let code = Locale(identifier: language).language.languageCode?.identifier ?? ""
      if let words = all[code] { return words }
    }
    return .english
  }()

  public struct General: Sendable {
    public var cancel: String
    public var close: String
    public var done: String
    /// A name with the letter that chooses it.
    public var withKey: @Sendable (_ name: String, _ key: String) -> String
    public var message: String
    public var problem: String
    public var question: String
  }

  public struct Bar: Sendable {
    public var kept: String
    /// The last changes aren't safe yet, and will be in a moment.
    public var keeping: String
    /// They couldn't be saved, and are tried again.
    public var notKept: String
    /// While nothing can be kept for longer.
    public var keptForNow: String
    public var send: String
    public var find: String
    public var findInDocument: String
    public var next: String
    public var previous: String
    public var closeFind: String
    public var count: @Sendable (_ current: Int, _ total: Int) -> String
    public var nothingFound: String
    public var looking: String
    public var zoom: String
    public var zoomHelp: String
    public var fitWidth: String
    public var fitPage: String
    public var actualSize: String
    public var typeNumber: String
  }

  public struct Tray: Sendable {
    public var tools: String
    public var draw: String
    public var text: String
    public var fill: String
    public var sign: String
    public var blackOut: String
    public var pen: String
    public var highlighter: String
    public var arrow: String
    public var box: String
    public var circle: String
    public var shape: String
    public var width: String
    public var thin: String
    public var medium: String
    public var thick: String
    public var colour: String
    public var rust: String
    public var blue: String
    public var black: String
    public var yellow: String
    public var size: String
    public var smaller: String
    public var larger: String
    public var points: @Sendable (_ size: Int) -> String
    public var wordsOnly: String
    public var wordsHelp: String
    public var area: String
    public var areaHelp: String
    public var options: @Sendable (_ tool: String) -> String
  }

  public struct Pages: Sendable {
    public var pages: String
    public var page: @Sendable (_ number: Int) -> String
    public var current: String
    public var drawing: String
    public var moveUp: String
    public var moveDown: String
    public var carried: @Sendable (_ count: Int) -> String
  }

  public struct Margin: Sendable {
    public var margin: String
    public var use: String
    public var putBack: String
    public var useNamed: @Sendable (_ value: String) -> String
    public var putBackNamed: @Sendable (_ name: String) -> String
    public var fromDetails: @Sendable (_ value: String) -> String
    public var leftToFill: @Sendable (_ count: Int) -> String
    public var nextHint: String
    /// The same, when there is only one.
    public var oneHint: String
    public var held: @Sendable (_ details: Int, _ pages: Int) -> String?
    public var ready: String
    public var above: @Sendable (_ count: Int) -> String
    public var below: @Sendable (_ count: Int) -> String
    public var further: @Sendable (_ place: String?) -> String
    public var waiting: String
    public var beingFilled: String
    public var heldBack: String
    public var goHint: String
  }

  public struct Look: Sendable {
    public var title: String
    public var workingTitle: String
    public var attentionTitle: String
    public var failedTitle: String
    public var ready: String
    public var working: String
    public var send: String
    public var sendAnyway: String
    public var save: String
    public var tryAgain: String
    public var goBack: String
    public var needsLook: String
  }

  public struct Signature: Sendable {
    public var title: String
    public var explanation: String
    public var finished: String
    public var clear: String
    public var keep: String
    public var pad: String
    public var emptyPad: String
    public var drawn: @Sendable (_ strokes: Int) -> String
    public var kept: String
    public var keptName: @Sendable (_ number: Int) -> String
    public var delete: String
    public var noneKept: String
    public var noneKeptDetail: String
    public var new: String
  }

  public struct Password: Sendable {
    public var title: String
    public var explanation: String
    public var wrong: String
    public var field: String
    public var open: String
  }

  public struct Empty: Sendable {
    /// Each line of the headline.
    public var headline: [String]
    public var explanation: String
    public var open: String
    public var openKey: String
    public var drop: String
    public var recents: String
    public var emptyPlace: String
  }

  public struct Details: Sendable {
    public var title: String
    public var explanation: String
    public var name: String
    public var phone: String
    public var email: String
    public var address: String
    public var city: String
    public var postcode: String
    public var birthDate: String
  }

  public struct Settings: Sendable {
    public var settings: String
    public var details: String
    public var signatures: String
    public var signaturesExplanation: String
    public var kept: String
    public var keptExplanation: String
    public var keptForNowExplanation: String
    public var nothingKept: String
    public var nothingKeptDetail: String
    public var forget: String
    public var forgetNamed: @Sendable (_ name: String) -> String
    public var forgetEverything: String
    public var everythingSummary: @Sendable (_ documents: Int, _ signatures: Int, _ details: Int) -> String
    public var forgetQuestion: @Sendable (_ name: String) -> String
    public var forgetDocumentGoes: [String]
    public var forgetDocumentStays: @Sendable (_ isOpen: Bool) -> String
    public var everythingQuestion: String
    public var everythingGoes: @Sendable (_ documents: Int, _ signatures: Int, _ details: Int) -> [String]
    public var everythingStays: @Sendable (_ open: Int) -> String
    public var goes: String
  }
}
