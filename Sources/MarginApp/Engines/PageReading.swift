import CoreGraphics
import MarginCore

/// A word on a page, with the punctuation it is written with.
public struct PageWord: Equatable, Sendable {
  public var text: String
  /// On the page as it is seen.
  public var area: CGRect
  /// Words with the same number stand on the same line.
  public var line: Int
  /// How it is printed, if that is known.
  public var style: PrintedStyle?
  /// Somebody wrote it here, and it isn't in the file.
  public var isTyped: Bool
  /// It stands in a field of the PDF or was typed over the print in another program. Whoever reads the page finds these
  /// behind all that is printed.
  var isInField = false
  /// The other lines that a long typed word goes on in.
  var more: [CGRect] = []
  /// Its letters where they are of several sizes, such as a large first letter and the rest. All of them together are
  /// `area`.
  var sizes: [WordPart] = []
  /// How far its letters reach, if the page is no scan: the ring of an *Å* can lie above `area`, and the end of a slanted
  /// *f* behind it. What covers the word has to cover this too.
  var letters: CGRect?
  /// Where it stands in the text that Find looks through.
  var source: SourceLetters?

  /// The letters on its line, for most words all of them together.
  var parts: [WordPart] { sizes.isEmpty ? [WordPart(area: area, letters: letters)] : sizes }
  /// Everywhere that it stands.
  var places: [CGRect] { parts.map(\.area) + more }

  var found: FoundWord { FoundWord(text, in: area, and: more, letters: letters, sizes: sizes) }
  /// The same as places to cover, with all that its letters reach. What stands beside a large first letter isn't among them.
  var whole: FoundWord {
    let places = parts.map { part in part.letters.map(part.area.union) ?? part.area }
    return FoundWord(text, in: places[0], and: places.dropFirst() + more)
  }

  public init(_ text: String, in area: CGRect, line: Int, style: PrintedStyle? = nil, isTyped: Bool = false) {
    self.text = text
    self.area = area
    self.line = line
    self.style = style
    self.isTyped = isTyped
  }
}

/// Some letters of a printed word.
public struct PartOfWord: Sendable {
  public var word: PageWord
  /// Which of its characters.
  public var letters: Range<Int>

  public init(word: PageWord, letters: Range<Int>) { (self.word, self.letters) = (word, letters) }
}

/// Something that was looked for, where it was found.
public struct FoundPlace: Equatable, Sendable {
  public var page: Page.ID
  /// More than one if it goes on in the next line.
  public var areas: [CGRect]
  public var text: String
  /// What each of the areas says by itself. Empty if there is only one.
  public var lines: [String] = []
  /// The mark that says it, if it isn't printed on the page.
  public var mark: Mark.ID?
  /// A few words before and after it, for telling one place from another.
  public var before = ""
  public var after = ""
  /// The same letters in the text of the page. Only whoever looks for words says it.
  var source: SourceLetters?
  /// Where it comes among the others on its page. Only whoever looks for private details says it.
  var order = 0
  /// How far the letters in each of the areas reach. Null for one where nobody knows that, and empty if it wasn't asked.
  var letters: [CGRect] = []
  /// On a page that lies on its side: its lines run up or down there.
  var runsUp = false
  /// How far the next words are from each of the areas, on the same line. Only said by them as well.
  var gaps: [Gap] = []

  struct Gap: Equatable, Sendable {
    var before: CGFloat?
    var after: CGFloat?
  }

  public init(page: Page.ID, areas: [CGRect], text: String, mark: Mark.ID? = nil) {
    self.page = page
    self.areas = areas
    self.text = text
    self.mark = mark
  }

  func text(inArea index: Int) -> String { lines.indices.contains(index) ? lines[index] : text }
}

/// What came of looking for words.
public struct FoundWords: Equatable, Sendable {
  public var places: [FoundPlace] = []
  /// Pages without any words to read. They may be pictures.
  public var unread: [Page.ID] = []
  /// Pages whose words were read from a picture, so that some may be missing.
  public var scans: [Page.ID] = []
  /// Whether the search stopped at its most and there is more.
  public var hasMore = false

  public init() {}
}

/// A detail the person may want to hide, and everywhere it is written. It is a guess.
public struct HidingSuggestion: Equatable, Sendable {
  /// What it seems to be: *Possible account number*.
  public var name: String
  public var places: [FoundPlace]

  public init(name: String, places: [FoundPlace]) {
    self.name = name
    self.places = places
  }
}

/// A page made straight, and where each point of the old one went.
public struct StraightPage: Sendable {
  public var picture: PagePicture
  public var size: CGSize
  public var move: @Sendable (CGPoint) -> CGPoint

  public init(picture: PagePicture, size: CGSize, move: @escaping @Sendable (CGPoint) -> CGPoint) {
    self.picture = picture
    self.size = size
    self.move = move
  }

  /// Where each point of the straight page was. Three points say it all, because a page is only turned and made smaller.
  var moveBack: @Sendable (CGPoint) -> CGPoint {
    let (zero, right, up) = (move(.zero), move(CGPoint(x: 1_000, y: 0)), move(CGPoint(x: 0, y: 1_000)))
    let back = CGAffineTransform(
      a: (right.x - zero.x) / 1_000, b: (right.y - zero.y) / 1_000, c: (up.x - zero.x) / 1_000,
      d: (up.y - zero.y) / 1_000, tx: zero.x, ty: zero.y
    ).inverted()
    return { $0.applying(back) }
  }
}

/// The words of a page couldn't be read. That is something else than a page without words, and whoever looks for something
/// on it has to say so.
public struct PageNotRead: Error {
  public init() {}
}

/// Reads what is on pages: their words, what may be private, and whether they lie crooked.
public protocol PageReading: Sendable {
  /// In reading order. Throws if the page couldn't be read, and only returns none if there are none.
  func words(on page: Page) async throws -> [PageWord]
  /// The same words, cut and measured in the same way, without saying how they are printed. Finding that out takes most of
  /// the time, and whoever looks for something on hundreds of pages has no use for it.
  func bareWords(on page: Page) async throws -> [PageWord]
  /// Also finds words that go on in the next line.
  func search(for text: String, in pages: [Page]) async throws -> FoundWords
  /// Where some letters of printed words stand, such as the number of *Client:4471093*. Nil if that isn't certain, and then
  /// whoever covers them covers all of the word.
  func places(of parts: [PartOfWord], on page: Page) async -> [WordPart?]
  /// Where a page says something that is hidden, without what was typed on it. Throws if the page couldn't be read.
  func places(of hidden: Hidden, on page: Page) async throws -> [MarginCore.LastLook.Place]
  func suggestions(in pages: [Page]) async throws -> [HidingSuggestion]
  /// What some words are, for the margin: *Number, date*.
  func name(for text: String) -> String

  /// Whether the words of a page are only a picture of words. Quick for one whose words were read.
  func isScan(_ page: Page) -> Bool

  var canStraighten: Bool { get }
  /// How far a page leans, in radians, if that is known by now.
  func lean(of page: Page) -> Double?
  /// Nil if the page lies straight already. Throws if that can't be told, or if it can't be done.
  func straightened(_ page: Page) async throws -> StraightPage?
}

extension PageReading {
  public func bareWords(on page: Page) async throws -> [PageWord] { try await words(on: page) }
  public func places(of parts: [PartOfWord], on page: Page) async -> [WordPart?] { parts.map { _ in nil } }
  public func places(of hidden: Hidden, on page: Page) async throws -> [MarginCore.LastLook.Place] {
    hidden.places(on: page.id, in: try await bareWords(on: page))
  }
  public func lean(of page: Page) -> Double? { nil }
  public func isScan(_ page: Page) -> Bool { false }
}

/// Everything the app gets from elsewhere, in one place. Putting in other engines changes only this.
public struct Engines: Sendable {
  public var forms: any FormReading
  public var pages: any PageReading
  public var keeper: Keeper
  public var practice: PracticeForm

  public init(
    forms: any FormReading, pages: any PageReading, keeper: Keeper, practice: PracticeForm = PracticeForm()
  ) {
    self.forms = forms
    self.pages = pages
    self.keeper = keeper
    self.practice = practice
  }

  /// Those of the app. Work is kept until it quits, unless there is a `keeper`.
  @MainActor
  public static func real(_ keeper: Keeper? = nil, practice: PracticeForm = PracticeForm()) -> Engines {
    Engines(forms: FormFinder(), pages: PDFKitReader(), keeper: keeper ?? Keeper(), practice: practice)
  }
}

extension PageReading {
  /// Reads the words of pages, a few at once, and hands over what is made of them in the order of the pages. It holds
  /// what comes of a few pages at a time and throws `CancellationError` when its task is cancelled.
  ///
  /// - Parameters:
  ///   - make: Called on other threads. It gets nil for a page that couldn't be read, which is something else than a page
  ///     without words, and has to be said to whoever counts on it.
  ///   - take: Called with each result in turn.
  func eachPage<Made: Sendable>(
    of pages: [Page], _ make: @escaping @Sendable (Page, [PageWord]?) throws -> Made, take: (Int, Made) -> Void
  ) async throws {
    try await InTurn.each(of: pages.count, atOnce: SeveralPages.threads) { index in
      let read: [PageWord]?
      do { read = try await bareWords(on: pages[index]) } catch {
        // Nobody reads on for somebody who has gone.
        try Task.checkCancellation()
        read = nil
      }
      return try make(pages[index], read)
    } take: {
      take($0, $1)
    }
  }
}

/// Several tasks at once, whose results are taken in their order.
enum InTurn {
  /// No more than twice `atOnce` results wait for their turn.
  static func each<Made: Sendable>(
    of count: Int, atOnce: Int, _ make: @escaping @Sendable (Int) async throws -> Made, take: (Int, Made) -> Void
  ) async throws {
    try await withThrowingTaskGroup(of: (Int, Made).self) { group in
      var (begun, taken) = (0, 0)
      var made: [Int: Made] = [:]
      while taken < count {
        while begun < count, begun < taken + atOnce * 2, begun - taken - made.count < atOnce {
          let index = begun
          group.addTask {
            try Task.checkCancellation()
            return (index, try await make(index))
          }
          begun += 1
        }
        guard let (index, result) = try await group.next() else { break }
        made[index] = result
        while let next = made.removeValue(forKey: taken) {
          take(taken, next)
          taken += 1
        }
      }
    }
  }
}
