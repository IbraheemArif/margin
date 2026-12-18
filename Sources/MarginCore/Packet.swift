import Foundation

/// The pages being worked on, in the order they will be sent.
///
/// The files they came from are never changed. Removing a page only takes it off this list, and an
/// export is made from this list alone.
public struct Packet {
  public private(set) var pages: [Page]
  /// Every file that has been opened or added, including ones whose pages were removed since.
  public private(set) var sources: [SourceFile]
  private var history: [Step] = []

  private struct Step {
    let pages: [Page]
    let changed: Page.ID?
  }

  public init(_ source: SourceFile) {
    pages = source.pages.map { $0.separate() }
    sources = [source]
  }

  public var canUndo: Bool { !history.isEmpty }

  public func index(of id: Page.ID) -> Int? { pages.firstIndex { $0.id == id } }

  public mutating func append(_ source: SourceFile) throws {
    guard pages.count + source.pages.count <= Limits.pages else { throw Problem.tooManyPages }
    remember(nil)
    pages += source.pages.map { $0.separate() }
    sources.append(source)
  }

  public mutating func remove(_ id: Page.ID) throws {
    guard let index = index(of: id) else { return }
    guard pages.count > 1 else { throw Problem.lastPage }
    remember(id)
    pages.remove(at: index)
  }

  public mutating func move(_ id: Page.ID, to target: Int) {
    guard let index = index(of: id), pages.indices.contains(target), index != target else { return }
    remember(id)
    pages.insert(pages.remove(at: index), at: target)
  }

  /// Throws rather than ignoring a mark it can't keep, so a blackout is never lost quietly.
  public mutating func add(_ mark: Mark, to id: Page.ID) throws {
    guard let index = index(of: id), mark.isUsable(on: pages[index].size) else {
      throw Problem.unusableMark
    }
    remember(id)
    pages[index].marks.append(mark)
  }

  /// Takes back the last change and returns the page it was about, if it was about one page.
  @discardableResult
  public mutating func undo() -> Page.ID? {
    guard let step = history.popLast() else { return nil }
    pages = step.pages
    return step.changed
  }

  private mutating func remember(_ id: Page.ID?) {
    history.append(Step(pages: pages, changed: id))
  }
}
