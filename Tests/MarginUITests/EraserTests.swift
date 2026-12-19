import CoreGraphics
import Testing

@testable import MarginUI

@Suite struct EraserTests {
  private func line(_ xs: [Double], y: Double = 50) -> InkStroke {
    InkStroke(points: xs.map { InkPoint(x: $0, y: y, width: 2) })
  }

  @Test("Going across a line cuts it there, also between two points that lie far apart")
  func cuts() throws {
    let left = Eraser(radius: 5).rub([line([0, 200])], from: CGPoint(x: 100, y: 0), to: CGPoint(x: 100, y: 100))
    try #require(left.count == 2)
    let (end, start) = (try #require(left[0].points.last), try #require(left[1].points.first))
    #expect(abs(end.x - 94) <= 1.5 && abs(start.x - 106) <= 1.5)
    #expect(left[0].points.first?.x == 0 && left[1].points.last?.x == 200)
  }

  @Test("What it doesn't touch stays exactly as it was")
  func leavesTheRest() {
    let strokes = [line([0, 10, 20]), line([0, 10, 20], y: 80)]
    #expect(Eraser().rub(strokes, from: CGPoint(x: 300, y: 50), to: CGPoint(x: 300, y: 60)) == strokes)
    let left = Eraser().rub(strokes, from: CGPoint(x: -5, y: 50), to: CGPoint(x: 30, y: 50))
    #expect(left == [strokes[1]], "the whole line, and no crumbs")
  }

  @Test("A dot goes with one press, and nothing is no reason to fail")
  func dots() {
    let dot = InkStroke(points: [InkPoint(x: 10, y: 10, width: 4)])
    #expect(Eraser().rub([dot], from: CGPoint(x: 12, y: 10), to: CGPoint(x: 12, y: 10)).isEmpty)
    #expect(Eraser().rub([dot], from: CGPoint(x: 60, y: 10), to: CGPoint(x: 60, y: 10)) == [dot])
    #expect(Eraser().rub([], from: .zero, to: .zero).isEmpty)
    #expect(Eraser().rub([InkStroke(points: [])], from: .zero, to: .zero).allSatisfy { $0.points.isEmpty })
  }
}
