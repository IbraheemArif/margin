import Foundation

extension Words {
  /// Everything said when a PDF is opened that somebody has worked on before.
  public struct Again: Sendable {
    public var title: String
    /// *Today at 14:32*, with the seconds if the minutes are the same.
    public var moment: @Sendable (_ date: Date, _ now: Date, _ isExact: Bool) -> String
    /// *12 answers, a signature, two details blacked out*.
    public var made: @Sendable (_ made: Made) -> String
    public var isKept: String
    public var goOn: String
    public var startFresh: String
    /// Opens a list of the rest.
    public var others: String
    public var always: String
    public var picture: String

    // In the settings.
    public var setting: String
    public var settingMeans: String
    public var ask: String
  }

  /// How much was done to a document.
  public struct Made: Equatable, Sendable {
    public var answers: Int
    public var signatures: Int
    public var blackouts: Int
    public var others: Int
    public var heldPages: Int

    public init(answers: Int = 0, signatures: Int = 0, blackouts: Int = 0, others: Int = 0, heldPages: Int = 0) {
      (self.answers, self.signatures, self.blackouts) = (answers, signatures, blackouts)
      (self.others, self.heldPages) = (others, heldPages)
    }
  }
}

extension Words.Again {
  static let english = Words.Again(
    title: "You’ve worked on this PDF before.",
    moment: { moment($0, $1, isExact: $2) },
    made: made,
    isKept: "If you start fresh, your earlier work is kept.",
    goOn: "Continue",
    startFresh: "Start fresh",
    others: "Other work…",
    always: "Always continue, and don’t ask",
    picture: "The first page with that work",
    setting: "When I open a PDF I’ve worked on",
    settingMeans: "Continue goes on with the last work at once.",
    ask: "Ask")

  private static func moment(_ date: Date, _ now: Date, isExact: Bool) -> String {
    let day = Words.Keeping.english.day(date, now)
    let time = date.formatted(date: .omitted, time: isExact ? .standard : .shortened)
    return day.prefix(1).uppercased() + day.dropFirst() + " at " + time
  }

  /// What is blacked out is always named, because whoever starts fresh has it in the open again.
  private static func made(_ made: Words.Made) -> String {
    func some(_ count: Int, _ one: String, _ many: String) -> String? {
      count == 0 ? nil : count == 1 ? one : "\(spelled(count)) \(many)"
    }
    let parts = [
      some(made.answers, "one answer", "answers"), some(made.signatures, "a signature", "signatures"),
      some(made.others, "one mark", "marks"), some(made.heldPages, "one page left out", "pages left out"),
      some(made.blackouts, "one detail blacked out", "details blacked out"),
    ].compactMap { $0 }
    let line = parts.isEmpty ? "only its pages were changed" : parts.joined(separator: ", ")
    return line.prefix(1).uppercased() + line.dropFirst()
  }

  /// Up to ten in words, as in a letter.
  private static func spelled(_ count: Int) -> String {
    let words = ["two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    return words.indices.contains(count - 2) ? words[count - 2] : String(count)
  }
}
