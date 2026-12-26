import AppKit
import DeskKit
import MarginCore
import MarginUI

// Photographs the window at work, once for each tool that has a picture on the website.

extension SitePictures {
  func drawWindow() throws {
    let list = folder.appending(path: "app/window.json")
    // Those that aren't drawn this time stay as they are.
    var places = (try? JSONDecoder().decode(WindowPlaces.self, from: Data(contentsOf: list))) ?? WindowPlaces()
    for row in SiteShot.all where row.contains(where: { isWanted($0.id) }) {
      let sitting = sit()
      for shot in row {
        try shot.work(self, sitting.hand)
        try photograph(shot, sitting.hand, &places)
      }
      sitting.quit()
      try drawNarrow(row.filter { $0.narrow != nil })
    }
    if isWanted("bar") { try drawOtherBars() }
    let writer = JSONEncoder()
    writer.outputFormatting = [.prettyPrinted, .sortedKeys]
    try writer.encode(places).write(to: list)
  }

  /// Those that a phone sees in a narrow window, one after the other in it.
  private func drawNarrow(_ row: [SiteShot]) throws {
    guard !row.isEmpty else { return }
    let sitting = sit(size: CGSize(width: Measure.smallestWindow.width, height: 1000))
    for shot in row {
      try shot.narrow?(self, sitting.hand)
      try writePhone(pictureWhenStill(shot.id, sitting.hand), of: shot)
    }
    sitting.quit()
  }

  /// The toolbar with each tool that has no picture of its own.
  private func drawOtherBars() throws {
    let sitting = sit()
    let hand = sitting.hand
    try open(filledLease(), in: hand)
    hand.waveAway { _ in true }
    for tool in SiteShot.onlyBars {
      hand.model.pickUp(tool)
      try writeBar(pictureWhenStill(tool.rawValue, hand), of: .tool(tool), hand)
    }
    sitting.quit()
  }

  /// The window once everything is saved, sharp and at rest.
  func pictureWhenStill(_ name: String, _ hand: Hand) throws -> CGImage {
    hand.point(at: CGPoint(x: hand.window.frame.width - 8, y: hand.window.frame.height - 8))
    guard hand.wait(30, until: { hand.model.saver.standing == .kept }) else { throw Problem.notMade(name) }
    // Whatever still moves or fades.
    hand.waitUntilSharp()
    hand.settle(1)
    let picture = try snapshot.picture(of: hand.window, scale: UsualMac.pixels)
    return Snapshot.framed(picture, hand.window, scale: UsualMac.pixels, corner: 0)
  }

  private func photograph(_ shot: SiteShot, _ hand: Hand, _ places: inout WindowPlaces) throws {
    let picture = try pictureWhenStill(shot.id, hand)
    let app = folder.appending(path: "app")
    try web.write(picture, to: app.appending(path: shot.id + ".webp"), most: 250_000)
    try web.write(picture, to: app.appending(path: shot.id + "-1440.webp"), size: (1440, 900), most: 110_000)
    if shot.narrow == nil { try writePhone(picture, of: shot) }

    var buttons: [String: WindowPlaces.Place] = [:]
    for place in ToolbarPlace.all {
      guard let frame = hand.frame(of: place.name), frame.maxY < hand.underBar else {
        throw Problem.notThere(place.name)
      }
      buttons[place.siteName] = .init(frame)
      places.names[place.siteName] = place.name
    }
    places.tools = buttons
    let lit = hand.model.yoursIsOpen ? ToolbarPlace.yours : hand.model.litPlace
    if shot.id == lit.siteName { try writeBar(picture, of: lit, hand) }
    places.bar = .init(Self.barArea(in: hand))
    places.states[shot.id] = .init(
      inHand: lit.siteName, phone: shot.narrow == nil ? .init(shot.phone) : nil, tools: buttons)
    if shot.id == SiteShot.sign.id, let name = Self.signature(in: hand) {
      let (corner, end) = (
        hand.onPage(0, name.frame.minX, 792 - name.frame.maxY), hand.onPage(0, name.frame.maxX, 792 - name.frame.minY)
      )
      let area = CGRect(x: corner.x, y: corner.y, width: end.x - corner.x, height: end.y - corner.y)
      (places.signature, places.phoneSignature) = (.init(area), .init(area, in: shot.phone))
      try write(name, as: area.size)
    }
    print(shot.id)
  }

  /// The row of the toolbar and the row under it, from one side of the window to the other.
  private static func barArea(in hand: Hand) -> CGRect {
    CGRect(x: 0, y: Measure.bar, width: window.width, height: hand.underBar - Measure.bar)
  }

  private func writeBar(_ picture: CGImage, of place: ToolbarPlace, _ hand: Hand) throws {
    let area = Self.barArea(in: hand).applying(CGAffineTransform(scaleX: 2, y: 2))
    guard let part = picture.cropping(to: area) else { throw Problem.notMade(place.name) }
    try web.write(part, to: folder.appending(path: "app/bar-\(place.siteName).webp"), quality: 86)
  }

  private func writePhone(_ picture: CGImage, of shot: SiteShot) throws {
    let area = shot.phone.applying(CGAffineTransform(scaleX: 2, y: 2)).integral
    guard let part = picture.cropping(to: area) else { throw Problem.notMade(shot.id) }
    let file = folder.appending(path: "app").appending(path: shot.id + "-phone.webp")
    try web.write(part, to: file, size: (1080, 1350), most: 130_000)
  }

  /// The strokes of the name in the order they were written, each as one line down its middle, in the box that the name
  /// has in the window.
  private func write(_ name: PlacedSignature, as size: CGSize) throws {
    let scale = size.width / name.signature.size.width
    func number(_ value: CGFloat) -> String { IconArt.number(value) }
    let strokes = name.signature.strokes.map { stroke in
      let places = stroke.map { "\(number($0.x * scale)) \(number(size.height - $0.y * scale))" }
      let width = stroke.map(\.width).reduce(0, +) / CGFloat(stroke.count) * scale
      // A dot is a line without a length, which has round ends all the same.
      let line = places.count > 1 ? places.dropFirst().joined(separator: " ") : "\(places[0])"
      return "<path stroke-width=\"\(number(width))\" d=\"M\(places[0])L\(line)\"/>"
    }
    let ink = Palette.pen
    let colour = String(format: "#%02x%02x%02x", Int(ink.red * 255), Int(ink.green * 255), Int(ink.blue * 255))
    let svg =
      "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(number(size.width)) \(number(size.height))\" "
      + "fill=\"none\" stroke=\"\(colour)\" stroke-linecap=\"round\" stroke-linejoin=\"round\">"
      + "\(strokes.joined())</svg>\n"
    let place = folder.appending(path: "app/scenes")
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    try Data(svg.utf8).write(to: place.appending(path: "signature.svg"))
  }
}
