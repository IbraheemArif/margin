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
/// Each way is a folder of pictures, and one sheet of all of them that can be read on a phone. After them come a long
/// answer whose caret is followed, a paper whose labels stand over its blanks, and a form of one's own if one is given.
@MainActor
struct CameraPictures {
  let folder: URL
  /// A form to go through with the app's own reader, such as one of a tax office.
  var paper: URL?
  private let snapshot: Snapshot
  private let step = 0.04

  init(folder: URL) throws {
    self.folder = folder
    snapshot = try Snapshot()
  }

  func draw() throws {
    // It moves, whatever this Mac is set to.
    ReduceMotion.said = false
    let sizes = [CGSize(width: 1_280, height: 800), CGSize(width: 900, height: 600)]
    for size in sizes { try draw(size) }
    try drawLongAnswer(sizes[1])
    for size in sizes { try drawLabelsOver(size) }
    if let paper { try drawPaper(paper, sizes[0]) }
  }

  private func name(_ size: CGSize) -> String { "\(Int(size.width))x\(Int(size.height))" }

  /// A long answer in a window where the end of the line is out of view: a picture after every few letters.
  private func drawLongAnswer(_ size: CGSize) throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let file = try files.add(Papers.denseForm(1), named: "Application.pdf")
    let hand = Hand(engines: .dense(DenseForm(1)), size: size)
    defer { hand.close() }
    guard hand.open(file) else { return }
    let model = hand.model
    model.choose(.fill)
    hand.wait(60) { model.packet.pages.allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    hand.waitUntilSharp()
    for _ in 0..<6 { hand.press(.enter) }
    hand.waitUntilSharp()
    hand.settle(0.6)
    var pictures = [("0 letters", try snapshot.picture(of: hand.window, scale: 2))]
    let answer = Array("14 Alder Lane, Apartment 3, by the harbour of Port Ellery")
    for (number, letter) in answer.enumerated() {
      hand.type(String(letter))
      guard number % 8 == 7 || number == answer.count - 1 else { continue }
      hand.settle(0.2)
      pictures.append(("\(number + 1) letters", try snapshot.picture(of: hand.window, scale: 2)))
    }
    hand.press(.home)
    hand.settle(0.3)
    pictures.append(("Home", try snapshot.picture(of: hand.window, scale: 2)))
    try Snapshot.write(sheet(pictures), to: folder.appending(path: "\(name(size)) long answer.png"))
    print("\(name(size)) long answer: \(pictures.count) pictures, at \(Int(hand.desk.place.zoom * 100))%")
  }

  /// A paper whose labels stand over its lines, far away and at two of its stops.
  private func drawLabelsOver(_ size: CGSize) throws {
    let files = try SampleFiles()
    defer { files.delete() }
    let file = try files.add(Papers.stackedForm(2), named: "Registration.pdf")
    let hand = Hand(engines: .known(StackedForm(2)), size: size)
    defer { hand.close() }
    guard hand.open(file) else { return }
    let model = hand.model
    model.choose(.fill)
    hand.wait(60) { model.packet.pages.allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    try walk(hand, "\(name(size)) labels over", stops: [1, 4])
  }

  /// A form that the app reads by itself: far away, and at some of its stops.
  private func drawPaper(_ file: URL, _ size: CGSize) throws {
    let hand = Hand(engines: .reading(), size: size)
    defer { hand.close() }
    guard hand.open(file) else { return print("\(file.lastPathComponent) didn't open") }
    let model = hand.model
    model.choose(.fill)
    hand.wait(120) { !model.blanks(on: model.packet.pages[0].id).isEmpty }
    hand.settle(3)
    try walk(hand, "\(name(size)) \(file.deletingPathExtension().lastPathComponent)", stops: [1, 2, 4, 6])
  }

  /// Goes through the blanks with Return, and takes a picture far away and at each of some stops, counted from 1.
  private func walk(_ hand: Hand, _ name: String, stops: [Int]) throws {
    hand.waitUntilSharp()
    hand.settle(0.6)
    let far = hand.desk.place.zoom
    var pictures = [("far, \(Int(far * 100))%", try snapshot.picture(of: hand.window, scale: 2))]
    for stop in 1...(stops.max() ?? 1) {
      hand.press(.enter)
      hand.wait { !hand.desk.isMoving }
      hand.waitUntilSharp()
      hand.settle(0.5)
      guard stops.contains(stop) else { continue }
      pictures.append(
        ("stop \(stop), \(Int(hand.desk.place.zoom * 100))%", try snapshot.picture(of: hand.window, scale: 2)))
    }
    for (number, picture) in pictures.enumerated() {
      try Snapshot.write(picture.1, to: folder.appending(path: "\(name) \(number).png"))
    }
    try Snapshot.write(sheet(pictures, columns: 2), to: folder.appending(path: "\(name).png"))
    let close = hand.desk.closeSize.map { "\(Int($0 * 100))%" } ?? "not close"
    print("\(name): from \(Int(far * 100))% to \(close)")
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
    let name = name(size)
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
    var pictures = [("0 ms", try snapshot.picture(of: hand.window, scale: 2))]
    var taking: [Double] = []
    let start = Date()
    begin()
    var rested = 0
    for number in 1...40 where rested < 3 {
      RunLoop.main.run(until: start.addingTimeInterval(Double(number) * step))
      let began = Date()
      pictures.append(
        ("\(Int(began.timeIntervalSince(start) * 1_000)) ms", try snapshot.picture(of: hand.window, scale: 2)))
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
      "\(name): \(pictures.count) pictures at \(pictures.map(\.0).joined(separator: ", ")),",
      "each took \(Int(taking.max() ?? 0)) ms at most, close at \(Int(hand.desk.place.zoom * 100))%")
  }

  /// All of them beside and under each other, each with what it shows.
  private func sheet(_ pictures: [(name: String, picture: CGImage)], columns: Int = 4) throws -> CGImage {
    guard let first = pictures.first?.picture else { throw SnapshotError.noGraphics }
    let rows = (pictures.count + columns - 1) / columns
    let width = 1_600 / columns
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
        string: entry.name,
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
