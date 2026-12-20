import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Cropping: a frame on the page, and then the rest is gone, also from the copy.

/// The part of a page that will be kept.
struct CropFrame: Equatable {
  let page: Page.ID
  /// Held and moved like any other box. It is on no page.
  var box: Mark

  var area: CGRect { box.frame }
}

extension DocumentModel {
  /// Puts a frame round what is printed on the page in view.
  func beginCropping() {
    guard sheet == nil, let page = currentPage.flatMap({ page($0) }) else { return }
    choose(nil)
    select(nil)
    leaveGrid()
    let whole = CGRect(origin: .zero, size: page.size)
    cropping = CropFrame(page: page.id, box: .box(whole.insetBy(dx: whole.width * 0.06, dy: whole.height * 0.06)))
    let start = cropping
    desk?.handChanged()
    Task { [weak self] in
      guard let print = try? await aside(at: .userInitiated, { page.printedArea }), let self, self.cropping == start
      else { return }
      // A little of the paper round it looks better than letters at the very edge.
      let area = print.insetBy(dx: -14, dy: -14).intersection(whole)
      if area.width > 40, area.height > 40 { self.cropping?.box = .box(area) }
      self.desk?.handChanged()
    }
  }

  /// The same for any page. If it isn't the one in view, it is gone to.
  func crop(_ page: Page.ID) {
    if page != currentPage { go(to: page) }
    beginCropping()
  }

  func endCropping() {
    guard cropping != nil else { return }
    cropping = nil
    desk?.handChanged()
  }

  /// - Parameter isEverywhere: Cuts the same off at every page. Of one with another size it is the same part of it.
  func crop(isEverywhere: Bool) {
    guard let cropping, let page = page(cropping.page) else { return endCropping() }
    let (area, size) = (cropping.area, page.size)
    let pages = isEverywhere ? packet.pages : [page]
    let areas = pages.map { other in
      let (across, up) = (other.size.width / size.width, other.size.height / size.height)
      return (
        other.id,
        CGRect(x: area.minX * across, y: area.minY * up, width: area.width * across, height: area.height * up)
      )
    }
    endCropping()
    let gesture = Packet.Gesture()
    let isDone = change(moves: true) { try $0.crop(Dictionary(uniqueKeysWithValues: areas), during: gesture) }
    guard isDone else { return }
    go(to: page.id)
    let words = Words.current.pages
    sayDone(words.cropped(pages.count), words.croppedDetail, id: "cropped", in: gesture)
  }

  /// Shows all of some pages again.
  func showWhole(_ pages: [Page.ID]) { change(moves: true) { $0.uncrop(pages) } }
}

/// Takes the frame by a corner or a side, moves it, or draws another one.
@MainActor
final class CropGesture: PointerGesture {
  private unowned let desk: DeskController
  private let page: Page
  private let start: CGPoint
  private let before: Mark
  private let handle: Mark.Handle?
  private let isMove: Bool

  init?(_ desk: DeskController, at start: DeskPoint) {
    guard let frame = desk.model.cropping, let page = desk.model.page(frame.page) else { return nil }
    self.desk = desk
    self.page = page
    self.start = start.on(page)
    before = frame.box
    handle = frame.box.handle(at: self.start, within: start.near(12))
    isMove = handle == nil && frame.area.contains(self.start)
  }

  func move(to point: DeskPoint) {
    let place = point.on(page)
    var box = before
    if let handle {
      box = before.resized(handle, to: place, keepingShape: point.flags.contains(.shift), on: page.size)
    } else if isMove {
      let area = before.frame
      let x = min(max(place.x - start.x, -area.minX), page.size.width - area.maxX)
      let y = min(max(place.y - start.y, -area.minY), page.size.height - area.maxY)
      box = before.moved(by: x, y)
    } else {
      let (a, b) = (start.kept(on: page.size), place.kept(on: page.size))
      let area = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
      guard area.width > 12, area.height > 12 else { return }
      box = .box(area)
    }
    desk.model.cropping?.box = box
    desk.handChanged()
  }

  func end() {}

  func cancel() {
    desk.model.cropping?.box = before
    desk.handChanged()
  }
}
