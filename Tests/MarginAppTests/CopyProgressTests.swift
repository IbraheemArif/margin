import CoreGraphics
import Foundation
import MarginUI
import Testing

@testable import MarginApp
@testable import MarginCore

/// The last look says how far this copy is. One that was called off finishes the page it is at, and says so when the next
/// one has begun.
@MainActor
@Suite("How far a copy is", .serialized)
struct CopyProgressTests {
  /// Lines enough that each page takes a good part of a second to copy.
  private static func plans(_ pages: Int) throws -> Data {
    let points: [CGPoint] = (0..<600_000).map { index in
      let (x, y) = (index &* 7_919 % 612, index &* 104_729 % 792)
      return CGPoint(x: x, y: y)
    }
    let page: (CGContext) -> Void = { context in
      context.setLineWidth(0.1)
      for start in stride(from: 0, to: points.count, by: 1_000) {
        context.addLines(between: Array(points[start..<start + 1_000]))
        context.strokePath()
      }
    }
    return try CoverDesk.drawn(Array(repeating: page, count: pages))
  }

  @Test("A copy that is begun after one was called off never says how far the other was")
  func calledOff() async throws {
    let desk = try CoverDesk(Self.plans(8), name: "Plans")
    let model = desk.model
    model.send(aim: .save)
    let first = try #require(model.copyBegun)
    // What it says at its fifth page. Nobody waits for that here: with all the other tests beside it, the whole copy can
    // be made between one look and the next.
    let late = LookProgress(.making, page: 5, of: 8, part: 0.6)
    model.show(late, of: first)
    #expect(model.lookProgress == late)
    model.closeSheet()
    #expect(model.lookProgress == nil)
    model.send(aim: .save, only: [desk.page(0).id, desk.page(1).id])
    // What it still has to say comes now, or while the next one is under way.
    model.show(late, of: first)
    var said: [Int] = []
    try await desk.until("the second") {
      if let progress = model.lookProgress, said.last != progress.count { said.append(progress.count) }
      return model.sheet != .lastLook(.working)
    }
    #expect(said.allSatisfy { $0 == 2 }, "\(said)")
    #expect(model.copyToSend?.pages.count == 2)
    await desk.close()
  }

  @Test("It only goes forward")
  func onlyForward() async throws {
    let desk = try CoverDesk(Self.plans(2), name: "Plans")
    let model = desk.model
    model.send(aim: .save)
    let copy = try #require(model.copyBegun)
    func said(_ part: Double) -> Double? {
      model.show(LookProgress(.making, page: 1, of: 2, part: part), of: copy)
      return model.lookProgress?.part
    }
    #expect(said(0.3) == 0.3 && said(0.2) == 0.3 && said(0.5) == 0.5)
    model.closeSheet()
    #expect(said(0.9) == nil, "nothing is being made")
    await desk.close()
  }
}
