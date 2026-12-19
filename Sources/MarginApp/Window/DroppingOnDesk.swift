import AppKit
import MarginCore
import MarginUI
import UniformTypeIdentifiers

// PDFs and photos dropped on the paper or the margin. They go between the pages, where a line shows.

extension DocumentStage {
  func takeFiles() {
    registerForDraggedTypes(
      [.fileURL, .pdf, .png, .tiff]
        + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
  }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }

  /// Also called again and again while the pointer rests, so the desk can go on scrolling.
  override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    // Under one of our sheets the document stays as it is. Pages carried out of the strip offer no
    // copy to this app.
    guard model.sheet == nil, sender.draggingSourceOperationMask.contains(.copy) else {
      desk.showDrop(at: nil)
      return []
    }
    desk.scrollNearEdge(at: convert(sender.draggingLocation, from: nil).y)
    desk.showDrop(at: gap(sender))
    return .copy
  }

  override func draggingExited(_ sender: (any NSDraggingInfo)?) { desk.showDrop(at: nil) }
  override func draggingEnded(_ sender: any NSDraggingInfo) { desk.showDrop(at: nil) }

  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    let index = gap(sender)
    desk.showDrop(at: nil)
    guard model.sheet == nil else { return false }
    return DroppedFiles.read(sender.draggingPasteboard) { [model] in
      model.insert(dropped: $0, at: index)
    }
  }

  private func gap(_ sender: any NSDraggingInfo) -> Int {
    desk.layout.gap(nearestTo: desk.view.convert(sender.draggingLocation, from: nil).y)
  }
}

extension DeskController {
  /// The line where pages would go, or nil for none.
  func showDrop(at index: Int?) {
    overlay.showDrop(
      at: index.map { index in
        CGRect(
          x: layout.paperRight - layout.paperWidth, y: layout.line(before: index) - 1.5,
          width: layout.paperWidth, height: 3)
      })
  }

  /// Scrolls while something is held near the top or the foot of the window, faster the nearer it
  /// is. `y` is from the top.
  func scrollNearEdge(at y: CGFloat) {
    let reach: CGFloat = 56
    let (above, below) = (reach - y, y - (viewport.height - reach))
    let now = ProcessInfo.processInfo.systemUptime
    defer { lastDropStep = now }
    let depth = min(max(above, below) / reach, 1)
    guard depth > 0 else { return }
    // After a pause it goes on from where it is, and doesn't make up for the time.
    let step = 900 * depth * depth * CGFloat(min(now - lastDropStep, 0.05))
    userScrolls()
    scroll(to: CGPoint(x: origin.x, y: origin.y + (above > below ? -step : step)))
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
  func insert(dropped files: [URL], at index: Int, goesThere: Bool = false) {
    let reading = insert(files, at: index, goesThere: goesThere)
    Task {
      await reading.value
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
