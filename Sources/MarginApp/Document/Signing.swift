import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Putting a name on a line.

extension DocumentModel {
  /// Signs a place, or asks for a signature first if there is none yet.
  public func sign(_ place: SignPlace) {
    guard let name = person.signatures.first.flatMap({ Signature($0) }) else {
      sheet = .signature(place)
      return
    }
    put(name, on: place)
  }

  /// The signature was drawn. It is kept, and goes where it was wanted.
  public func keepSignature(_ strokes: [InkStroke]) {
    guard let name = Signature(StoredSignature(strokes: strokes)) else { return }
    let place = signatureTarget
    sheet = nil
    person.add(strokes)
    if let place { put(name, on: place) }
  }

  public func useSignature(_ id: StoredSignature.ID) {
    person.prefer(id)
    let place = signatureTarget
    sheet = nil
    if let place { sign(place) }
  }

  private var signatureTarget: SignPlace? {
    if case .signature(let place) = sheet { place } else { nil }
  }

  private func put(_ name: Signature, on place: SignPlace) {
    var made: (mark: Mark, page: Page.ID)?
    switch place {
    case .blank(let place):
      guard let blank = blank(at: place) else { return }
      // It may rise above the space meant for it, as real ones do, and stands on the line.
      let mark = Mark.signature(
        name, on: CGPoint(x: blank.area.minX + 6, y: blank.area.minY),
        height: min(max(blank.area.height * 1.25, 24), 52),
        width: max(blank.area.width - 12, 24))
      made = (mark, place.page)
    case .point(let point, let page):
      made = (Mark.signature(name, on: point, height: 40, width: 180), page)
    }
    guard let made else { return }
    if change({ try $0.add(made.mark, to: made.page) }) {
      activeBlank = nil
      desk?.handChanged()
    }
  }
}

extension Signature {
  /// How far the line on the signature pad is from its top, in the pad's own points.
  static let padLine: CGFloat = 186

  /// The pad measures from its top, and pages from their foot.
  init?(_ stored: StoredSignature) {
    self.init(
      stored.strokes.map { stroke in
        stroke.points.map { Point(x: $0.x, y: -$0.y, width: $0.width) }
      }, baseline: -Self.padLine)
  }
}

extension DocumentModel {
  package var signatureCount: Int { person.signatures.count }
}
