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
  public static let currentVersion = 1

  public struct Source: Codable, Equatable, Sendable {
    public let digest: ContentDigest
    /// Only for telling the person which file is missing.
    public let name: String
  }

  struct SavedPage: Codable, Equatable, Sendable {
    let id: UUID
    let sheet: SavedSheet
    let original: SavedSheet?
    let isHeld: Bool
    let marks: [Mark]
  }

  enum SavedSheet: Codable, Equatable, Sendable {
    /// `file` counts in `sources`, and `page` from 0.
    case page(Int, file: Int, turn: QuarterTurn)
    case picture(ContentDigest, size: CGSize, turn: QuarterTurn)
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

  init(_ packet: Packet) {
    var sources: [Source] = []
    func saved(_ sheet: Sheet) -> SavedSheet {
      switch sheet.content {
      case .picture(let picture):
        return .picture(picture.digest, size: (-sheet.turn).size(sheet.size), turn: sheet.turn)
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
      SavedPage(
        id: page.id, sheet: saved(page.sheet), original: page.original.map(saved),
        isHeld: page.isHeld, marks: page.marks)
    }
    self.sources = sources
    version = Self.currentVersion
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
    guard work.version == SavedWork.currentVersion else { throw Problem.savedByNewerVersion }
    guard !work.pages.isEmpty, work.pages.count <= Limits.pages,
      work.sources.count <= Limits.pages * 2, work.pages.contains(where: { !$0.isHeld }),
      Set(work.pages.map(\.id)).count == work.pages.count
    else { throw Problem.savedWorkDamaged }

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

    var seen: Set<Mark.ID> = []
    let everyPage = try work.pages.map { saved in
      var page = Page(try sheet(saved.sheet), id: saved.id)
      page.original = try saved.original.map(sheet)
      page.isHeld = saved.isHeld
      guard saved.marks.count <= Limits.marksPerPage else { throw Problem.savedWorkDamaged }
      page.marks = try saved.marks.map { mark in
        // Nothing that could be put on a page is refused here, and nothing else gets in.
        guard mark.isUsable(on: page.size), seen.insert(mark.id).inserted else {
          throw Problem.savedWorkDamaged
        }
        return mark.refitted
      }
      return page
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
