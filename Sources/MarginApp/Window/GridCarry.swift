import MarginCore
import MarginUI
import SwiftUI

/// Pages in hand among all pages at a glance, or files over them, and where they would go.
@MainActor
@Observable
final class GridCarry {
  /// A place between two pages.
  struct Gap: Equatable {
    /// How many pages lie before it.
    var index: Int
    /// The line that shows it.
    var line: CGRect
  }

  /// Nothing while only files are over the pages.
  private(set) var pages: Set<Page.ID> = []
  private(set) var held: Page.ID?
  /// Where the pointer is, from the top left of everything there is to scroll.
  private(set) var pointer = CGPoint.zero
  /// Nil where letting go changes nothing.
  private(set) var gap: Gap?
  /// They were let go of, and settle in their new place from where the hand was.
  private(set) var isLanding = false
  /// How much larger they are there than in the hand.
  private(set) var growth: CGFloat = 1
  /// Escape was pressed, and the rest of this drag does nothing.
  @ObservationIgnored var isLetGo = false
  /// The pages that exist, because they are seen or nearly.
  var near = 0..<0
  /// The list has been put at the page in view.
  @ObservationIgnored var isPlaced = false
  /// What can be seen is worked out in a moment, and nobody has to ask for it again until then.
  @ObservationIgnored var looksSoon = false
  /// Where each page lies that can be seen.
  @ObservationIgnored var cells: [Page.ID: CGRect] = [:]
  /// Of the page in hand as it was taken up. It may be carried far from where it lay.
  private(set) var images = PageImages()

  /// How wide pages are in the hand: as wide as among the small ones at the left.
  private(set) var width = PagesSize.usual.thumb

  func take(_ pages: Set<Page.ID>, holding held: Page.ID, _ images: PageImages, at width: CGFloat) {
    end()
    (self.pages, self.held, self.images, self.width) = (pages, held, images, width)
  }

  func end() { (pages, held, images, gap, isLanding, growth) = ([], nil, PageImages(), nil, false, 1) }

  /// The one in hand goes to the middle of its new place.
  func land(on place: CGRect, by movement: Animation?) {
    guard isLanding, let held else { return }
    withAnimation(movement) {
      (pointer, growth) = (CGPoint(x: place.midX, y: place.midY), place.width / width)
    } completion: { [weak self] in
      // Another one may have been taken up meanwhile.
      if self?.isLanding == true, self?.held == held { self?.end() }
    }
  }

  func letGo() { (gap, isLanding) = (nil, true) }

  /// - Parameter isOver: False where the pointer is beside all of them. Nothing goes anywhere then.
  func move(to place: CGPoint, isOver: Bool, among order: [Page.ID]) {
    pointer = place
    let next = isOver ? nearest(to: place, among: order).flatMap { changes($0, order) ? $0 : nil } : nil
    if next != gap { gap = next }
  }

  /// Pages that are let go of beside themselves stay where they are.
  private func changes(_ gap: Gap, _ order: [Page.ID]) -> Bool {
    guard !pages.isEmpty else { return true }
    let after = order[..<gap.index].filter { !pages.contains($0) } + order.filter(pages.contains)
    return Array(order.prefix(after.count)) != after
  }

  private func nearest(to place: CGPoint, among order: [Page.ID]) -> Gap? {
    let known = order.enumerated().compactMap { index, id in cells[id].map { (index: index, frame: $0) } }
    func distance(_ frame: CGRect) -> CGFloat { max(frame.minY - place.y, place.y - frame.maxY, 0) }
    guard let middle = known.min(by: { distance($0.frame) < distance($1.frame) })?.frame.midY else { return nil }
    let row = known.filter { abs($0.frame.midY - middle) < 1 }
    let height = row.map(\.frame.height).max() ?? 0
    func line(at x: CGFloat) -> CGRect { CGRect(x: x - 1.5, y: middle - height / 2, width: 3, height: height) }
    if let next = row.first(where: { place.x < $0.frame.midX }) {
      return Gap(index: next.index, line: line(at: next.frame.minX - GridPart.gap / 2))
    }
    return row.last.map { Gap(index: $0.index + 1, line: line(at: $0.frame.maxX + GridPart.gap / 2)) }
  }
}

/// The line where they would go, and the pages under the pointer.
struct GridCarryView: View {
  let carry: GridCarry
  let model: DocumentModel
  let pictures: PagePictures

  var body: some View {
    ZStack(alignment: .topLeading) {
      if let line = carry.gap?.line {
        Rectangle().fill(Palette.sage.color)
          .frame(width: line.width, height: line.height)
          .offset(x: line.minX, y: line.minY)
      }
      if let held = carry.held, let page = model.page(held) {
        let height = PageShape.height(page.size.height / page.size.width, at: carry.width)
        let now = pictures.images(of: held)
        CarriedPages(
          images: now.sharp == nil && carry.images.sharp != nil ? carry.images : now,
          size: CGSize(width: carry.width, height: height), count: carry.pages.count, isLanding: carry.isLanding
        )
        .scaleEffect(carry.growth)
        .offset(x: carry.pointer.x - carry.width / 2, y: carry.pointer.y - height / 2)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Files from elsewhere go between the pages, where the line is.
struct GridDrop: DropDelegate {
  let hold: DropHold
  /// Where they are, or nil when they have left.
  let move: (CGPoint?) -> Void
  let drop: ([NSItemProvider]) -> Bool
  let mayDrop: () -> Bool

  func validateDrop(info: DropInfo) -> Bool { mayDrop() && info.hasItemsConforming(to: DroppedFiles.kinds) }
  func dropEntered(info: DropInfo) {
    hold.isOver = false
    move(info.location)
  }

  func dropExited(info: DropInfo) { move(nil) }

  func dropUpdated(info: DropInfo) -> DropProposal? {
    if !hold.isOver { move(info.location) }
    return DropProposal(operation: .copy)
  }

  func performDrop(info: DropInfo) -> Bool {
    hold.isOver = true
    return drop(info.itemProviders(for: DroppedFiles.kinds))
  }
}
