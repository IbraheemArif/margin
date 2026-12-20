import CoreGraphics
import Foundation

/// Everything done to a document, as it can be kept between sittings: the pages in their order,
/// the marks on them, and what is held back. Undo starts afresh.
///
/// It says which files and pictures the pages come from by their digest, and never holds their
/// bytes. Whoever keeps it keeps `Packet.pictures` beside it, and finds the files again.
///
/// Marks say what was under a black area, so this is as private as the document itself.
public struct SavedWork: Codable, Equatable, Sendable {
  /// The second one knows remarks in the margin, and the third one cropped pages, stars, hexagons and speech
  /// bubbles. Work without
  /// any is still written the way it was before.
  public static let currentVersion = 3

  public struct Source: Codable, Equatable, Sendable {
    public let digest: ContentDigest
    /// Only for telling the person which file is missing.
    public let name: String
  }

  struct SavedPage: Codable, Equatable, Sendable {
    let id: UUID
    let sheet: SavedSheet
    let original: SavedSheet?
    /// Also said of a page that was deleted, so that a version that doesn't know about that never sends it.
    let isHeld: Bool
    var isGone: Bool?
    var trim: SavedTrim?
    let marks: [Mark]
  }

  enum SavedSheet: Codable, Equatable, Sendable {
    /// `file` counts in `sources`, and `page` from 0.
    case page(Int, file: Int, turn: QuarterTurn)
    case picture(ContentDigest, size: CGSize, turn: QuarterTurn)
  }

  /// What was kept of a page that was cropped. Work without any is still written the way it was before.
  struct SavedTrim: Codable, Equatable, Sendable {
    var sheet: CGRect?
    var original: CGRect?
  }

  public let version: Int
  /// The files that are needed to restore it.
  public let sources: [Source]
  let pages: [SavedPage]

  /// The pictures that are needed to restore it.
  public var pictures: Set<ContentDigest> {
    Set(
      pages.flatMap { [$0.sheet, $0.original] }.compactMap { sheet in
        if case .picture(let digest, _, _) = sheet { digest } else { nil }
      })
  }

  // MARK: As bytes

  /// Reads what `data()` made. It is treated like a file from a stranger, because other software
  /// may have changed it since.
  public init(reading data: Data) throws {
    guard data.count <= Limits.savedWorkBytes else { throw Problem.savedWorkTooLarge }
    struct Version: Decodable { let version: Int }
    let decoder = JSONDecoder()
    guard let version = try? decoder.decode(Version.self, from: data).version, version > 0 else {
      throw Problem.savedWorkDamaged
    }
    // Looked at first: a newer version may mean something else by everything that follows.
    guard version <= Self.currentVersion else { throw Problem.savedByNewerVersion }
    guard let work = try? decoder.decode(SavedWork.self, from: data) else {
      throw Problem.savedWorkDamaged
    }
    self = work
  }

  public func data() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(self)
    guard data.count <= Limits.savedWorkBytes else { throw Problem.savedWorkTooLarge }
    return data
  }

  /// Throws if there is so much in it that bringing it back would take too long. It is asked for what
  /// is about to be kept as well, so that nothing is kept that can't be opened again.
  public func checkSize() throws {
    var (marks, points, text) = (0, 0, 0)
    for mark in pages.lazy.flatMap(\.marks) {
      marks += 1
      text += mark.remark?.utf8.count ?? 0
      switch mark.kind {
      case .pen(let stroke), .highlighter(let stroke): points += stroke.points.count
      case .highlight(let words): points += words.areas.count
      case .signature(let placed):
        points += placed.signature.strokes.reduce(0) { $0 + $1.count }
      case .text(let note): text += note.text.utf8.count
      case .answer(let answer): text += answer.value.utf8.count
      case .blackout(let blackout): text += blackout.text?.utf8.count ?? 0
      case .line, .arrow, .box, .circle, .figure, .place: break
      case .stamp(let stamp): text += stamp.text.utf8.count
      }
    }
    guard marks <= Limits.savedMarks, points <= Limits.savedPoints, text <= Limits.savedText else {
      throw Problem.savedWorkTooLarge
    }
  }

  private static func version(for pages: [SavedPage]) -> Int {
    let marks = pages.lazy.flatMap(\.marks)
    let isNew =
      pages.contains { $0.trim != nil } || marks.contains(where: \.isOfVersion3)
    if isNew { return 3 }
    return marks.contains { $0.remark != nil || $0.isPlace } ? 2 : 1
  }

  init(sources: [Source], pages: [SavedPage]) {
    (version, self.sources, self.pages) = (Self.version(for: pages), sources, pages)
  }

  init(_ packet: Packet) {
    var sources: [Source] = []
    func saved(_ sheet: Sheet) -> SavedSheet {
      switch sheet.content {
      case .picture(let picture):
        var whole = sheet
        whole.trim = nil
        return .picture(picture.digest, size: (-sheet.turn).size(whole.size), turn: sheet.turn)
      case .file(let source, let page):
        let file =
          sources.firstIndex { $0.digest == source.digest }
          ?? {
            sources.append(Source(digest: source.digest, name: source.url.lastPathComponent))
            return sources.count - 1
          }()
        return .page(page, file: file, turn: sheet.turn)
      }
    }
    pages = packet.everyPage.map { page in
      let trim = SavedTrim(sheet: page.sheet.trim, original: page.original?.trim)
      return SavedPage(
        id: page.id, sheet: saved(page.sheet), original: page.original.map(saved),
        isHeld: !page.isSent, isGone: page.isGone ? true : nil, trim: trim == SavedTrim() ? nil : trim,
        marks: page.marks)
    }
    self.sources = sources
    version = Self.version(for: pages)
  }
}

extension Packet {
  /// What to keep, and what `init(restoring:files:pictures:)` takes back.
  public var savedWork: SavedWork { SavedWork(self) }

  /// The pictures among the pages, also of pages that were taken out.
  public var pictures: [PagePicture] {
    var seen: Set<ContentDigest> = []
    return everyPage.flatMap { [$0.sheet, $0.original] }.compactMap { sheet -> PagePicture? in
      guard case .picture(let picture) = sheet?.content else { return nil }
      return seen.insert(picture.digest).inserted ? picture : nil
    }
  }

  /// Brings work back, with the files and pictures it was about, or throws. It never brings back
  /// only a part: a black area that went missing would be sent uncovered.
  public init(
    restoring work: SavedWork, files: [SourceFile], pictures: [ContentDigest: Data] = [:]
  ) throws {
    guard (1...SavedWork.currentVersion).contains(work.version) else { throw Problem.savedByNewerVersion }
    guard !work.pages.isEmpty, work.pages.count <= Limits.pages,
      work.sources.count <= Limits.pages * 2, work.pages.contains(where: { !$0.isHeld }),
      Set(work.pages.map(\.id)).count == work.pages.count
    else { throw Problem.savedWorkDamaged }
    try work.checkSize()

    let found = try work.sources.map { source in
      guard let file = files.first(where: { $0.digest == source.digest }) else {
        throw Problem.missingSource(String(source.name.prefix(100)))
      }
      return file
    }
    var known: [ContentDigest: PagePicture] = [:]
    func sheet(_ saved: SavedWork.SavedSheet) throws -> Sheet {
      var sheet: Sheet
      switch saved {
      case .page(let page, let file, let turn):
        guard found.indices.contains(file), found[file].faces.indices.contains(page) else {
          throw Problem.savedWorkDamaged
        }
        sheet = Sheet(found[file], page: page)
        sheet.turn = turn
      case .picture(let digest, let size, let turn):
        guard Sheet.isUsable(size) else { throw Problem.savedWorkDamaged }
        // Compared before anything tries to decode it.
        if known[digest] == nil, let data = pictures[digest], ContentDigest(of: data) == digest {
          known[digest] = try PagePicture(stored: data)
        }
        guard let picture = known[digest] else { throw Problem.missingPicture }
        sheet = Sheet(picture, size: size)
        sheet.turn = turn
      }
      return sheet
    }

    func trimmed(_ sheet: Sheet, to trim: CGRect?) throws -> Sheet {
      guard let trim else { return sheet }
      var cut = sheet
      let whole = CGRect(origin: .zero, size: (-sheet.turn).size(sheet.size))
      guard trim.minX.isFinite, trim.minY.isFinite, whole.insetBy(dx: -0.5, dy: -0.5).contains(trim) else {
        throw Problem.savedWorkDamaged
      }
      cut.trim = trim
      guard Sheet.isUsable(cut.size) else { throw Problem.savedWorkDamaged }
      return cut
    }

    var seen: Set<Mark.ID> = []
    var everyPage = try work.pages.map { saved in
      try Task.checkCancellation()
      var page = Page(try trimmed(sheet(saved.sheet), to: saved.trim?.sheet), id: saved.id)
      page.original = try saved.original.map { try trimmed(sheet($0), to: saved.trim?.original) }
      page.isHeld = saved.isHeld
      page.isGone = saved.isGone == true && saved.isHeld
      guard saved.marks.count <= Limits.marksPerPage else { throw Problem.savedWorkDamaged }
      for mark in saved.marks {
        // Nothing that could be put on a page is refused here, and nothing else gets in.
        guard mark.isUsable(on: page.size), seen.insert(mark.id).inserted else {
          throw Problem.savedWorkDamaged
        }
      }
      page.marks = saved.marks
      return page
    }
    // Setting words is most of the work, and pages don't depend on each other.
    everyPage.withUnsafeMutableBufferPointer { pages in
      nonisolated(unsafe) let pages = pages
      DispatchQueue.concurrentPerform(iterations: pages.count) { index in
        pages[index].marks = pages[index].marks.map(\.refitted)
      }
    }
    self.init(everyPage: everyPage, sources: found)
  }
}

extension Mark {
  /// Another version of macOS may set the same words higher, and a frame that is too low for them
  /// would cut off the last line.
  fileprivate var refitted: Mark {
    guard case .text(var note) = kind else { return self }
    note.fit()
    var mark = self
    mark.kind = .text(note)
    return mark
  }
}

extension Mark {
  /// Whether an app that only knows the second version couldn't read it.
  fileprivate var isOfVersion3: Bool {
    switch kind {
    case .figure, .stamp: true
    default: false
    }
  }
}
