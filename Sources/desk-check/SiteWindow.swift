import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

// The window at work, once for each tool that answers on the website.

/// One picture of the window, and what of it a phone shows.
struct SiteShot {
  /// The name of its files, and of the tool.
  let id: String
  /// The part for a phone, in points of the window. It is a quarter higher than wide, and chosen so that lines end in it
  /// where they can.
  let phone: CGRect
  /// A narrow window of its own for the phone, where what belongs together lies too far apart in the large one.
  let narrow: (@MainActor (SitePictures, Hand) throws -> Void)?
  let work: @MainActor (SitePictures, Hand) throws -> Void

  init(
    _ id: String, phone x: CGFloat, _ y: CGFloat, width: CGFloat,
    narrow: (@MainActor (SitePictures, Hand) throws -> Void)? = nil,
    _ work: @escaping @MainActor (SitePictures, Hand) throws -> Void
  ) {
    (self.id, self.narrow, self.work) = (id, narrow, work)
    phone = CGRect(x: x, y: y, width: width, height: width * 1.25)
  }

  static let highlight = SiteShot("highlight", phone: 672, 108, width: 632) { try $0.highlight($1) }
  /// The blank is at the left of the form, and what the margin says about it at the right.
  static let fill = SiteShot("fill", phone: 231, 112, width: 664, narrow: { try $0.fillInNarrow($1) }) {
    try $0.fillIn($1)
  }
  /// The same twice, so that the website can write the name on the line.
  static let beforeSigning = SiteShot("sign-before", phone: 200, 214, width: 548) { try $0.getReadyToSign($1) }
  static let sign = SiteShot("sign", phone: 200, 214, width: 548) { try $0.sign($1) }
  static let yours = SiteShot("yours", phone: 132, 158, width: 580) { try $0.yours($1) }
  static let edit = SiteShot("edit", phone: 323, 112, width: 630) { try $0.edit($1) }
  static let findPrivate = SiteShot("private", phone: 362, 200, width: 540) { try $0.findPrivate($1) }
  static let pick = SiteShot("pick", phone: 24, 155, width: 596) { try $0.pick($1) }
  static let numbers = SiteShot("numbers", phone: 250, 165, width: 578) { try $0.numbers($1) }
  static let watermark = SiteShot("watermark", phone: 357, 180, width: 548) { try $0.watermark($1) }

  /// Each row is one sitting, and what comes later in it goes on from what was there.
  static let all = [
    [highlight], [fill], [beforeSigning, sign], [yours], [edit], [findPrivate], [pick], [numbers], [watermark],
  ]
}

extension ToolbarPlace {
  /// What the website calls it.
  var siteName: String {
    switch self {
    case .tool(.editText): "edit"
    case .tool(.whiteOut): "whiteout"
    case .tool(.blackOut): "blackout"
    case .tool(.findPrivate): "private"
    case .tool(let tool): tool.rawValue
    case .yours: "yours"
    case .pickPages: "pick"
    case .numbers: "numbers"
    case .watermark: "watermark"
    case .further: "further"
    }
  }
}

/// `window.json`: where the buttons of the toolbar are in the pictures, in percent of them.
private struct WindowPlaces: Codable {
  struct Place: Codable {
    var x, y, w, h: Double

    init(_ area: CGRect, in whole: CGRect = CGRect(origin: .zero, size: SitePictures.window)) {
      func share(_ part: CGFloat, of whole: CGFloat) -> Double { (part / whole * 10_000).rounded() / 100 }
      (x, w) = (share(area.minX - whole.minX, of: whole.width), share(area.width, of: whole.width))
      (y, h) = (share(area.minY - whole.minY, of: whole.height), share(area.height, of: whole.height))
    }
  }

  struct State: Codable {
    /// The button that is lit.
    var inHand: String
    /// What a phone shows of the picture. Nil if that is a window of its own.
    var phone: Place?
    var tools: [String: Place]
  }

  var width = Int(SitePictures.window.width)
  var height = Int(SitePictures.window.height)
  /// What is written on each button.
  var names: [String: String] = [:]
  /// They are in the same place whatever is in hand. This is where.
  var tools: [String: Place] = [:]
  var states: [String: State] = [:]
  /// Around the name that was signed, in the picture *sign* and in the one for a phone.
  var signature: Place?
  var phoneSignature: Place?

  enum CodingKeys: String, CodingKey {
    case width, height, names, tools, states, signature
    case phoneSignature = "signature-phone"
  }
}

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
      for shot in row {
        guard let narrow = shot.narrow else { continue }
        let sitting = sit(size: CGSize(width: Measure.smallestWindow.width, height: 960))
        try narrow(self, sitting.hand)
        try writePhone(pictureWhenStill(shot, sitting.hand), of: shot)
        sitting.quit()
      }
    }
    let writer = JSONEncoder()
    writer.outputFormatting = [.prettyPrinted, .sortedKeys]
    try writer.encode(places).write(to: list)
  }

  /// The window once everything is saved, sharp and at rest.
  private func pictureWhenStill(_ shot: SiteShot, _ hand: Hand) throws -> CGImage {
    hand.point(at: CGPoint(x: hand.window.frame.width - 8, y: hand.window.frame.height - 8))
    guard hand.wait(30, until: { hand.model.saver.standing == .kept }) else { throw Problem.notMade(shot.id) }
    // Whatever still moves or fades.
    hand.waitUntilSharp()
    hand.settle(1)
    return Snapshot.framed(try snapshot.picture(of: hand.window), hand.window, corner: 0)
  }

  private func photograph(_ shot: SiteShot, _ hand: Hand, _ places: inout WindowPlaces) throws {
    let picture = try pictureWhenStill(shot, hand)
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

  // MARK: The nine, and the form before it is signed

  fileprivate func highlight(_ hand: Hand) throws {
    try openLease(in: hand)
    hand.waveAway { _ in true }
    hand.desk.setZoom(1.4)
    hand.show(0, at: 792, 829)
    hand.type("d")
    hand.drag(Writing.roughCircle(in: CGRect(x: 363, y: 591, width: 78, height: 26)).map { hand.onPage(0, $0.x, $0.y) })
    hand.press(.escape)
    hand.type("h")
    // *one time period each*, and the line for that is empty.
    hand.drag(from: hand.onPage(0, 350, 670), to: hand.onPage(0, 445, 670))
    hand.type("n")
    hand.click(hand.onPage(0, 400, 670))
    hand.settle(0.4)
    hand.type("How long is one period? Ask Edith.")
    hand.press(.escape)
    hand.settle(0.3)
    hand.press(.escape)
    hand.type("h")
    // That notes stay on this Mac is said once, and goes by itself.
    hand.settle(9)
  }

  fileprivate func fillIn(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.desk.setZoom(1.5)
    hand.show(0, at: 36, 176)
    hand.model.goThrough()
    hand.settle(1)
    hand.show(0, at: 36, 176)
  }

  fileprivate func fillInNarrow(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.desk.setZoom(1.7)
    hand.model.goThrough()
    hand.settle(1)
    hand.scroll(0, across: -2000)
    hand.show(0, at: 292, 520)
  }

  fileprivate func getReadyToSign(_ hand: Hand) throws {
    try openFormToSign(in: hand)
    hand.desk.setZoom(1.6)
    hand.show(0, at: 588, 612)
    hand.type("s")
  }

  fileprivate func sign(_ hand: Hand) throws {
    try signForm(in: hand)
    hand.type("s")
  }

  fileprivate func yours(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.press("Yours")
    hand.settle(0.6)
    hand.show(0, at: 0, hand.underBar + 24)
    hand.click(hand.onPage(0, 200, 292))
    hand.settle(1)
  }

  fileprivate func edit(_ hand: Hand) throws {
    try openLease(in: hand)
    hand.waveAway { _ in true }
    hand.desk.setZoom(1.34)
    hand.show(0, at: 0, hand.underBar + 24)
    hand.type("e")
    hand.click(hand.onPage(0, 300, 110))
    hand.command("a")
    hand.type("Lease for 14 Alder Lane, Apartment 3")
    // What is new stands out: the address, back to its first word.
    for _ in 0..<5 { hand.press(.left, flags: [.option, .shift]) }
  }

  /// A copy of the first page, as somebody else would get it: what was typed there is printed now.
  fileprivate func findPrivate(_ hand: Hand) throws {
    let page = files.folder.appending(path: Paper.lease.rawValue + ".pdf")
    let writer = sit()
    try openLease(
      landlord: "Edith Whitlock", tenant: "Nora Ellis, 555-0104, nora.ellis@example.com",
      address: "14 Alder Lane, Apartment 3, Port Ellery", in: writer.hand)
    writer.hand.model.delete(pages: writer.hand.model.packet.pages.dropFirst().map(\.id))
    try save(writer.hand, to: page)
    writer.quit()

    try open(page, in: hand)
    hand.waveAway { _ in true }
    hand.press("Find private")
    guard hand.wait(30, until: { hand.frame(of: "Cancel") != nil }) else { throw Problem.notThere("Cancel") }
    hand.settle(1)
    // The number of the form and the address of the office aren't private, so she leaves them.
    hand.click(hand.onPage(0, 516, 40))
    hand.click(hand.onPage(0, 220, 171))
    hand.settle(0.5)
  }

  fileprivate func pick(_ hand: Hand) throws {
    try openGuide(in: hand)
    hand.press("Pick pages")
    hand.settle(1.5)
    try hand.goInto(field: "1-3, 7-9")
    hand.type("1-3, 7-9")
    hand.press(.enter)
    hand.settle(1)
  }

  fileprivate func numbers(_ hand: Hand) throws {
    try openGuide(in: hand)
    var choices = LabelChoices(.numbers)
    choices.choose(.pageOfAll)
    // As high as what is printed at the foot of these pages.
    choices.distance = 28
    Settled.setLabels(choices)
    hand.press("Numbers")
    hand.settle(1)
    hand.desk.setZoom(1.4)
    // The foot of one page and the beginning of the next.
    hand.show(2, at: 792, 590)
  }

  fileprivate func watermark(_ hand: Hand) throws {
    try openLease(in: hand)
    hand.waveAway { _ in true }
    var choices = LabelChoices(.watermark)
    choices.words = "DEMO"
    Settled.setLabels(choices)
    hand.press("Watermark")
    hand.settle(1)
    hand.choose("Fit the Page")
    hand.settle(0.5)
  }

  /// The tax guide, with a line marked far down in it, where no picture shows it: there is something to save.
  private func openGuide(in hand: Hand) throws {
    try open(titled(.guide), isForm: false, in: hand)
    hand.show(60, at: 300, 400)
    hand.wait { !hand.desk.wordsAreMissing }
    hand.type("h")
    hand.drag(from: hand.onPage(60, 60, 300), to: hand.onPage(60, 150, 300))
    hand.press(.escape)
    hand.press(.escape)
    hand.show(0, at: 0, hand.underBar + 24)
  }
}

extension SitePictures {
  /// Takes the last look, and saves the copy.
  func save(_ hand: Hand, to file: URL) throws {
    hand.command("s")
    guard hand.wait(60, until: { hand.model.copyToSend != nil }) else { throw Problem.notMade(file.lastPathComponent) }
    hand.model.save(to: file)
    guard hand.wait(20, until: { FileManager.default.fileExists(atPath: file.path) && hand.model.sheet == nil }) else {
      throw Problem.notMade(file.lastPathComponent)
    }
    hand.settle(0.3)
  }
}
