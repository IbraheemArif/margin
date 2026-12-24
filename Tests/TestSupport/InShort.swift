import CoreGraphics
import Foundation
import MarginCore

// What the tests say about these values when one of them isn't as it should be. In full, a signature alone is thousands
// of points, and a comparison of two documents was once 240,000 letters long, in which nobody found the failure.
//
// Swift Testing has a protocol of its own for this, but doesn't ask it of what is in a list.

extension CGRect {
  fileprivate var inShort: String {
    func short(_ number: CGFloat) -> String { String(format: "%.4g", number) }
    return "\(short(width)) × \(short(height)) at \(short(minX)), \(short(minY))"
  }
}

extension UUID {
  fileprivate var inShort: String { String(uuidString.prefix(4)) }
}

extension Mark: CustomDebugStringConvertible {
  public var debugDescription: String {
    let name = Mirror(reflecting: kind).children.first?.label ?? "\(kind)"
    return "\(name) \(id.inShort), \(ink), \(width) wide, \(frame.inShort)"
      + (remark.map { ", “\($0.prefix(20))”" } ?? "")
  }
}

extension Page: CustomDebugStringConvertible {
  public var debugDescription: String {
    "page \(id.inShort), \(Int(size.width)) × \(Int(size.height)), \(turn), \(marks.count) marks"
  }
}

extension Packet: CustomDebugStringConvertible {
  public var debugDescription: String {
    "\(pages.count) pages, \(pagesInOrder.count - pages.count) left out, \(pages.reduce(0) { $0 + $1.marks.count }) marks"
  }
}

extension SavedWork: CustomDebugStringConvertible {
  public var debugDescription: String { "saved work of version \(version) on \(sources.map(\.name))" }
}

extension Stroke: CustomDebugStringConvertible {
  public var debugDescription: String { "stroke of \(points.count) points" }
}

extension Signature: CustomDebugStringConvertible {
  public var debugDescription: String { "signature of \(strokes.count) lines" }
}
