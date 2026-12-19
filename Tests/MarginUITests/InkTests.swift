import CoreGraphics
import Foundation
import Testing

@testable import MarginUI

@Suite("Signature ink")
struct InkTests {
  /// Ninety places a second along a line.
  func draw(_ count: Int, pressure: Double? = nil, _ place: (Int) -> CGPoint) -> InkStroke {
    var pen = InkPen()
    for index in 0..<count { pen.add(place(index), time: Double(index) / 90, pressure: pressure) }
    return pen.finish()
  }

  /// The same numbers every time, between -1 and 1.
  func tremble(_ index: Int) -> Double { sin(Double(index * index) * 12.9898) * 0.9 }

  @Test("The line begins and ends where the finger did")
  func ends() throws {
    let stroke = draw(60) { CGPoint(x: 20 + Double($0) * 6, y: 100) }
    let first = try #require(stroke.points.first)
    let last = try #require(stroke.points.last)
    #expect(first.x == 20 && first.y == 100)
    #expect(abs(last.x - (20 + 59 * 6)) < 0.5 && abs(last.y - 100) < 0.5)
  }

  @Test("A slow tremble is taken out")
  func steady() {
    let raw = (0..<120).map { CGPoint(x: 50 + Double($0) * 0.8, y: 100 + tremble($0)) }
    let stroke = draw(raw.count) { raw[$0] }
    func roughness(_ values: [Double]) -> Double {
      let bends = zip(zip(values, values.dropFirst()), values.dropFirst(2)).map { abs($0.0 - 2 * $0.1 + $1) }
      return bends.reduce(0, +) / Double(bends.count)
    }
    #expect(roughness(stroke.points.map(\.y)) < roughness(raw.map { Double($0.y) }) * 0.12)
  }

  @Test("A quick loop keeps its size")
  func loops() {
    let stroke = draw(90) { index in
      let angle = Double(index) / 30 * 2 * .pi
      return CGPoint(x: 200 + 40 * cos(angle), y: 100 + 40 * sin(angle))
    }
    let radii = stroke.points.dropFirst(10).dropLast(4).map { hypot($0.x - 200, $0.y - 100) }
    #expect(radii.allSatisfy { $0 > 35 && $0 < 42 })
  }

  @Test("Quick ink is thinner than slow ink")
  func speed() {
    let slow = draw(60) { CGPoint(x: Double($0) * 0.7, y: 0) }
    let quick = draw(60) { CGPoint(x: Double($0) * 14, y: 0) }
    let middle = { (stroke: InkStroke) in stroke.points[stroke.points.count / 2].width }
    #expect(middle(slow) > middle(quick) * 1.8)
  }

  @Test("A pen that feels pressure decides the width itself")
  func pressure() {
    let light = draw(40, pressure: 0.1) { CGPoint(x: Double($0) * 5, y: 0) }
    let firm = draw(40, pressure: 0.9) { CGPoint(x: Double($0) * 5, y: 0) }
    #expect(firm.points[20].width > light.points[20].width * 1.5)
  }

  @Test("The width never jumps")
  func evenWidth() {
    let stroke = draw(80) { CGPoint(x: $0 < 40 ? Double($0) * 0.8 : 32 + Double($0 - 40) * 15, y: 0) }
    for (a, b) in zip(stroke.points, stroke.points.dropFirst(1)).dropLast(6) {
      #expect(abs(b.width - a.width) <= 0.18 * hypot(b.x - a.x, b.y - a.y) + 0.001)
    }
  }

  @Test("A tap is a dot")
  func dot() {
    let stroke = draw(4) { _ in CGPoint(x: 30, y: 40) }
    #expect(stroke.points.count == 1)
    let bounds = Ink.outline([stroke]).boundingBoxOfPath
    #expect(bounds.width > 3 && abs(bounds.midX - 30) < 0.01)
  }

  @Test("Nothing drawn is nothing")
  func nothing() {
    var pen = InkPen()
    #expect(pen.finish().points.isEmpty)
    #expect(pen.preview.points.isEmpty)
    #expect(Ink.outline([]).isEmpty)
    #expect(Ink.outline([InkStroke(points: [])]).isEmpty)
  }

  @Test("Two reports at the same moment do no harm")
  func sameTime() {
    var pen = InkPen()
    for x in [0.0, 10, 20, 30] { pen.add(CGPoint(x: x, y: 0), time: 1) }
    #expect(pen.finish().points.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.width.isFinite })
  }

  @Test("The line reaches the finger while it is drawn")
  func noDelay() throws {
    var pen = InkPen()
    for index in 0..<30 {
      let finger = CGPoint(x: Double(index) * 12, y: Double(index) * 3)
      pen.add(finger, time: Double(index) / 90)
      let end = try #require(pen.preview.points.last)
      #expect(hypot(end.x - finger.x, end.y - finger.y) < 0.5)
    }
  }

  @Test("The outline covers the line, also at sharp turns and where it crosses itself")
  func outline() {
    let corners = [CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 14), CGPoint(x: 12, y: 40), CGPoint(x: 100, y: -20)]
    let stroke = draw(91) { index in
      let leg = min(index / 30, 2)
      let t = Double(index - leg * 30) / 30
      let a = corners[leg]
      let b = corners[leg + 1]
      return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
    let path = Ink.outline([stroke])
    for point in Ink.smoothed(stroke.points).dropFirst(2).dropLast(2) {
      #expect(path.contains(point.location, using: .winding), "\(point)")
    }
  }

  @Test("Parts drawn one after another cover the same line as the whole")
  func parts() {
    let stroke = draw(60) { CGPoint(x: Double($0) * 6, y: 60 + 30 * sin(Double($0) / 6)) }
    let last = stroke.points.count - 1
    let parts = [(0, 24), (24, 48), (48, last)].map { Ink.part(of: stroke.points, from: $0.0, to: $0.1) }
    for point in stroke.points {
      #expect(parts.contains { $0.contains(point.location, using: .winding) })
    }
    #expect(Ink.part(of: stroke.points, from: 5, to: 500).isEmpty)
  }

  @Test("Evenly spaced points keep the ends and the shape")
  func evenSpacing() {
    let curve = (0...50).map { InkPoint(x: Double($0 * $0) * 0.05, y: 0, width: 2) }
    let even = Ink.even(curve, step: 2)
    #expect(even.first == curve.first && even.last == curve.last)
    let steps = zip(even, even.dropFirst()).map { $1.x - $0.x }
    #expect(steps.dropLast().allSatisfy { abs($0 - 2) < 0.001 })
  }

  @Test("The trackpad is as wide as the line, and round stays round")
  func trackpad() {
    let map = TrackpadMap(pad: CGSize(width: 640, height: 238), inset: 60)
    let device = CGSize(width: 400, height: 250)
    #expect(map.location(of: CGPoint(x: 0.5, y: 0.5), device: device) == CGPoint(x: 320, y: 119))
    #expect(map.location(of: CGPoint(x: 0, y: 0.5), device: device).x == 60)
    #expect(map.location(of: CGPoint(x: 1, y: 0.5), device: device).x == 580)
    // Up on the trackpad is up on the pad, where y grows downwards.
    #expect(map.location(of: CGPoint(x: 0.5, y: 1), device: device).y < 119)
    let across = map.location(of: CGPoint(x: 0.6, y: 0.5), device: device).x - 320
    let down = 119 - map.location(of: CGPoint(x: 0.5, y: 0.5 + 0.1 * 400 / 250), device: device).y
    #expect(abs(across - down) < 0.001)
    #expect(map.location(of: .zero, device: .zero) == CGPoint(x: 320, y: 119))
  }
}
