import Foundation

extension Words {
  /// Everything said about going back to the original.
  public struct Reverting: Sendable {
    /// In the menu under *Saved*.
    public var command: String
    /// The File menu has it where the Mac has it: *Revert To > Original*.
    public var revertTo: String
    public var original: String
    public var question: String
    /// What goes, and that it can be undone.
    public var goes: @Sendable (_ gone: Gone) -> String
    public var revert: String
    /// The work before it couldn't be kept apart.
    public var notReverted: String
  }

  /// What going back to the original takes away.
  public struct Gone: Equatable, Sendable {
    public var answers: Int
    public var signatures: Int
    public var blackouts: Int
    public var others: Int
    public var heldPages: Int
    /// Pages from other files, by the name of the file. Nil for a blank page, or for a photo whose file isn't known.
    public var added: [(name: String?, count: Int)] = []
    /// Pages of the original were moved, turned, cropped, straightened or deleted.
    public var isRearranged = false
    /// Blanks were added, or said not to be any.
    public var blanks = false
    /// Page numbers were added.
    public var numbers = false
    /// A watermark was added.
    public var watermark = false
    /// The document was joined from several files, and goes back to what it was right after that.
    public var isJoined = false

    public init(answers: Int = 0, signatures: Int = 0, blackouts: Int = 0, others: Int = 0, heldPages: Int = 0) {
      (self.answers, self.signatures, self.blackouts) = (answers, signatures, blackouts)
      (self.others, self.heldPages) = (others, heldPages)
    }

    public static func == (a: Gone, b: Gone) -> Bool {
      (a.answers, a.signatures, a.blackouts, a.others, a.heldPages) == (
        b.answers, b.signatures, b.blackouts, b.others, b.heldPages
      )
        && a.added.map(\.name) == b.added.map(\.name) && a.added.map(\.count) == b.added.map(\.count)
        && (a.isRearranged, a.blanks, a.isJoined, a.numbers, a.watermark)
          == (b.isRearranged, b.blanks, b.isJoined, b.numbers, b.watermark)
    }
  }
}

extension Words.Reverting {
  static let english = Words.Reverting(
    command: "Revert to Original…",
    revertTo: "Revert To",
    original: "Original",
    question: "Back to the original?",
    goes: goes,
    revert: "Revert",
    notReverted: "Nothing was reverted.")

  /// Only what there is, in the words of the sheet: *Your 12 answers, the signature and two pages from “Invoice” go.*
  private static func goes(_ gone: Words.Gone) -> String {
    func some(_ count: Int, _ one: String, _ many: String) -> String? {
      count == 0 ? nil : count == 1 ? "the \(one)" : "\(Words.spelled(count)) \(many)"
    }
    func pages(_ count: Int, from name: String?) -> String {
      let several = "\(Words.spelled(count)) pages"
      return name.map { "\(count == 1 ? "the page" : several) from “\($0)”" }
        ?? (count == 1 ? "the blank page" : several + " you added")
    }
    let named = gone.added.filter { $0.name != nil }
    var added = gone.added.filter { $0.name == nil }.map { pages($0.count, from: nil) }
    if named.count > 2 {
      added.insert("\(Words.spelled(named.reduce(0) { $0 + $1.count })) pages from other files", at: 0)
    } else {
      added.insert(contentsOf: named.map { pages($0.count, from: $0.name) }, at: 0)
    }
    let parts =
      [
        some(gone.answers, "answer", "answers"), some(gone.signatures, "signature", "signatures"),
        some(gone.others, "mark", "marks"), some(gone.blackouts, "black area", "black areas"),
        gone.numbers ? "the page numbers" : nil, gone.watermark ? "the watermark" : nil,
      ].compactMap { $0 } + added
    var sentences: [String] = []
    if gone.isJoined { sentences.append("It goes back to how it was right after the files were joined.") }
    if !parts.isEmpty {
      let isOne = parts.count == 1 && parts[0].hasPrefix("the ") && !gone.numbers
      let line = list(parts)
      let start = line.hasPrefix("the ") ? "T" + line.dropFirst() : "Your " + line
      sentences.append(start + (isOne ? " goes." : " go."))
    }
    if gone.heldPages > 0 {
      sentences.append(
        gone.heldPages == 1
          ? "The page you left out comes back." : "The \(Words.spelled(gone.heldPages)) pages you left out come back.")
    }
    if gone.isRearranged { sentences.append("Every page is as it was, in its order.") }
    if gone.blanks { sentences.append("The blanks are as they were found.") }
    sentences.append("You can undo this.")
    return sentences.joined(separator: " ")
  }

  private static func list(_ parts: [String]) -> String {
    parts.count < 2 ? parts.joined() : parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
  }
}
