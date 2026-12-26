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
  /// For the menu.
  private(set) var documents: [Document] = []
  /// The same for the empty window, with their first pages.
  private(set) var papers: [RecentDocument] = []
  var onChange: () -> Void = {}

  /// Whether they were looked for since the app was started, also if nothing came of it.
  private(set) var isKnown = false

  private let keeper: Keeper
  /// Without the pictures and likenesses in them, which would be a lot to have of everything.
  private var known: [DocumentID: (revision: UInt64, glance: WorkGlance)] = [:]
  /// The first pages of the last ones, and of those that were in view.
  private var images: [DocumentID: (revision: UInt64, image: Image?)] = [:]
  private var imagesInOrder: [DocumentID] = []
  /// Those that somebody has seen, and whether the file is still there.
  private var isThere: [DocumentID: Bool] = [:]
  private var all: [(document: Document, glance: WorkGlance?)] = []
  private var updating: Task<Void, Never>?
  private var isOutOfDate = false
  private var publishing: Task<Void, Never>?
  private static let most = 10
  private static let mostImages = 80

  init(_ keeper: Keeper) { self.keeper = keeper }

  subscript(id: String) -> Document? { all.first { $0.document.id.description == id }?.document }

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
    (documents, papers, known, images, imagesInOrder, isThere, all) = ([], [], [:], [:], [], [:], [])
    onChange()
  }

  private func read() async {
    // Nothing is said when it can't be read. Whoever opens a document hears about it.
    guard let everything = try? await keeper.work.documents() else { return }
    var shown: [(document: Document, glance: WorkGlance?)] = []
    // By the work that each was begun with.
    var later: [DocumentID: [EarlierWork]] = [:]
    for document in everything {
      // What a newer one in the same place was begun with isn't shown twice.
      let work = EarlierWork(document: document, glance: await glance(at: document))
      // Nor is what that one was begun with, and so on.
      if await !later[document.id, default: []].haveEverything(of: work, ifSilent: true) {
        shown.append((document, work.glance))
        if shown.count <= Self.most { await readImage(of: document) }
        // Nobody waits for hundreds of others to see the last ones.
        if shown.count == Self.most, all.isEmpty { show(shown) }
      }
      if let older = work.glance?.continues { later[older, default: []].append(work) }
    }
    let left = Set(everything.map(\.id))
    known = known.filter { left.contains($0.key) }
    images = images.filter { left.contains($0.key) }
    isThere = isThere.filter { left.contains($0.key) }
    show(shown)
    // Those that were seen may have gone or come back meanwhile.
    for document in shown.map(\.document) where isThere[document.id] != nil { lookForFile(of: document) }
  }

  private func show(_ shown: [(document: Document, glance: WorkGlance?)]) {
    all = shown
    documents = shown.prefix(Self.most).map(\.document)
    publish()
  }

  private func publish(now: Date = .now) {
    publishing?.cancel()
    publishing = nil
    let words = Words.current.keeping
    func label(_ document: Document) -> String { document.title + "\n" + words.day(document.savedAt, now) }
    let labels = Dictionary(all.map { (label($0.document), 1) }, uniquingKeysWith: +)
    papers = all.map { document, glance in
      RecentDocument(
        id: document.id.description, name: document.title,
        status: Self.status(of: document, glance, saysTime: labels[label(document), default: 1] > 1, now: now),
        image: images[document.id]?.image, aspect: glance?.aspect ?? WorkGlance().aspect,
        isMissing: isThere[document.id] == false)
    }
    onChange()
  }

  /// Several rows come into view together.
  private func publishSoon() {
    guard publishing == nil else { return }
    publishing = Task {
      try? await Task.sleep(for: .milliseconds(40))
      if !Task.isCancelled { publish() }
    }
  }

  /// A row has come into view. Its picture is read, and its disk is asked whether the file is still there.
  func look(at id: String) {
    guard let document = self[id] else { return }
    lookForFile(of: document)
    guard images[document.id]?.image == nil else { return }
    Task {
      await readImage(of: document)
      if images[document.id]?.image != nil { publishSoon() }
    }
  }

  private func lookForFile(of document: Document) {
    Task {
      guard
        let isThere = try? await DiskThreads.run({
          document.locate().map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        })
      else { return }
      // What was dropped without a file is kept with its work.
      let isMissing = !isThere && known[document.id]?.glance.file == nil
      let wasMissing = self.isThere[document.id] == false
      guard self[document.id.description] != nil else { return }
      self.isThere[document.id] = !isMissing
      if isMissing != wasMissing { publishSoon() }
    }
  }

  private func readImage(of document: Document) async {
    if let known = images[document.id], known.revision == document.revision { return }
    guard let cover = try? await keeper.work.glance(at: document.id).cover else { return }
    let image = await Task.detached(priority: .userInitiated) { Self.picture(cover) }.value
    images[document.id] = (
      document.revision,
      image.map { Image(nsImage: NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height))) }
    )
    imagesInOrder.removeAll { $0 == document.id }
    imagesInOrder.append(document.id)
    // One that is scrolled into view again is read again.
    if imagesInOrder.count > Self.mostImages { images[imagesInOrder.removeFirst()] = nil }
  }

  /// Nil for work that can't be read, for example because a newer version saved it. It is still
  /// listed, because it is still there.
  func glance(at document: Document) async -> WorkGlance? {
    if let known = known[document.id], known.revision == document.revision { return known.glance }
    guard var glance = try? await keeper.work.glance(at: document.id) else { return nil }
    (glance.cover, glance.pages) = (nil, [])
    known[document.id] = (document.revision, glance)
    return glance
  }

  /// Never larger than it was made, whatever the file says.
  nonisolated static func picture(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = facts[kCGImagePropertyPixelWidth] as? Int,
      let height = facts[kCGImagePropertyPixelHeight] as? Int,
      (1...PagePictures.coverWidth).contains(width), (1...20_000).contains(height)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(
      source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
  }

  /// - Parameter saysTime: Another one has the same name and was opened on the same day.
  static func status(
    of document: Document, _ glance: WorkGlance?, saysTime: Bool = false, now: Date = .now
  ) -> String {
    status(glance, changedAt: document.savedAt, saysTime: saysTime, now: now)
  }

  /// How it stands, and then the day.
  static func status(_ glance: WorkGlance?, changedAt: Date, saysTime: Bool = false, now: Date = .now) -> String {
    let words = Words.current
    let opened = saysTime ? words.keeping.dayAndTime(changedAt, now) : words.keeping.day(changedAt, now)
    if let sent = glance?.sentAt {
      let sent = words.keeping.sent(words.keeping.day(sent, now))
      return saysTime ? words.keeping.openedToo(sent, opened) : sent
    }
    if let waiting = glance?.waiting, waiting > 0 {
      return words.keeping.openedToo(words.margin.leftToFill(waiting), opened)
    }
    if let glance, let held = words.margin.heldInShort(glance.heldDetails, glance.heldPages) {
      return words.keeping.openedToo(held, opened)
    }
    return words.keeping.opened(opened)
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
  var title: String { URL(filePath: name).title }
}

extension URL {
  /// What the windows call a file: its name without the ending. Whatever is said about a file calls it that.
  var title: String { deletingPathExtension().lastPathComponent }
}
