import AppKit
import ImageIO
import MarginUI
import PrivateStore
import SwiftUI

/// The documents that were worked on last, with a word on how each one stands.
///
/// The Mac keeps a list like this too, but out in the open, where forgetting a document wouldn't
/// reach it.
@MainActor
final class Recents {
  /// For the menu, which has room for more than the empty window.
  private(set) var documents: [Document] = []
  /// For the empty window.
  private(set) var papers: [RecentDocument] = []
  var onChange: () -> Void = {}

  /// Whether they were looked for since the app was started, also if nothing came of it.
  private(set) var isKnown = false

  private let keeper: Keeper
  private var known: [DocumentID: (revision: UInt64, glance: WorkGlance, image: Image?)] = [:]
  private var updating: Task<Void, Never>?
  private var isOutOfDate = false
  private static let most = 10

  init(_ keeper: Keeper) { self.keeper = keeper }

  subscript(id: String) -> Document? { documents.first { $0.id.description == id } }

  func update() async {
    isOutOfDate = true
    if updating == nil {
      updating = Task {
        while isOutOfDate {
          isOutOfDate = false
          await read()
        }
        updating = nil
        if !isKnown {
          isKnown = true
          onChange()
        }
      }
    }
    await updating?.value
  }

  /// Everything was deleted, also if what is there can't be read right now.
  func wereForgotten() {
    (documents, papers, known) = ([], [], [:])
    onChange()
  }

  private func read() async {
    // Nothing is said when it can't be read. Whoever opens a document hears about it.
    guard let all = try? await keeper.work.documents() else { return }
    var shown: [(document: Document, glance: WorkGlance?)] = []
    var read: [EarlierWork] = []
    for document in all where shown.count < Self.most {
      // What a newer one in the same place was begun with isn't shown twice.
      let work = EarlierWork(document: document, glance: await glance(at: document))
      // Nor is what that one was begun with, and so on.
      if !read.contains(where: { $0.hasEverything(of: work) }) { shown.append((document, work.glance)) }
      read.append(work)
    }
    let left = Set(all.map(\.id))
    known = known.filter { left.contains($0.key) }
    documents = shown.map(\.document)
    papers = shown.prefix(3).map { document, glance in
      RecentDocument(
        id: document.id.description, name: document.title,
        status: Self.status(of: document, glance), image: known[document.id]?.image,
        aspect: glance?.aspect ?? WorkGlance().aspect)
    }
    onChange()
  }

  /// Nil for work that can't be read, for example because a newer version saved it. It is still
  /// listed, because it is still there.
  func glance(at document: Document) async -> WorkGlance? {
    if let known = known[document.id], known.revision == document.revision { return known.glance }
    guard let glance = try? await keeper.work.glance(at: document.id) else { return nil }
    let cover = glance.cover
    let image = await Task.detached(priority: .userInitiated) { cover.flatMap(Self.picture) }.value
    known[document.id] = (
      document.revision, glance,
      image.map {
        Image(nsImage: NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)))
      }
    )
    return glance
  }

  /// Never larger than it was made, whatever the file says.
  private nonisolated static func picture(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = facts[kCGImagePropertyPixelWidth] as? Int,
      let height = facts[kCGImagePropertyPixelHeight] as? Int,
      (1...PagePictures.coverWidth).contains(width), (1...20_000).contains(height)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(
      source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  }

  static func status(of document: Document, _ glance: WorkGlance?, now: Date = .now) -> String {
    status(glance, changedAt: document.savedAt, now: now)
  }

  static func status(_ glance: WorkGlance?, changedAt: Date, now: Date = .now) -> String {
    let words = Words.current
    if let sent = glance?.sentAt { return words.keeping.sent(words.keeping.day(sent, now)) }
    if let waiting = glance?.waiting, waiting > 0 { return words.margin.leftToFill(waiting) }
    if let glance, let held = words.margin.held(glance.heldDetails, glance.heldPages) {
      // *Two details are held back.* is a sentence, and this is a label.
      return held.replacingOccurrences(of: " are held", with: " held")
        .replacingOccurrences(of: " is held", with: " held").trimmingCharacters(in: ["."])
    }
    return words.keeping.opened(words.keeping.day(changedAt, now))
  }

  // MARK: The menu

  func fill(_ menu: NSMenu, open: @escaping @MainActor (Document) -> Void) {
    let names = documents.map(\.title)
    func all(_ isExact: Bool) -> [String] {
      zip(documents, names).map { document, name in
        // The same form for two people has the same name twice.
        guard names.count(where: { $0 == name }) > 1 else { return name }
        return "\(name), \(Words.current.keeping.moment(document.savedAt, .now, isExact))"
      }
    }
    let short = all(false)
    let titles = Set(short).count == short.count ? short : all(true)
    for (document, title) in zip(documents, titles) { menu.add(title) { open(document) } }
  }
}

extension Document {
  /// What the windows call it.
  var title: String { URL(filePath: name).deletingPathExtension().lastPathComponent }
}
