import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// Everything the website shows of the app, drawn by the app itself: the window at work in nine ways, the pages of the
/// scenes, the signs and two example files.
///
/// The documents aren't in the repository. They are public ones, and what is typed into them is made up.
@MainActor
struct SitePictures {
  /// The documents, by the names of their files.
  enum Paper: String, CaseIterable {
    case lease = "Lease - Alder Lane"
    case form = "W-9"
    case guide = "Tax guide 2026"
    case code = "Agriculture"

    /// What the window calls it. The guide says on its cover which year it is about.
    var title: String { self == .guide ? "Tax guide 2025" : rawValue }
  }

  enum Problem: Error {
    case missing(String), notThere(String), notMade(String), stillSays(String)
  }

  nonisolated static let window = CGSize(width: 1440, height: 900)
  /// Dates on the pages are of this day, so that the pictures look the same whenever they are made.
  nonisolated static let day = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2027, month: 1, day: 15)

  let documents: URL
  let folder: URL
  let names: [String]
  let files: SampleFiles
  let snapshot: Snapshot
  let web: WebPicture

  /// - Parameters:
  ///   - documents: Where the PDFs are, named as in `Paper`.
  ///   - folder: What the website serves as it is. `app` and `files` in it are written.
  ///   - names: Only what has one of these in its name. Everything if there are none.
  init(documents: URL, folder: URL, names: [String]) throws {
    self.documents = documents
    self.folder = folder
    self.names = names
    files = try SampleFiles()
    snapshot = try Snapshot()
    web = WebPicture(workplace: files.folder)
    for paper in Paper.allCases where !FileManager.default.fileExists(atPath: file(paper).path) {
      throw Problem.missing(paper.rawValue + ".pdf")
    }
    if let day = Self.day.date { TodaysDate.day = { day } }
  }

  func file(_ paper: Paper) -> URL { documents.appending(path: paper.rawValue + ".pdf") }

  /// A copy of it, named as the window should call it.
  func titled(_ paper: Paper) throws -> URL {
    let copy = try place(for: paper.title)
    try FileManager.default.copyItem(at: file(paper), to: copy)
    return copy
  }

  /// Where a file with this name can be written, whatever others are called.
  func place(for name: String) throws -> URL {
    let folder = files.folder.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appending(path: name + ".pdf")
  }

  func draw() throws {
    defer { files.delete() }
    try drawWindow()
    try drawScenes()
    try drawStatement()
  }

  func isWanted(_ name: String) -> Bool { names.isEmpty || names.contains(where: name.contains) }

  // MARK: Somebody at work

  /// The app on a store of its own, used by a made-up person who has told it her details and her signature.
  func sit(size: CGSize = SitePictures.window) -> Sitting {
    let sitting = Sitting(
      at: StorePlace(in: files.folder.appending(path: UUID().uuidString)), size: size, readsForms: true)
    sitting.app.person.set([
      .name: "Nora Ellis", .phone: "555-0104", .email: "nora.ellis@example.com",
      .address: "14 Alder Lane, Apartment 3", .city: "Port Ellery",
    ])
    sitting.app.person.add(Writing.quickSignature.strokes)
    return sitting
  }

  /// Opens a document and waits until its blanks are found, however busy this Mac is.
  func open(_ file: URL, isForm: Bool = true, in hand: Hand) throws {
    guard hand.open(file) else { throw Problem.missing(file.lastPathComponent) }
    guard isForm else { return hand.settle(0.5) }
    if hand.model.tool != .fill { hand.type("f") }
    guard hand.wait(30, until: { hand.blankCount > 0 }) else {
      throw Problem.notThere("blanks")
    }
    var count = -1
    while hand.blankCount != count {
      count = hand.blankCount
      hand.settle(2.5)
    }
  }

  /// The first page of the lease, filled in.
  func openLease(
    landlord: String = "Edith Whitlock, Whitlock & Daughter", tenant: String = "Nora Ellis",
    address: String = "14 Alder Lane, Port Ellery", project: String = "Alder Lane", in hand: Hand
  ) throws {
    try open(file(.lease), in: hand)
    hand.fill([
      (CGPoint(x: 343, y: 300), landlord), (CGPoint(x: 343, y: 339), tenant),
      (CGPoint(x: 349, y: 411), "Apartment 3"), (CGPoint(x: 339, y: 450), address),
      (CGPoint(x: 353, y: 490), project), (CGPoint(x: 359, y: 561), "01/01/2027"),
      (CGPoint(x: 357, y: 601), "12/31/2027"), (CGPoint(x: 349, y: 700), "One year"),
    ])
  }

  /// A copy of the lease with its first page filled in, as somebody gets it who is asked to read it.
  func filledLease() throws -> URL {
    let copy = try place(for: Paper.lease.title)
    let writer = sit()
    try openLease(in: writer.hand)
    try save(writer.hand, to: copy)
    writer.quit()
    return copy
  }

  /// The W-9 up to its address: a name, what she is, and her number. What isn't for her is waved away.
  func openForm(in hand: Hand) throws {
    try open(file(.form), in: hand)
    hand.fill([(CGPoint(x: 200, y: 125), "Nora Ellis"), (CGPoint(x: 430, y: 383), Self.number)])
    // *Individual*.
    hand.click(hand.onPage(0, 77, 184))
    hand.press(.escape)
    let optional = [CGPoint(x: 431, y: 195), CGPoint(x: 560, y: 193), CGPoint(x: 538, y: 233), CGPoint(x: 490, y: 431)]
    hand.waveAway { blank in optional.contains { blank.area.contains(CGPoint(x: $0.x, y: 792 - $0.y)) } }
  }

  /// The W-9 with everything in it but the signature, and the date if it isn't meant to have one yet.
  func openFormToSign(isDated: Bool = true, in hand: Hand) throws {
    try openForm(in: hand)
    let address = [
      (CGPoint(x: 200, y: 292), "14 Alder Lane, Apartment 3"), (CGPoint(x: 200, y: 316), "Port Ellery"),
    ]
    hand.fill(address + (isDated ? [(CGPoint(x: 490, y: 593), "January 15, 2027")] : []))
    // The signature and the date are still to come.
    hand.waveAway { $0.kind != .signature && $0.date == nil }
  }

  /// Puts the name on its line. The line has to be in view.
  func signForm(in hand: Hand) throws {
    if hand.model.tool != .sign { hand.type("s") }
    hand.click(hand.onPage(0, 190, 597))
    guard let name = Self.signature(in: hand)?.frame else { throw Problem.notThere("signature") }
    // There is little room between the lines, so she takes it by its corner. The dots lie just outside of it.
    let (foot, share, room) = (792 - name.minY, 20 / name.height, 4.5)
    if share < 0.95 {
      let (from, to) = (
        hand.onPage(0, name.maxX, foot - name.height),
        hand.onPage(0, name.minX + name.width * share, foot - name.height * share)
      )
      hand.drag(from: CGPoint(x: from.x + room, y: from.y - room), to: CGPoint(x: to.x + room, y: to.y - room))
      guard let now = Self.signature(in: hand)?.frame, now.height < 22 else { throw Problem.notMade("signature") }
    }
    hand.press(.escape)
    hand.settle(0.3)
  }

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

  static func signature(in hand: Hand) -> PlacedSignature? {
    for case .signature(let name) in hand.model.packet.pages[0].marks.map(\.kind) { return name }
    return nil
  }

  /// The made-up number that is blacked out.
  nonisolated static let number = "987654321"
}

extension Hand {
  fileprivate var blankCount: Int { model.packet.pages.reduce(0) { $0 + model.blanks(on: $1.id).count } }

  /// Goes into one blank of the first page after another and types. Places are measured from the top left of the page.
  func fill(_ answers: [(place: CGPoint, text: String)]) {
    for (place, text) in answers where !text.isEmpty {
      show(0, at: place.y, 420)
      click(onPage(0, place.x, place.y))
      type(text)
    }
    press(.escape)
    settle(0.3)
  }

  /// Scrolls until a height on a page is at that height in the window.
  func show(_ page: Int, at height: CGFloat, _ wanted: CGFloat) {
    scroll(onPage(page, 0, height).y - wanted)
    waitUntilSharp()
  }

  /// Does what the cross on the note of an empty blank does. More of them can still be found meanwhile.
  func waveAway(_ isMeant: (FormBlank) -> Bool) {
    func empty() -> [BlankPlace] {
      model.packet.pages.flatMap { page in
        model.blanks(on: page.id).filter { $0.kind != .tick && isMeant($0) }.map {
          BlankPlace(page: page.id, blank: $0.id)
        }
      }.filter { model.answer(in: $0) == nil }
    }
    var left = empty()
    while !left.isEmpty {
      left.forEach(model.ignore)
      settle(1.5)
      let now = empty()
      if now.count == left.count { break }
      left = now
    }
  }

  /// Types something else into a field that says one of these.
  func replace(_ words: [(old: String, new: String)]) throws {
    guard let (old, new) = words.first(where: { field(saying: $0.old) != nil }) else {
      throw SitePictures.Problem.notThere(words.map(\.old).joined(separator: ", "))
    }
    try goInto(field: old)
    command("a")
    type(new)
    settle(0.5)
    // Return would be the button of the panel.
    desk.takeKeyboard()
    settle(0.3)
  }

  /// Goes into a field by the words that stand in it. A click would wait in the Mac's own text view for a button that is
  /// let go of.
  func goInto(field words: String) throws {
    guard let field = field(saying: words) else { throw SitePictures.Problem.notThere(words) }
    window.makeFirstResponder(field)
    settle(0.3)
  }

  private func field(saying words: String) -> NSTextField? {
    func fields(in view: NSView) -> [NSTextField] {
      view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? fields(in: $0) }
    }
    return window.contentView.map(fields)?.first {
      $0.isEditable && ($0.stringValue == words || $0.placeholderString == words)
    }
  }
}
