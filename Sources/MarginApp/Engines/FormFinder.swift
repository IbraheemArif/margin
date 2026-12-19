import CoreGraphics
import FormReading
import Foundation
import MarginCore
import MarginUI
import os

/// Finds the blanks of any document from what is printed on it.
struct FormFinder: FormReading {
  /// The last few pages, so that a click on one that was read already doesn't wait.
  private let last = OSAllocatedUnfairLock<[Known]>(initialState: [])

  private struct Known: Sendable {
    let file: SourceFile
    let index: Int
    let reading: FormReader.Reading
  }

  /// From here on it is shown to someone who wants to fill something in.
  private static let shown = 0.5
  /// From here on it also counts as something that is left to do.
  private static let counted = 0.8

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    do {
      guard let reading = try await reading(of: page, withScans: isAsked) else { return FormPage([]) }
      let found = reading.blanks.filter { $0.confidence >= Self.shown }
      return FormPage(found.map { blank(from: $0, on: page) }, isClearlyForm: reading.canBeFilledIn)
    } catch FormReadingError.isScan {
      return FormPage([], isLeftOut: true)
    } catch is FormReadingError {
      // Nothing can be said about it, and trying again wouldn't change that.
      return FormPage([])
    }
  }

  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? {
    // Whoever clicks on a place knows better than any rule that it is one.
    let near = (try? await reading(of: page, withScans: true))?.blanks
      .filter { $0.kind != .signature && $0.kind != .tick }
      .map { blank(from: $0, on: page) }
      .filter { $0.area.insetBy(dx: -2, dy: -3).contains(point) }
      .min { $0.area.width * $0.area.height < $1.area.width * $1.area.height }
    guard var near else { return try await OwnBlank.at(point, on: page) }
    near.id = "added " + near.id
    near.isOptional = true
    return near
  }

  /// Everything that was considered on a page. Nil for a page that is no page of a file.
  private func reading(of page: Page, withScans: Bool) async throws -> FormReader.Reading? {
    guard let (file, index) = page.source else { return nil }
    if let known = last.withLock({ $0.first { $0.file === file && $0.index == index } }) { return known.reading }
    let options = FormReader.Options(minimumConfidence: 0, readsScans: withScans)
    let reading = try await ReadingQueue.run { isCancelled in
      try file.withPage(index) { try FormReader.readHere($0, options: options, isCancelled: isCancelled) }
    }
    guard let reading else { return nil }
    last.withLock { $0 = Array(([Known(file: file, index: index, reading: reading)] + $0).prefix(8)) }
    return reading
  }

  private func blank(from found: Blank, on page: Page) -> FormBlank {
    let rect = found.rect
    let name = found.label ?? Self.name(of: found)
    var blank = FormBlank(
      // The same place has the same name each time, whatever else is found on the page.
      id: "\(found.kind.rawValue) \(Int(rect.midX.rounded())) \(Int(rect.midY.rounded()))",
      kind: FormBlank.Kind(rawValue: found.kind.rawValue) ?? .line, area: rect.applying(page.fromFile),
      cells: found.cells.map { $0.applying(page.fromFile) }, name: name, detail: Self.detail(for: found.purpose))
    // Nobody has to tick every box, so boxes don't count.
    blank.isOptional = found.kind == .tick || found.confidence < Self.counted
    if let line = found.baselines.last, found.kind == .line || found.kind == .block {
      let up = CGVector(dx: -sin(found.angle), dy: cos(found.angle))
      let isOnItsSide = Int((found.angle / (.pi / 2)).rounded()) % 2 != 0
      let height = isOnItsSide ? rect.width : rect.height
      let middle = CGPoint(x: (line.start.x + line.end.x) / 2, y: (line.start.y + line.end.y) / 2)
      let foot = height / 2 + (middle.x - rect.midX) * up.dx + (middle.y - rect.midY) * up.dy
      blank.writing = FormBlank.Writing(
        size: found.textSize, rows: max(found.baselines.count, 1), foot: max(foot, 0) + (found.isRuled ? 2.4 : 0))
    }
    return blank
  }

  private static func name(of blank: Blank) -> String {
    let words = Words.current.blanks
    return switch blank.kind {
    case .signature: words.signature
    case .tick: words.box
    case .line, .block, .comb: words.line
    }
  }

  private static func detail(for purpose: Blank.Purpose?) -> DetailKind? {
    switch purpose {
    case .name: .name
    case .phone: .phone
    case .email: .email
    case .address: .address
    case .city: .city
    case .postcode: .postcode
    case .dateOfBirth: .birthDate
    case .givenName, .familyName, .date, .signature, nil: nil
    }
  }
}
