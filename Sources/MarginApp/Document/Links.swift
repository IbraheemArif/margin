import AppKit
import MarginCore
import MarginUI
import PDFKit

/// A place on a page that leads to another page or to the web.
struct PageLink: Equatable, Sendable {
  enum Target: Equatable, Sendable {
    /// Counted from 0 in the file that the link is in, whatever was done with the pages since.
    case page(Int)
    case web(URL)
  }

  var area: CGRect
  var target: Target
}

/// The links of the pages in view. They are read before anybody is on them, so that the pointer knows at once.
@MainActor
final class PageLinks {
  private var found: [Page.ID: (look: Page.Look, links: [PageLink])] = [:]

  /// For whoever lists them: there are some on this page that weren't known before.
  var onFound: (Page.ID) -> Void = { _ in }

  func read(_ page: Page) {
    guard found[page.id]?.look != page.look else { return }
    found[page.id] = (page.look, [])
    guard let (file, index) = page.source else { return }
    let (id, look, fromFile) = (page.id, page.look, page.fromFile)
    Task { [weak self] in
      let links = try? await aside(at: .utility) { file.links(on: index) }
      guard let self, let links, found[id]?.look == look else { return }
      let there = links.map { PageLink(area: $0.area.applying(fromFile), target: $0.target) }
      found[id] = (look, there.filter { page.shows($0.area) })
      if !there.isEmpty { onFound(id) }
    }
  }

  /// Nothing under a black area can be pressed, nor seen by the pointer.
  func link(at point: CGPoint, on page: Page) -> PageLink? {
    guard !page.blackAreas.contains(where: { $0.contains(point) }) else { return nil }
    return all(on: page).last { $0.area.insetBy(dx: -1, dy: -1).contains(point) }
  }

  func all(on page: Page) -> [PageLink] {
    guard let known = found[page.id], known.look == page.look else { return [] }
    return known.links
  }
}

extension SourceFile {
  /// More than anybody puts on a page. Some files have them by the hundred thousand.
  private static let mostLinks = 2_000

  fileprivate func links(on index: Int) -> [PageLink] {
    withPage(index) { page in
      page.annotations.prefix(Self.mostLinks).compactMap { note in
        guard note.type == "Link", note.bounds.width > 1, note.bounds.height > 1 else { return nil }
        if let address = (note.action as? PDFActionURL)?.url ?? note.url {
          return address.canBeOpened ? PageLink(area: note.bounds, target: .web(address)) : nil
        }
        guard let goal = (note.action as? PDFActionGoTo)?.destination.page ?? note.destination?.page,
          let place = page.document?.index(for: goal), place != NSNotFound
        else { return nil }
        return PageLink(area: note.bounds, target: .page(place))
      }
    } ?? []
  }
}

extension URL {
  /// Only what a browser or Mail opens. A link to a file or to another app could do something on this Mac.
  fileprivate var canBeOpened: Bool {
    switch scheme?.lowercased() {
    case "http", "https": host()?.isEmpty == false
    case "mailto": true
    default: false
    }
  }
}

extension DocumentModel {
  /// Goes to a page at once. For the web it asks first and shows the whole address, because what is printed may say
  /// something else.
  func follow(_ link: PageLink, on page: Page) {
    endTyping()
    let words = Words.current.links
    switch link.target {
    case .page(let index):
      guard let goal = goal(of: index, from: page), goal.id != page.id,
        let from = packet.index(of: page.id), let to = packet.index(of: goal.id)
      else { return }
      go(to: goal.id)
      say(words.nowOn(to + 1), id: "link", button: words.back(from + 1)) { [weak self] in self?.go(to: page.id) }
    case .web(let address):
      say(words.openQuestion, String(address.absoluteString.prefix(300)), id: "link", button: words.open) {
        NSWorkspace.shared.open(address)
      }
    }
  }

  /// Whether a press on it would lead anywhere. The page may have been taken out.
  func leadsSomewhere(_ link: PageLink, on page: Page) -> Bool {
    guard case .page(let index) = link.target else { return true }
    return goal(of: index, from: page).map { $0.id != page.id } ?? false
  }

  private func goal(of index: Int, from page: Page) -> Page? {
    guard let file = page.source?.file else { return nil }
    return packet.pages.first { $0.source?.file === file && $0.source?.index == index }
  }
}
