import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

// Things that several tests need. All of them are made up.

/// Two strokes that go up, down and back, as names do.
let madeUpSignature: Signature = {
  let first = (0...40).map { step -> Signature.Point in
    let t = Double(step) / 40
    return Signature.Point(x: 100 * t, y: 20 + 18 * sin(t * 14), width: 1.5 + sin(t * 9))
  }
  let second = [Signature.Point(x: 10, y: 4, width: 2), Signature.Point(x: 90, y: 8, width: 1)]
  guard let signature = Signature([first, second], baseline: 8) else {
    fatalError("The made-up signature can't be drawn.")
  }
  return signature
}()

extension Packet {
  var firstPage: Page.ID { pages[0].id }
}
