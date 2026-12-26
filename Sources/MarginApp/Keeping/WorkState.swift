import CoreGraphics
import Foundation
import MarginCore
import PrivateStore

/// Everything to keep about one document. It never includes the document itself.
///
/// It is kept as JSON, and work that someone saved with one version has to open in every later one.
/// A new field is optional. Anything else raises `currentVersion` and needs a test with the old one.
/// What comes back is checked as if a stranger had written it.
public struct WorkState: Codable, Equatable, Sendable {
  public static let currentVersion = 1
  /// Also the ones that were added and taken away again are never written to.
  private static let mostFiles = 10_000

  /// A file or photo that was added. The store has its bytes.
  public struct Added: Codable, Equatable, Sendable {
    public var id: AttachmentID
    public var digest: ContentDigest
    /// Only for telling the person which one is missing.
    public var name: String
  }

  public private(set) var version = currentVersion
  /// What the document's own pages come from: its digest, or for a photo that of its picture.
  public var document: ContentDigest
  public var work: SavedWork
  public var added: [Added]
  /// The files that were added, as they are on this Mac, only so that no copy is ever saved over one of them.
  public var originals: [Original]
  public var blanks: Blanks
  /// What versions up to 0.9.4 have written and drawn. They knew fewer lines to sign, and nobody has to sign one again on
  /// which some of that stands. Nil in what they have kept themselves, which doesn't say so.
  public var earlierMarks: [UUID]?
  /// Earlier work that may belong to this PDF. It was asked about, and nobody answered yet.
  public var unanswered: [DocumentID]
  public var glance: WorkGlance
  /// How the answers look, if not like the form.
  public var formLook = FormLook()
  /// Nothing proved that this is the last state there was, and nothing was changed in it since.
  public var mayBeOlder = false
  /// Where the person was reading. Nil at the beginning of the document.
  public var place: Place?
  /// What it was right after it was joined from several files, which is what *Revert to Original* goes back to. Nil
  /// for a document that begins as its own file.
  public var beginning: SavedWork?

  /// A line on a page.
  public struct Place: Codable, Equatable, Sendable {
    public var page: UUID
    /// How far it is from the top of the page, in points of the page. Less than nothing in the gap over
    /// it.
    public var depth: CGFloat

    fileprivate var isUsable: Bool { depth.isFinite && abs(depth) <= Limits.pageOffset }
  }

  public init(
    document: ContentDigest, work: SavedWork, added: [Added] = [], originals: [Original] = [],
    blanks: Blanks = Blanks(), unanswered: [DocumentID] = [], glance: WorkGlance = WorkGlance(),
    place: Place? = nil
  ) {
    self.document = document
    self.work = work
    self.added = added
    self.originals = originals
    self.blanks = blanks
    self.unanswered = unanswered
    self.glance = glance
    self.place = place
  }

  private enum CodingKeys: String, CodingKey {
    case version, document, work, added, blanks, unanswered, glance, place, mayBeOlder, formLook, beginning
    case earlierMarks
    case originals = "files"
    /// Where they were, and nothing else about them. Only read.
    case places = "originals"
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    // Looked at first: a newer version may mean something else by everything that follows. Whoever
    // gets this error leaves the work as it is.
    guard version <= Self.currentVersion else { throw Problem.savedByNewerVersion }
    guard version > 0 else { throw Problem.savedWorkDamaged }
    document = try values.decode(ContentDigest.self, forKey: .document)
    work = try values.decode(SavedWork.self, forKey: .work)
    added = try values.decode([Added].self, forKey: .added)
    if let files = try values.decodeIfPresent([Original].self, forKey: .originals) {
      originals = Array(files.prefix(Self.mostFiles))
    } else {
      // One that can't be a place protects nothing, and is no reason to refuse the work.
      originals = (try values.decodeIfPresent([String].self, forKey: .places) ?? [])
        .prefix(Self.mostFiles).compactMap(Original.init(path:))
    }
    blanks = try values.decode(Blanks.self, forKey: .blanks)
    earlierMarks = try? values.decodeIfPresent([UUID].self, forKey: .earlierMarks)
    unanswered = Array((try values.decodeIfPresent([DocumentID].self, forKey: .unanswered) ?? []).prefix(1_000))
    glance = try values.decode(WorkGlance.self, forKey: .glance)
    // What can't be read of it is no reason to refuse the work.
    if let look = try? values.decodeIfPresent(FormLook.self, forKey: .formLook), look.isUsable { formLook = look }
    mayBeOlder = try values.decodeIfPresent(Bool.self, forKey: .mayBeOlder) ?? false
    // One that can't be found is no reason to refuse the work either.
    let place = try? values.decodeIfPresent(Place.self, forKey: .place)
    self.place = place?.isUsable == true ? place : nil
    // Without it the document goes back to its own file, and nothing else is lost.
    beginning = try? values.decodeIfPresent(SavedWork.self, forKey: .beginning)
    guard added.count <= Limits.pages * 2 else { throw Problem.savedWorkDamaged }
    try work.checkSize()
  }

  public func encode(to encoder: any Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(version, forKey: .version)
    try values.encode(document, forKey: .document)
    try values.encode(work, forKey: .work)
    try values.encode(added, forKey: .added)
    try values.encode(originals, forKey: .originals)
    try values.encode(blanks, forKey: .blanks)
    try values.encodeIfPresent(earlierMarks, forKey: .earlierMarks)
    if !unanswered.isEmpty { try values.encode(unanswered, forKey: .unanswered) }
    try values.encode(glance, forKey: .glance)
    if formLook != FormLook() { try values.encode(formLook, forKey: .formLook) }
    if mayBeOlder { try values.encode(true, forKey: .mayBeOlder) }
    try values.encodeIfPresent(place, forKey: .place)
    try values.encodeIfPresent(beginning, forKey: .beginning)
  }

  /// The same, when only the list of documents wants to know.
  struct OnlyGlance: Decodable, Sendable {
    let glance: WorkGlance

    private enum Keys: String, CodingKey { case version, glance }

    init(from decoder: any Decoder) throws {
      let values = try decoder.container(keyedBy: Keys.self)
      guard try values.decode(Int.self, forKey: .version) <= WorkState.currentVersion else {
        throw Problem.savedByNewerVersion
      }
      glance = try values.decode(WorkGlance.self, forKey: .glance)
    }
  }
}

/// How a document stands, for the list of recent ones and for recognising it. Everything that was added to it after
/// the first version is optional.
public struct WorkGlance: Codable, Equatable, Sendable {
  /// Whether anything was done. Otherwise it was only looked at.
  public var hasWork = false
  /// How many things still wait for the person.
  public var waiting = 0
  public var heldDetails = 0
  public var heldPages = 0
  public var sentAt: Date?
  /// A small picture of the first page, as a PNG or JPEG.
  public var cover: Data?
  /// Height divided by width of the first page.
  public var aspect = 792.0 / 612
  /// The work that this one took everything from: on an older version of the same PDF, or on one with the same
  /// contents. As long as both lie in the same place, nobody needs to be shown both.
  public var continues: DocumentID?
  /// When something was last done to that one by then. What was done to it later isn't in this.
  public var continuedAt: Date?
  /// When something was last done to it. Looking at it makes it the last one that was opened, and changes nothing here.
  public var changedAt: Date?
  /// The likeness of each page of the document itself, for knowing them again in another version of it.
  public var pages: [PageLikeness?] = []
  /// The document itself, if it has no file on this Mac because it was dropped without one.
  public var file: AttachmentID?

  public init() {}

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    hasWork = try values.decode(Bool.self, forKey: .hasWork)
    waiting = try values.decode(Int.self, forKey: .waiting)
    heldDetails = try values.decode(Int.self, forKey: .heldDetails)
    heldPages = try values.decode(Int.self, forKey: .heldPages)
    sentAt = try values.decodeIfPresent(Date.self, forKey: .sentAt)
    cover = try values.decodeIfPresent(Data.self, forKey: .cover)
    aspect = try values.decode(Double.self, forKey: .aspect)
    continues = try values.decodeIfPresent(DocumentID.self, forKey: .continues)
    continuedAt = try values.decodeIfPresent(Date.self, forKey: .continuedAt)
    changedAt = try values.decodeIfPresent(Date.self, forKey: .changedAt)
    pages = try values.decodeIfPresent([PageLikeness?].self, forKey: .pages) ?? []
    file = try values.decodeIfPresent(AttachmentID.self, forKey: .file)
    guard [waiting, heldDetails, heldPages].allSatisfy({ (0...10_000_000).contains($0) }),
      (1 / Limits.pageSide...Limits.pageSide).contains(aspect),
      [sentAt, changedAt, continuedAt].allSatisfy({ abs($0?.timeIntervalSinceReferenceDate ?? 0) < 1e11 }),
      pages.count <= Limits.pages
    else { throw Problem.savedWorkDamaged }
  }
}

extension WorkState {
  /// What the person said about blanks: which aren't any, and which were missed.
  public struct Blanks: Equatable, Sendable {
    public var ignored: [UUID: Set<String>] = [:]
    public var added: [UUID: [FormBlank]] = [:]

    public init() {}

    /// The pages about which something else was said there.
    func pages(otherThanIn other: Blanks) -> Set<UUID> {
      Set(ignored.keys).union(added.keys).union(other.ignored.keys).union(other.added.keys).filter {
        ignored[$0] != other.ignored[$0] || added[$0] != other.added[$0]
      }
    }
  }
}

extension WorkState.Blanks: Codable {
  /// One page's. A dictionary with such keys is written in different ways by different versions of
  /// macOS, so there is none in what is kept.
  private struct OnPage: Codable {
    var page: UUID
    var ignored: [String]
    var added: [FormBlank]
  }

  private static let mostOnPage = 5_000

  public func encode(to encoder: any Encoder) throws {
    let pages = Set(ignored.keys).union(added.keys).sorted { $0.uuidString < $1.uuidString }
    var container = encoder.singleValueContainer()
    try container.encode(
      pages.map {
        OnPage(page: $0, ignored: (ignored[$0] ?? []).sorted(), added: added[$0] ?? [])
      })
  }

  public init(from decoder: any Decoder) throws {
    let pages = try decoder.singleValueContainer().decode([OnPage].self)
    guard pages.count <= Limits.pages else { throw Problem.savedWorkDamaged }
    for page in pages {
      guard page.ignored.count <= Self.mostOnPage, page.added.count <= Self.mostOnPage,
        page.added.allSatisfy(\.isUsable)
      else { throw Problem.savedWorkDamaged }
      if !page.ignored.isEmpty { ignored[page.page] = Set(page.ignored) }
      if !page.added.isEmpty { added[page.page] = page.added }
    }
  }
}

extension FormBlank {
  /// Whether it can be shown and written in, wherever it came from.
  fileprivate var isUsable: Bool {
    func isArea(_ rect: CGRect) -> Bool {
      let edges = [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height]
      return edges.allSatisfy { $0.isFinite && abs($0) <= Limits.pageOffset } && !rect.isEmpty
    }
    let words = [id, name, choice?.id ?? "", choice?.name ?? ""]
    let isLengthSound = longest.map { $0.isFinite && (0...Limits.pageOffset).contains($0) } ?? true
    return isArea(area) && isLengthSound && cells.count <= 1_000 && cells.allSatisfy(isArea)
      && words.allSatisfy { $0.utf8.count <= 1_000 }
  }
}
