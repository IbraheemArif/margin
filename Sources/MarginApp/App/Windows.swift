import AppKit
import MarginCore
import MarginUI
import SwiftUI

/// All windows, and which file is open in which.
@MainActor
public final class Windows {
  private let engines: Engines
  private let person: Person
  public private(set) var all: [DocumentWindowController] = []
  private var recents: [RecentDocument] = []
  /// For the menu, which has room for more than the empty window.
  private(set) var recentFiles: [(name: String, url: URL)] = []
  private var corner = NSPoint.zero

  public init(engines: Engines, person: Person) {
    self.engines = engines
    self.person = person
  }

  /// The one the person works in.
  var front: DocumentWindowController? {
    all.first { $0.window?.isKeyWindow == true } ?? all.first { $0.window?.isMainWindow == true }
      ?? all.last
  }

  @discardableResult
  func showEmpty() -> DocumentWindowController {
    let controller = make()
    controller.showWindow(nil)
    return controller
  }

  package func make() -> DocumentWindowController {
    let controller = DocumentWindowController(engines: engines, person: person)
    controller.onClose = { [weak self] closed in self?.all.removeAll { $0 === closed } }
    controller.onKept = { [weak self] in Task { await self?.updateRecents() } }
    controller.onOpen = { [weak self] urls, window in self?.open(urls, in: window) }
    controller.onNewTab = { [weak self] in self?.make() }
    controller.state.recents = recents
    all.append(controller)
    if let window = controller.window {
      if corner == .zero { window.center() }
      corner = window.cascadeTopLeft(from: corner)
    }
    return controller
  }

  /// Opens each file in a window of its own. One that is open already comes to the front instead.
  public func open(_ urls: [URL], in preferred: DocumentWindowController? = nil) {
    for url in urls {
      if let open = all.first(where: { $0.shows(url) }) {
        open.window?.makeKeyAndOrderFront(nil)
        continue
      }
      let free = preferred?.isFree == true ? preferred : all.first { $0.isFree }
      let controller = free ?? make()
      controller.showWindow(nil)
      controller.open(url)
    }
  }

  func closeAll() async {
    for controller in all { await controller.model?.close() }
  }

  // MARK: Recent documents

  /// The last documents, with a word on how each stands.
  package func updateRecents() async {
    let kept = (try? await engines.work.documents()) ?? []
    recentFiles = kept.prefix(10).map { ($0.name, $0.url) }
    recents = kept.prefix(3).map { work in
      RecentDocument(
        id: work.digest.hex, name: work.name, status: Self.status(of: work),
        image: work.cover.flatMap(NSImage.init(data:)).map(Image.init(nsImage:)),
        aspect: work.aspect)
    }
    for controller in all { controller.state.recents = recents }
  }

  static func status(of work: KeptWork, now: Date = .now) -> String {
    let words = Words.current.margin
    if let sent = work.sentAt { return "Sent " + day(sent, now: now) }
    if work.waiting > 0 { return words.leftToFill(work.waiting) }
    if let held = words.held(work.heldDetails, work.heldPages) {
      // *Two details are held back.* is a sentence, and this is a label.
      return held.replacingOccurrences(of: " are held", with: " held")
        .replacingOccurrences(of: " is held", with: " held").trimmingCharacters(in: ["."])
    }
    return "Opened " + day(work.changedAt, now: now)
  }

  /// *today*, *yesterday*, *on Tuesday*, and after a week the date.
  static func day(_ date: Date, now: Date) -> String {
    let calendar = Calendar.current
    let days =
      calendar.dateComponents(
        [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)
      ).day ?? 0
    let locale = Locale(identifier: "en_CA")
    switch days {
    case ...0: return "today"
    case 1: return "yesterday"
    case 2..<7: return "on " + date.formatted(.dateTime.weekday(.wide).locale(locale))
    default: return "on " + date.formatted(.dateTime.day().month(.wide).locale(locale))
    }
  }

  /// The work on a document was deleted in the settings. A window that shows it would keep it again.
  func forgot(_ digest: ContentDigest?) {
    for controller in all {
      guard let model = controller.model, digest == nil || model.digest == digest else { continue }
      controller.forget(model)
    }
    Task { await updateRecents() }
  }
}
