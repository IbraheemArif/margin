import AppKit
import MarginCore
import MarginUI
import SwiftUI

// Pages on their way to the margin, and back.

extension DeskController {
  struct Leaving {
    var id: Page.ID
    var frame: CGRect
    var image: Image?
  }

  /// The pages that are about to go to the margin, as long as they can still be seen.
  func leavingPages(_ left: [Page]) -> [Leaving] {
    // A closed margin is nothing to fly to, nor from.
    guard hasMargin else { return [] }
    let held = Set(heldPages.map(\.id))
    return layout.sheets.filter { sheet in
      held.contains(sheet.id) && sheet.frame.intersects(visible)
        && !left.contains { $0.id == sheet.id }
    }.map { Leaving(id: $0.id, frame: $0.frame, image: picture(of: $0.id)) }
  }

  private var highestNote: CGFloat { MarginColumn.highest(under: margin.head, width: place.marginWidth) }

  /// - Parameter shift: How far the desk was scrolled since they were seen.
  func letLeave(_ pages: [Leaving], _ shift: CGSize) {
    for page in pages {
      guard
        let note = MarginColumn.sheetFrame(
          of: page.id.uuidString, in: margin.notes, active: margin.active, scroll: 0, highest: highestNote,
          width: place.marginWidth)
      else { continue }
      flights.start(
        .init(
          id: page.id, image: page.image,
          page: page.frame.offsetBy(dx: shift.width, dy: shift.height),
          note: note.offsetBy(dx: -Measure.arrowReach, dy: 0), goesToMargin: true))
    }
    if !pages.isEmpty { updateMargin() }
  }

  func letComeBack(_ pages: [Page], from notes: [MarginNote], _ shift: CGSize) {
    guard hasMargin else { return }
    for page in pages where !shownBefore.contains(page.id) {
      guard let sheet = sheet(of: page.id),
        let note = MarginColumn.sheetFrame(
          of: page.id.uuidString, in: notes, active: margin.active, scroll: 0, highest: highestNote,
          width: place.marginWidth)
      else { continue }
      flights.start(
        .init(
          id: page.id, image: pictures.strip[page.id], page: sheet.frame,
          note: note.offsetBy(dx: -Measure.arrowReach, dy: shift.height), goesToMargin: false))
    }
  }

  func landed(_ id: Page.ID) {
    Glide.still {
      pageLayers[id]?.paper.opacity = 1
      shadows[id]?.opacity = 1
    }
    updateMargin()
  }

  /// A page as it looks on the desk now, with its marks.
  private func picture(of id: Page.ID) -> Image? {
    pageLayers[id]?.picture().map {
      Image(nsImage: NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)))
    } ?? pictures.strip[id]
  }

  var heldPages: [Page] {
    model.packet.heldBack.compactMap { if case .page(let page, _) = $0.kind { page } else { nil } }
  }
}
