import CoreGraphics
import Foundation
import MarginUI
import Testing

@testable import MarginApp

@Suite("Where things lie")
struct LayoutTests {
  private let letter = CGSize(width: 612, height: 792)
  private let viewport = CGSize(width: 1308, height: 848)

  private func layout(_ sizes: [CGSize], zoom: CGFloat, in viewport: CGSize? = nil) -> DeskLayout {
    DeskLayout(
      pages: sizes.map { (UUID(), $0) }, zoom: zoom, viewport: viewport ?? self.viewport)
  }

  @Test("Paper and margin are centred together in what the pages at the left leave")
  func centred() {
    let layout = layout([letter], zoom: 690.0 / 612)
    let frame = layout.sheets[0].frame
    #expect(frame.width == 690)
    #expect(frame.minX == viewport.width - frame.maxX - Measure.margin)
    #expect(layout.marginLeft(scrolled: 0) == frame.maxX)
    #expect(layout.size.width == viewport.width)
  }

  @Test("Where paper and margin don't fit beside each other, the paper has the room left of the margin for itself")
  func wide() {
    let layout = layout([letter], zoom: 3)
    #expect(layout.paperWidth == 1836 && layout.marginStands && layout.margin == 0)
    #expect(layout.viewport == CGSize(width: viewport.width - Measure.margin, height: viewport.height))
    // All of it can be scrolled into that room, and it ends where the margin begins.
    let most = layout.size.width - layout.viewport.width
    #expect(layout.size.width == 1836 && layout.sheets[0].frame.minX == 0)
    #expect(layout.marginLeft(scrolled: 0) == layout.viewport.width)
    #expect(layout.paperRight - most == layout.viewport.width)
    #expect(layout.paperMiddle(scrolled: 0) == (layout.viewport.width / 2).rounded())
    // Without the margin there is nothing that could stand there.
    let alone = DeskLayout(pages: [(UUID(), letter)], zoom: 3, viewport: viewport, margin: 0)
    #expect(!alone.marginStands && alone.viewport == viewport)
  }

  @Test("One page at a time has the window for itself, whatever its size")
  func paged() throws {
    let sizes = [letter, CGSize(width: 792, height: 612), letter]
    for zoom in [0.9, 3.0] {
      let layout = DeskLayout(
        pages: sizes.map { (UUID(), $0) }, usual: 612, zoom: zoom, viewport: viewport, isPaged: true, isFitted: zoom < 1
      )
      for index in sizes.indices {
        let frame = layout.sheets[index].frame
        let top = layout.top(of: index)
        let stop = try #require(layout.stop(at: top))
        #expect(stop.lowerBound == top && layout.pageRead(scrolled: top) == index)
        #expect(frame.minY >= top + DeskLayout.pagedHead && frame.maxY <= stop.upperBound - DeskLayout.pagedFoot + 0.5)
        // Nothing of another page can be seen.
        #expect(layout.pages(from: top, to: top + viewport.height) == index..<index + 1)
        #expect((stop.upperBound - top == viewport.height) == (zoom < 1))
        #expect(
          layout.held(-5_000, on: index) == top && layout.held(90_000, on: index) == stop.upperBound - viewport.height)
      }
    }
  }

  @Test("In a small window as much of the desk is seen beside the margin as beside the paper")
  func small() {
    let layout = layout([letter], zoom: 448.0 / 612, in: CGSize(width: 768, height: 548))
    #expect(layout.sheets[0].frame.minX == 12 && layout.paperTop == 24)
    #expect(layout.marginLeft(scrolled: 0) == 768 - Measure.margin - 12)
  }

  @Test("While the margin is closed the paper is in the middle, and may be as wide as the window")
  func closedMargin() {
    let wide = CGSize(width: 400, height: 848)
    let zoom = ZoomRule.width.zoom(widest: 612, page: letter, viewport: wide, margin: 0)
    for margin: CGFloat in [0, 296, 400] {
      let layout = DeskLayout(pages: [(UUID(), letter)], zoom: 1, viewport: viewport, margin: margin)
      let free: CGFloat = viewport.width - 612 - margin
      #expect(layout.sheets[0].frame.minX == (free / 2).rounded(.down))
      #expect(layout.marginLeft(scrolled: 0) == layout.paperRight)
    }
    let layout = DeskLayout(pages: [(UUID(), letter)], zoom: zoom, viewport: wide, margin: 0)
    #expect(layout.paperWidth == 400 - DeskLayout.leastDesk && layout.size.width == wide.width)
  }

  @Test("Nothing jumps at the size from which on the margin stands alone")
  func noJump() {
    let room = viewport.width - Measure.margin
    let before = layout([letter], zoom: (room - 0.5) / 612)
    let after = layout([letter], zoom: (room + 0.5) / 612)
    #expect(!before.marginStands && after.marginStands)
    #expect(abs(before.marginLeft(scrolled: 0) - after.marginLeft(scrolled: 0)) <= 1)
    #expect(abs(before.sheets[0].frame.minX - after.sheets[0].frame.minX) <= 1)
  }

  @Test("All pages touch the margin, however wide they are")
  func mixed() {
    let layout = layout([letter, CGSize(width: 792, height: 612), letter], zoom: 1)
    #expect(Set(layout.sheets.map(\.frame.maxX)) == [layout.paperRight])
    #expect(layout.paperWidth == 792)
  }

  @Test("Frames are made of whole pixels", arguments: [0.37, 1.127, 2.611, 7.9])
  func pixels(zoom: CGFloat) {
    for sheet in layout([letter, letter], zoom: zoom).sheets {
      for edge in [sheet.frame.minX, sheet.frame.minY, sheet.frame.width, sheet.frame.height] {
        #expect((edge * 2).rounded() == edge * 2)
      }
    }
  }

  @Test("A place on a page goes to the desk and back")
  func places() {
    let sheet = layout([letter, letter], zoom: 1.7).sheets[1]
    let point = CGPoint(x: 123.4, y: 567.8)
    let there = sheet.onDesk(point)
    let back = sheet.onPage(there)
    #expect(abs(back.x - point.x) < 0.001 && abs(back.y - point.y) < 0.001)
    // Pages are measured from their foot, and the desk from its top.
    #expect(sheet.onDesk(CGPoint(x: 0, y: 792)).y == sheet.frame.minY)
    let area = sheet.onDesk(CGRect(x: 10, y: 20, width: 30, height: 40))
    #expect(abs(area.maxY - sheet.onDesk(CGPoint(x: 10, y: 20)).y) < 0.001)
  }

  @Test("Looking for pages quickly finds the same ones as looking at all of them")
  func finding() {
    var sizes: [CGSize] = []
    for index in 0..<137 {
      sizes.append(CGSize(width: 612, height: 200 + CGFloat(index * 37 % 900)))
    }
    let layout = layout(sizes, zoom: 0.8)
    for top in stride(from: -500.0, to: layout.size.height + 500, by: 331) {
      let bottom = top + 700
      let slow = layout.sheets.indices.filter {
        layout.sheets[$0].frame.maxY > top && layout.sheets[$0].frame.minY < bottom
      }
      #expect(Array(layout.pages(from: top, to: bottom)) == slow)
      if let nearest = layout.nearestPage(to: top) {
        func away(_ frame: CGRect) -> CGFloat { max(frame.minY - top, top - frame.maxY, 0) }
        let least = layout.sheets.map { away($0.frame) }.min() ?? 0
        #expect(away(layout.sheets[nearest].frame) == least)
      }
    }
  }

  @Test("From the top to the end every page is the one that is read for a while", arguments: [0.1, 0.25, 0.6, 1.5, 4])
  func reading(zoom: CGFloat) {
    let layout = layout(Array(repeating: letter, count: 5), zoom: zoom)
    let end = layout.size.height - viewport.height
    #expect(layout.pageRead(scrolled: 0) == 0)
    guard end > 0 else { return }
    let read = stride(from: 0, through: end, by: end / 400).compactMap(layout.pageRead)
    #expect(read == read.sorted() && Set(read) == Set(0..<5))
    #expect(layout.pageRead(scrolled: end) == 4)
    // In the middle of a long document it is the page a little above the middle of the window.
    if zoom == 1.5 {
      let middle = layout.sheets[2].frame
      #expect(layout.pageRead(scrolled: middle.minY - viewport.height * 0.43) == 1)
      #expect(layout.pageRead(scrolled: middle.minY - viewport.height * 0.39) == 2)
    }
  }

  @Test("Sizes that go with the window")
  func rules() {
    func zoom(_ rule: ZoomRule, _ width: CGFloat) -> CGFloat {
      rule.zoom(widest: 612, page: letter, viewport: CGSize(width: width, height: 848))
    }
    #expect(abs(zoom(.comfortable, 1308) * 612 - 690) < 0.01)
    // In the smallest window the paper is as wide as there is room beside the margin.
    #expect(abs(zoom(.comfortable, 768) * 612 - 448) < 0.01)
    // What stands beside it makes it no smaller than half its size. Only a narrow window does.
    #expect(zoom(.comfortable, 500) == 0.5 && zoom(.width, 500) < 0.31)
    #expect(abs(zoom(.comfortable, 250) * 612 - 226) < 0.01)
    #expect(zoom(.width, 1308) > zoom(.comfortable, 1308))
    #expect(abs(zoom(.page, 1308) * 792 - 800) < 0.01)
    #expect(zoom(.fixed(50), 1308) == 8)
    #expect(zoom(.fixed(0.01), 1308) == 0.25)
  }

  @Test(
    "In a large window a page opens so large that all of it is seen, if that is larger and leaves the margin its room")
  func openingInALargeWindow() {
    func width(_ page: CGSize, _ viewport: CGSize, margin: CGFloat = 0, large: CGFloat? = 400) -> CGFloat {
      ZoomRule.comfortable.zoom(
        widest: page.width, page: page, viewport: viewport, margin: margin, largeMargin: large) * page.width
    }
    let large = CGSize(width: 2293, height: 1175)
    // As high as the window, with the desk over and under it, and the same whether or not the margin is open.
    #expect(abs(width(letter, large) / 612 * 792 - 1127) < 0.01)
    #expect(width(letter, large, margin: 400) == width(letter, large))
    // Never over one and a half times its size.
    #expect(abs(width(letter, CGSize(width: 3000, height: 2000)) - 612 * 1.5) < 0.01)
    // Where not all of it would be seen at 690, that is still the size.
    #expect(abs(width(letter, CGSize(width: 1538, height: 850)) - 690) < 0.01)
    // A wide page is as wide as there is room beside the margin.
    #expect(abs(width(CGSize(width: 1224, height: 792), CGSize(width: 1538, height: 1500)) - 1114) < 0.01)
    // In a usual window nothing is different.
    #expect(abs(width(letter, large, large: nil) - 690) < 0.01)
  }

  @Test(
    "The last look lies where the margin does, and stands at the right edge where there is no room beside the paper")
  func placeOfTheLook() {
    func place(
      _ right: CGFloat, _ margin: CGFloat, stands: Bool = false, scroll: CGFloat = -24, _ width: CGFloat,
      _ height: CGFloat
    ) -> LookPlace {
      LookPlace(
        paperRight: right, margin: margin, stands: stands, paperTop: 24, scroll: scroll, under: 154,
        in: CGSize(width: width, height: height))
    }
    let usual = place(983, 296, 1440, 900)
    #expect(usual.frame == CGRect(x: 983, y: 178, width: 340, height: 698) && usual.paperTop == 0)
    #expect(place(1700, 400, 2505, 1303).frame.width == 400)
    #expect(place(1300, 296, 1440, 900).frame.maxX == 1428)
    #expect(place(592, 296, 900, 600).frame.maxX == 888)
    #expect(place(983, 296, scroll: 300, 1440, 900).paperTop == -324)
    #expect(usual.above == nil)
    // From the bars to the foot, as the margin does then, with what lies on it as high as beside the paper.
    let standing = place(560, 296, stands: true, 900, 600)
    #expect(standing.frame == CGRect(x: 560, y: 154, width: 340, height: 446) && standing.above == 24)
    #expect(standing.paperTop == 0)
  }

  @Test(
    "The paper makes room for the last look, keeps its size, and ends where the look begins if it can't lie beside it")
  func roomForTheLook() {
    let pages = [(id: UUID(), size: letter)]
    func layout(_ viewport: CGFloat, margin: CGFloat, look: CGFloat) -> DeskLayout {
      DeskLayout(
        pages: pages, zoom: 0.73, viewport: CGSize(width: viewport, height: 846), margin: margin, look: look)
    }
    // Beside each other: the paper and the look are in the middle together, as with the margin.
    let wide = layout(1308, margin: 0, look: 340)
    #expect(wide.aside == 0 && !wide.marginStands && wide.paperRight + 340 <= 1308)
    #expect(wide.zoom == 0.73)
    // A narrow window: it stands at the right, and the paper has what is left, but the margin itself had room.
    let narrow = layout(768, margin: 296, look: 340)
    #expect(narrow.aside == 340 && !narrow.marginStands && narrow.viewport.width == 428)
    #expect(narrow.marginLeft(scrolled: 0) <= 428)
    // Without the look nothing changes.
    let before = layout(768, margin: 296, look: 0)
    #expect(before.aside == 0 && before.paperRight + 296 <= 768)
  }

  @Test("The gap a page left is between its neighbours")
  func gaps() {
    let layout = layout([letter, letter], zoom: 1)
    let (first, second) = (layout.sheets[0].frame, layout.sheets[1].frame)
    #expect(layout.gap(before: 0) == first.minY)
    #expect(layout.gap(before: 1) == (first.maxY + second.minY) / 2)
    #expect(layout.gap(before: 2) == second.maxY)
  }

  @Test(
    "Tiles cover every pixel of a page once",
    arguments: [(1380, 1786), (2449, 3169), (9792, 12672), (1, 1), (1025, 20000)])
  func tiles(width: Int, height: Int) {
    let grid = TileGrid(width: width, height: height)
    let whole = CGRect(x: 0, y: 0, width: width, height: height)
    let cells = grid.cells(in: whole)
    #expect(cells.count == grid.columns * grid.rows)
    let areas = cells.map(grid.area(of:))
    #expect(areas.reduce(0) { $0 + $1.width * $1.height } == CGFloat(width * height))
    #expect(areas.allSatisfy { whole.contains($0) && $0.width * $0.height <= 7_000_000 })
    for (index, area) in areas.enumerated() {
      #expect(!areas[(index + 1)...].contains { !$0.intersection(area).isEmpty })
    }
  }

  @Test("Only the tiles that can be seen are asked for")
  func someTiles() {
    let grid = TileGrid(width: 9792, height: 12672)
    let seen = CGRect(x: 3000, y: 5000, width: 2000, height: 1600)
    let cells = grid.cells(in: seen)
    #expect(cells.count < 12)
    #expect(cells.reduce(CGRect.null) { $0.union(grid.area(of: $1)) }.contains(seen))
    #expect(grid.cells(in: CGRect(x: -50, y: -50, width: 20, height: 20)).isEmpty)
    #expect(grid.cells(in: .zero).isEmpty)
  }

  @Test("Beyond its ends the zoom gives way less and less")
  func stretching() {
    #expect(Pinch.stretched(3) == 3)
    #expect(Pinch.stretched(10) > 8 && Pinch.stretched(1000) < 8 * 1.18)
    #expect(Pinch.stretched(0.1) < 0.25 && Pinch.stretched(0.0001) > 0.25 * 0.81)
  }
}
