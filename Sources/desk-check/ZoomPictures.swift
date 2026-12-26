import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// A row of pictures through a pinch, one every 40 ms: two fingers apart until the paper has grown into the margin, a
/// rest, together again, and a rest.
///
///     swift run -c release desk-check pinch <folder>
@MainActor
struct ZoomPictures {
  let folder: URL
  private let snapshot: Snapshot

  init(folder: URL) throws {
    self.folder = folder
    snapshot = try Snapshot()
  }

  func draw() throws {
    ReduceMotion.said = false
    let files = try SampleFiles()
    defer { files.delete() }
    let size = CGSize(width: 1_280, height: 800)
    // A long form and a short one, with the fingers in the middle and near the top.
    for (pages, name) in [(12, "form 300"), (1, "form 25")] {
      for (share, place) in [(0.5, "middle"), (0.14, "top")] {
        try draw(
          "\(name) \(place)", try files.add(Papers.denseForm(pages), named: "Form \(pages).pdf"),
          .dense(DenseForm(pages)), size, fingers: share, fills: true)
      }
    }
    try draw("scan", try files.add(ZoomPapers.scan(3), named: "Scan.pdf"), .samples(), size, fingers: 0.5, fills: false)
  }

  private func draw(
    _ name: String, _ file: URL, _ engines: Engines, _ size: CGSize, fingers: CGFloat, fills: Bool
  ) throws {
    let hand = Hand(engines: engines, size: size)
    defer { hand.close() }
    guard hand.open(file) else { return }
    if fills {
      hand.model.choose(.fill)
      hand.wait(60) { hand.model.packet.pages.allSatisfy { !hand.model.blanks(on: $0.id).isEmpty } }
    }
    // From the size of the paper to twice that, and back.
    hand.desk.setZoom(1)
    hand.scroll(200)
    hand.waitUntilSharp()
    hand.settle(0.6)
    let desk = hand.desk
    let place = CGPoint(
      x: desk.place.left + desk.place.paperMiddle - 60,
      y: hand.underBar + desk.scrollView.contentView.bounds.height * fingers)
    var pictures = [("0 ms", try snapshot.picture(of: hand.window, scale: 2))]
    let start = Date()
    var number = 0
    func step(_ event: () -> Void) throws {
      number += 1
      RunLoop.main.run(until: start.addingTimeInterval(Double(number) * 0.02))
      event()
      hand.window.contentView?.layoutSubtreeIfNeeded()
      guard number % 2 == 0 else { return }
      pictures.append(
        ("\(Int(Date().timeIntervalSince(start) * 1_000)) ms", try snapshot.picture(of: hand.window, scale: 2)))
    }
    for amount in [0.0293, -0.0285] as [CGFloat] {
      try step { hand.magnify(.began, at: place) }
      for _ in 0..<24 { try step { hand.magnify(.changed, by: amount, at: place) } }
      // The fingers rest on the trackpad, and are lifted a little later.
      for _ in 0..<12 { try step {} }
      try step { hand.magnify(.ended, at: place) }
      for _ in 0..<7 { try step {} }
    }
    let frames = folder.appending(path: name)
    try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
    for (number, picture) in pictures.enumerated() {
      try Snapshot.write(picture.1, to: frames.appending(path: String(format: "%02d.png", number)))
    }
    try Snapshot.write(sheet(pictures), to: folder.appending(path: "pinch on the \(name).png"))
    print("\(name): \(pictures.count) pictures, ending at \(Int(desk.place.zoom * 100))%")
  }

  /// All of them beside and under each other, each with its time.
  private func sheet(_ pictures: [(name: String, picture: CGImage)]) throws -> CGImage {
    guard let first = pictures.first?.picture else { throw SnapshotError.noGraphics }
    let columns = 4
    let rows = (pictures.count + columns - 1) / columns
    let width = 1_600 / columns
    let height = width * first.height / first.width
    let label = 22
    guard
      let context = CGContext(
        data: nil, width: columns * width, height: rows * (height + label), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw SnapshotError.noGraphics }
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    context.interpolationQuality = .high
    for (number, entry) in pictures.enumerated() {
      let (column, row) = (number % columns, number / columns)
      let top = context.height - (row + 1) * (height + label)
      context.draw(entry.picture, in: CGRect(x: column * width, y: top, width: width, height: height))
      let words = NSAttributedString(
        string: entry.name,
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ])
      context.textPosition = CGPoint(x: column * width + 8, y: top + height + 6)
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    guard let image = context.makeImage() else { throw SnapshotError.noGraphics }
    return image
  }
}
