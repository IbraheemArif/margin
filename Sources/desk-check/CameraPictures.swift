import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// Rows of pictures through the ways of the camera, one every 40 ms, to look at them: the way in to the first blank, a
/// way between two blanks, and the way back.
///
///     swift run -c release desk-check flight <folder>
///
/// Each way is a folder of pictures, and one sheet of all of them that can be read on a phone.
@MainActor
struct CameraPictures {
  let folder: URL
  private let snapshot: Snapshot
  private let step = 0.04

  init(folder: URL) throws {
    self.folder = folder
    snapshot = try Snapshot()
  }

  func draw() throws {
    // It moves, whatever this Mac is set to.
    ReduceMotion.said = false
    for size in [CGSize(width: 1_280, height: 800), CGSize(width: 900, height: 600)] { try draw(size) }
  }

  private func draw(_ size: CGSize) throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let file = try files.add(Papers.denseForm(3), named: "Application.pdf")
    let hand = Hand(engines: .dense(DenseForm(3)), size: size)
    defer { hand.close() }
    guard hand.open(file) else { return }
    let model = hand.model
    model.choose(.fill)
    hand.wait(60) { model.packet.pages.allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    hand.waitUntilSharp()
    hand.settle(0.6)
    let name = "\(Int(size.width))x\(Int(size.height))"
    try row("\(name) in", hand) { hand.press(.enter) }
    hand.type("Nora Ellis")
    // Further down the page, where the paper has room to move.
    for _ in 0..<5 { hand.press(.enter) }
    hand.waitUntilSharp()
    hand.settle(0.5)
    try row("\(name) between", hand) { hand.press(.enter) }
    hand.waitUntilSharp()
    hand.settle(0.5)
    try row("\(name) back", hand) { hand.press(.escape) }
  }

  /// The window before something begins, and then every 40 ms until the paper has come to rest and is sharp.
  private func row(_ name: String, _ hand: Hand, _ begin: () -> Void) throws {
    var pictures = [(0, try snapshot.picture(of: hand.window, scale: 2))]
    var taking: [Double] = []
    let start = Date()
    begin()
    var rested = 0
    for number in 1...40 where rested < 3 {
      RunLoop.main.run(until: start.addingTimeInterval(Double(number) * step))
      let began = Date()
      pictures.append((Int(began.timeIntervalSince(start) * 1_000), try snapshot.picture(of: hand.window, scale: 2)))
      taking.append(Date().timeIntervalSince(began) * 1_000)
      if !hand.desk.isMoving, hand.desk.isSharp { rested += 1 }
    }
    let frames = folder.appending(path: name)
    try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
    for (number, picture) in pictures.enumerated() {
      try Snapshot.write(picture.1, to: frames.appending(path: String(format: "%02d.png", number)))
    }
    try Snapshot.write(sheet(pictures), to: folder.appending(path: "\(name).png"))
    print(
      "\(name): \(pictures.count) pictures at \(pictures.map { "\($0.0)" }.joined(separator: " ")) ms, each took \(Int(taking.max() ?? 0)) ms at most"
    )
  }

  /// All of them beside and under each other, four in a row, each with its time.
  private func sheet(_ pictures: [(time: Int, picture: CGImage)]) throws -> CGImage {
    guard let first = pictures.first?.picture else { throw SnapshotError.noGraphics }
    let columns = 4
    let rows = (pictures.count + columns - 1) / columns
    let width = 400
    let height = width * first.height / first.width
    let (gap, label) = (0, 22)
    guard
      let context = CGContext(
        data: nil, width: columns * (width + gap), height: rows * (height + label), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw SnapshotError.noGraphics }
    context.setFillColor(CGColor(gray: 0.1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    context.interpolationQuality = .high
    for (number, entry) in pictures.enumerated() {
      let (column, row) = (number % columns, number / columns)
      let top = context.height - (row + 1) * (height + label)
      context.draw(entry.picture, in: CGRect(x: column * (width + gap), y: top, width: width, height: height))
      let words = NSAttributedString(
        string: "\(entry.time) ms",
        attributes: [
          .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white,
        ])
      context.textPosition = CGPoint(x: column * (width + gap) + 8, y: top + height + 6)
      CTLineDraw(CTLineCreateWithAttributedString(words), context)
    }
    guard let image = context.makeImage() else { throw SnapshotError.noGraphics }
    return image
  }
}
