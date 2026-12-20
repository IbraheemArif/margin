import MarginCore
import MarginUI
import SwiftUI

/// A drag over all pages at a glance that picks every page it goes over.
@MainActor
@Observable
final class GridSweep {
  /// Where it began, from the top left of everything there is to scroll. Nil while there is none.
  private(set) var start: CGPoint?
  private(set) var now = CGPoint.zero
  /// What was picked before.
  @ObservationIgnored private(set) var before: Set<Page.ID> = []
  /// Every page that was in sight since it began. What has scrolled away since is still under it.
  @ObservationIgnored private var papers: [Page.ID: CGRect] = [:]

  var area: CGRect? {
    start.map { CGRect(x: $0.x, y: $0.y, width: now.x - $0.x, height: now.y - $0.y).standardized }
  }

  func begin(at place: CGPoint, _ picked: Set<Page.ID>) { (start, now, before, papers) = (place, place, picked, [:]) }

  /// What is picked then: that, and everything from before.
  func go(to place: CGPoint, over seen: [(Page.ID, CGRect)]) -> Set<Page.ID> {
    now = place
    for (id, paper) in seen { papers[id] = paper }
    guard let area else { return before }
    // A line that goes straight down has no width.
    return before.union(papers.filter { $0.value.intersects(area.insetBy(dx: -0.5, dy: -0.5)) }.keys)
  }

  func end() { (start, papers) = (nil, [:]) }
}

struct GridSweepView: View {
  let sweep: GridSweep

  var body: some View {
    if let area = sweep.area {
      Rectangle().fill(Palette.sage.color.opacity(0.14))
        .overlay { Rectangle().strokeBorder(Palette.sage.color.opacity(0.7), lineWidth: 1) }
        .frame(width: area.width, height: area.height)
        .offset(x: area.minX, y: area.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
  }
}
