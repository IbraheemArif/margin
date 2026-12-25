import Foundation

extension Words {
  /// What is still readable of a kind once the button was pressed.
  public struct Staying: Equatable, Sendable {
    public var kind: PrivateKind
    /// How many of its details, or nil if it is all of them.
    public var count: Int?

    public init(_ kind: PrivateKind, count: Int?) { (self.kind, self.count) = (kind, count) }
  }

  /// Finding what is private, and the list of it.
  public struct Hiding: Sendable {
    public var title: String
    /// What was found of a kind, as several.
    public var kinds: @Sendable (PrivateKind) -> String
    /// The same in the bar, where there is room for a word or two.
    public var kindsInShort: @Sendable (PrivateKind) -> String
    /// What one of them is called beside its black area.
    public var kind: @Sendable (PrivateKind) -> String
    /// While the pages are read, and the line under that.
    public var reading: String
    public var readingPage: @Sendable (_ page: Int, _ count: Int) -> String
    /// Over the list of what was found, and the line under that: how much of it is ticked.
    public var question: String
    public var chosen: @Sendable (_ details: Int, _ places: Int) -> String
    /// Of a line that somebody is at, or of which only a part is ticked: *3 of 24*.
    public var part: @Sendable (_ number: Int, _ count: Int) -> String
    /// Over the button: what somebody can still read. The first one says all of it, and the others less and less.
    public var stays: @Sendable ([Staying]) -> [String]
    public var hide: @Sendable (_ details: Int) -> String
    /// The same if some of them are only taken in part.
    public var hidePlaces: @Sendable (_ places: Int) -> String
    /// In the bar.
    public var hideInShort: @Sendable (_ count: Int) -> String
    /// On the button, once it was pressed.
    public var going: String

    /// The button that brings the next place into view, for VoiceOver.
    public var show: @Sendable (_ words: String, _ places: Int) -> String
    /// And the one that opens a kind.
    public var open: @Sendable (_ kind: String, _ places: Int) -> String
    public var isOpen: String
    public var isClosed: String
    /// For VoiceOver, once everything was looked through.
    public var ready: @Sendable (_ details: Int, _ places: Int) -> String
    /// And what will become of a place.
    public var goes: String
    public var isLeft: String
    public var isPartlyLeft: String

    /// Once it is black: the message, and the head of the margin with the line under it.
    public var done: @Sendable (_ details: Int, _ places: Int) -> String
    public var readAgain: String
    public var again: String
    /// - details: Nil if nobody knows that any more, because some was put back or the document was closed meanwhile.
    public var doneMeans: @Sendable (_ details: Int?, _ places: Int) -> String
    /// Nil if all of them could be looked through.
    public var unread: @Sendable (_ pages: [Int]) -> String?
    public var none: String
    public var noneMeans: String
    /// Something was done on the pages while somebody looked at what was found.
    public var outdated: String
    public var outdatedMeans: String
  }

  static let hidingInEnglish = Hiding(
    title: "Private details",
    kinds: { kind in
      switch kind {
      case .tax: "Identity numbers"
      case .number: "Account numbers"
      case .birth: "Dates of birth"
      case .name: "Names"
      case .address: "Addresses"
      case .phone: "Phone numbers"
      case .email: "Email addresses"
      case .company: "Companies"
      case .date: "Dates"
      case .amount: "Amounts"
      }
    },
    kindsInShort: { kind in
      switch kind {
      case .tax: "ID"
      case .number: "Accounts"
      case .birth: "Birth"
      case .name: "Names"
      case .address: "Addresses"
      case .phone: "Phone"
      case .email: "Email"
      case .company: "Companies"
      case .date: "Dates"
      case .amount: "Amounts"
      }
    },
    kind: { kind in
      switch kind {
      case .tax: "Identity number"
      case .number: "Account number"
      case .birth: "Date of birth"
      case .name: "Name"
      case .address: "Address"
      case .phone: "Phone number"
      case .email: "Email address"
      case .company: "Company"
      case .date: "Date"
      case .amount: "Amount"
      }
    },
    reading: "Reading the pages",
    readingPage: { "Page \(counted($0)) of \(counted($1)). Nothing is blacked out yet." },
    question: "Is this private?",
    chosen: { details, places in
      details == 0 ? "Nothing is ticked. Read the pages too." : "\(inPlaces(details, places)). Read the pages too."
    },
    part: { "\(counted($0)) of \(counted($1))" },
    stays: { staying in
      guard !staying.isEmpty else { return ["Nothing that was found stays readable."] }
      let parts = staying.map { one in
        one.count.map { "\(counted($0)) \(small(one.kind, isOne: $0 == 1))" } ?? small(one.kind)
      }
      // Half of a sentence that is cut off would say less than nothing.
      return ([parts.count] + (1...4).reversed().filter { $0 < parts.count }).map { count in
        let left = staying.dropFirst(count)
        let kinds = left.count == 1 ? "1 more kind" : "\(left.count) more kinds"
        let said = Array(parts.prefix(count)) + (left.isEmpty ? [] : [kinds])
        let isOne = said.count == 1 && staying[0].count == 1
        let text = (said.count > 1 ? said.dropLast().joined(separator: ", ") + " and " : "") + said[said.count - 1]
        return text.prefix(1).uppercased() + text.dropFirst() + (isOne ? " stays readable." : " stay readable.")
      }
    },
    hide: { $0 == 0 ? "Black out" : "Black out \(counted($0)) \($0 == 1 ? "detail" : "details")" },
    hidePlaces: { "Black out \(places($0))" },
    hideInShort: { $0 == 0 ? "Black out" : "Black out \(counted($0))" }, going: "Blacking out…",
    show: { "Show \($0), \(places($1))" },
    open: { "\($0), \(places($1))" },
    isOpen: "open", isClosed: "closed",
    ready: { "\(inPlaces($0, $1)). Tab goes from one place to the next." },
    goes: "will be blacked out", isLeft: "stays as it is", isPartlyLeft: "will be blacked out in part",
    done: { "\(inPlaces($0, $1, " blacked out"))." },
    readAgain: "Read the pages once more. Not everything is recognised.",
    again: "Read it once more",
    doneMeans: { details, count in
      (details.map { inPlaces($0, count, " blacked out") } ?? "\(places(count)) blacked out") + ". Some can be missed."
    },
    unread: { pages in
      guard !pages.isEmpty else { return nil }
      let list = list(pages)
      return
        "\(list.prefix(1).uppercased() + list.dropFirst()) couldn’t be looked through. Read \(pages.count == 1 ? "it" : "them") yourself, and the others once more."
    },
    none: "Nothing recognised",
    noneMeans: "No names, numbers or addresses. Read the pages yourself before you send them.",
    outdated: "The pages have changed.",
    outdatedMeans: "Look for private details again. Nothing was blacked out.")

  private static func counted(_ number: Int) -> String { number.formatted(.number.locale(Locale(identifier: "en_CA"))) }

  private static func places(_ count: Int) -> String { "\(counted(count)) \(count == 1 ? "place" : "places")" }

  /// *6 details in 72 places*
  private static func inPlaces(_ details: Int, _ count: Int, _ done: String = "") -> String {
    "\(counted(details)) \(details == 1 ? "detail" : "details")\(done) in \(places(count))"
  }

  /// In the middle of a sentence.
  private static func small(_ kind: PrivateKind, isOne: Bool = false) -> String {
    switch kind {
    case .tax: isOne ? "identity number" : "identity numbers"
    case .number: isOne ? "account number" : "account numbers"
    case .birth: isOne ? "date of birth" : "dates of birth"
    case .name: isOne ? "name" : "names"
    case .address: isOne ? "address" : "addresses"
    case .phone: isOne ? "phone number" : "phone numbers"
    case .email: isOne ? "email address" : "email addresses"
    case .company: isOne ? "company" : "companies"
    case .date: isOne ? "date" : "dates"
    case .amount: isOne ? "amount" : "amounts"
    }
  }
}
