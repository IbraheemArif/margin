import AppKit
import MarginCore
import MarginUI
import UniformTypeIdentifiers

// PDFs and photos dropped on the paper or the margin. They go between the pages, where a line shows.

extension DocumentStage {
  func takeFiles() {
    registerForDraggedTypes(
      [.fileURL, .pdf, .png, .tiff, .string]
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
  }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }

  /// Also called again and again while the pointer rests, so the desk can go on scrolling.
  override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    // Under one of our sheets the document stays as it is. Pages carried out of the strip offer no
    // copy to this app.
    let isSaved = carriesSaved(sender)
    // Nor can anybody see where it would go while all pages lie over it.
    guard model.sheet == nil, !model.gridIsOpen, sender.draggingSourceOperationMask.contains(.copy),
      isSaved || hasFiles(sender)
    else {
      desk.showDrop(at: nil)
      return []
    }
    if isSaved { return overPage(sender) }
    desk.scrollNearEdge(
      at: CGPoint(x: desk.viewport.width / 2, y: convert(sender.draggingLocation, from: nil).y))
    desk.showDrop(at: gap(sender))
    return .copy
  }

  override func draggingExited(_ sender: (any NSDraggingInfo)?) {
    desk.showDrop(at: nil)
    if model.dragged != nil { model.point(to: nil) }
  }
  override func draggingEnded(_ sender: any NSDraggingInfo) {
    desk.showDrop(at: nil)
    if model.dragged != nil { model.point(to: nil) }
    model.dragged = nil
  }

  // MARK: Something that was saved

  /// Only what was taken from the foot of this margin. Words from elsewhere mean nothing to the paper.
  private func carriesSaved(_ sender: any NSDraggingInfo) -> Bool {
    // One that was let go of outside of the window is still remembered here when other words come from another app.
    model.dragged != nil && sender.draggingSource != nil
      && sender.draggingPasteboard.types?.contains(.string) == true
  }

  private func hasFiles(_ sender: any NSDraggingInfo) -> Bool {
    let kinds: Set<NSPasteboard.PasteboardType> = [.fileURL, .pdf, .png, .tiff]
    let promises = Set(NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
    return !kinds.union(promises).isDisjoint(with: sender.draggingPasteboard.types ?? [])
  }

  /// Lights the blank it would go into.
  private func overPage(_ sender: any NSDraggingInfo) -> NSDragOperation {
    desk.scrollNearEdge(
      at: convert(sender.draggingLocation, from: nil).applying(.init(translationX: -left, y: 0)))
    guard let (point, page) = desk.paper(at: sender.draggingLocation), let id = model.dragged,
      let thing = model.savedThings.first(where: { $0.id == id })
    else {
      model.point(to: nil)
      return []
    }
    model.point(to: model.blankPlace(at: point, on: page, for: thing).map(NoteTarget.blank))
    return .copy
  }

  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    let index = gap(sender)
    desk.showDrop(at: nil)
    guard model.sheet == nil, !model.gridIsOpen else { return false }
    if carriesSaved(sender) {
      guard let id = model.dragged, let (point, page) = desk.paper(at: sender.draggingLocation) else { return false }
      model.dragged = nil
      model.point(to: nil)
      return model.putDown(id, at: point, on: page)
    }
    return DroppedFiles.read(sender.draggingPasteboard) { [model] in
      model.insert(dropped: $0, at: index)
    }
  }

  private func gap(_ sender: any NSDraggingInfo) -> Int {
    desk.settleLead()
    return desk.layout.gap(nearestTo: desk.view.convert(sender.draggingLocation, from: nil).y)
  }
}

extension DeskController {
  /// The place on a page under a point of the window. Nil beside the paper and under what lies over it.
  func paper(at window: CGPoint) -> (point: CGPoint, page: Page)? {
    // Fingers may rest on the trackpad while the other hand drags something, and it goes where the paper is seen.
    settleLead()
    let place = view.convert(window, from: nil)
    guard place.x - origin.x < layout.marginLeft(scrolled: origin.x), let index = layout.nearestPage(to: place) else {
      return nil
    }
    let sheet = layout.sheets[index]
    let page = model.packet.pages[index]
    let point = sheet.onPage(place)
    return CGRect(origin: .zero, size: page.size).contains(point) ? (point, page) : nil
  }

  /// The line where pages would go, or nil for none.
  func showDrop(at index: Int?) {
    overlay.showDrop(
      at: index.map { index in
        CGRect(
          x: layout.paperRight - layout.paperWidth, y: layout.line(before: index) - 1.5,
          width: layout.paperWidth, height: 3)
      })
  }
}

extension DeskLayout {
  /// Between which pages something lands that is dropped at a height: the number of pages before it.
  public func gap(nearestTo y: CGFloat) -> Int { sheets.count { $0.frame.midY < y } }

  /// The height of the line that shows it. Before the first page and after the last one it is as far
  /// from the paper as between two.
  public func line(before index: Int) -> CGFloat {
    guard let first = sheets.first, let last = sheets.last else { return paperTop }
    let half = Self.gap * zoom / 2
    if index <= 0 { return first.frame.minY - half }
    if index >= sheets.count { return last.frame.maxY + half }
    return gap(before: index)
  }
}

extension DocumentModel {
  /// Adds what was dropped as one step.
  ///
  /// - Parameter isOver: Called when the pages are there, or none will come.
  func insert(
    dropped files: [URL], at index: Int, goesThere: Bool = false, then isOver: @escaping @MainActor () -> Void = {}
  ) {
    guard !files.isEmpty else { return isOver() }
    let reading = insert(files, at: index, goesThere: goesThere)
    Task {
      await reading.value
      isOver()
      DroppedFiles.deleteCopies(files)
    }
  }
}

extension DroppedFiles {
  /// What was dropped on a view of AppKit's. Returns false if there is no file among it.
  @MainActor
  static func read(_ board: NSPasteboard, then use: @escaping @MainActor ([URL]) -> Void) -> Bool {
    let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
    let files = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    if !files.isEmpty {
      use(files)
      return true
    }
    // Photos and Mail promise a file, and write it when they are told where.
    let promises =
      board.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
    if !promises.isEmpty, let folder = try? newFolder() {
      receive(promises, in: folder, then: use)
      return true
    }
    // Others have only what would be in a file, such as a picture from a web page.
    let kinds: [(NSPasteboard.PasteboardType, String)] = [
      (.pdf, "pdf"), (.png, "png"), (.tiff, "tiff"),
    ]
    for (kind, ending) in kinds {
      guard let data = board.data(forType: kind), let folder = try? newFolder() else { continue }
      let file = folder.appending(path: "Dropped.\(ending)")
      guard (try? data.write(to: file)) != nil else { continue }
      use([file])
      return true
    }
    return false
  }

  @MainActor
  private static func receive(
    _ promises: [NSFilePromiseReceiver], in folder: URL,
    then use: @escaping @MainActor ([URL]) -> Void
  ) {
    Task {
      var files: [URL] = []
      for promise in promises {
        files += await withCheckedContinuation { done in
          let kept = Kept(count: promise.fileTypes.count, done)
          promise.receivePromisedFiles(atDestination: folder, operationQueue: OperationQueue()) {
            kept.add($1 == nil ? $0 : nil)
          }
        }
      }
      if files.isEmpty { deleteFolder(folder) } else { use(files) }
    }
  }

  /// Collects the files of one promise, which arrive one by one on a thread of their own.
  private final class Kept: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: Int
    private var files: [URL] = []
    private let done: CheckedContinuation<[URL], Never>

    init(count: Int, _ done: CheckedContinuation<[URL], Never>) {
      (waiting, self.done) = (max(count, 1), done)
    }

    func add(_ file: URL?) {
      lock.withLock {
        waiting -= 1
        if let file { files.append(file) }
        if waiting == 0 { done.resume(returning: files) }
      }
    }
  }

  static func newFolder() throws -> URL {
    let folder = Outbox.root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    return folder
  }

  private static func deleteFolder(_ folder: URL) {
    try? FileManager.default.removeItem(at: folder)
  }

  /// Once the pages are read, the copies that were made here aren't needed. The files of the person
  /// are never touched.
  static func deleteCopies(_ files: [URL]) {
    let root = Outbox.root.standardizedFileURL
    for folder in Set(files.map { $0.deletingLastPathComponent().standardizedFileURL })
    where folder.deletingLastPathComponent() == root { deleteFolder(folder) }
  }
}
