import MarginUI
import SwiftUI

extension Gallery {
  /// The five drawings, as whole windows.
  func drawWindows(_ stages: Stages) throws {
    let size = Measure.openingWindow
    try picture("window-form", size: size) { stages.form }
    try picture("window-lease", size: size) { stages.lease }
    try picture("window-look", size: size) { stages.look }
    try picture("window-empty", size: size) { stages.empty }
    try picture("window-sign", size: size) { stages.sign }
  }
}

extension Gallery {
  /// The windows at their limits: small, crowded, and with the Mac set for someone who sees or moves differently.
  func drawLimits(_ stages: Stages) throws {
    let size = Measure.openingWindow
    let small = Measure.smallestWindow

    try picture("smallest-form", size: small) { stages.smallest }
    try picture("smallest-empty", size: small) { Stage(size: small, empty: stages.emptyWindow(stages.recents)) }
    try picture("smallest-look", size: small) {
      var stage = stages.smallest
      stage.look = .ready(Stages.rows)
      return stage
    }
    try picture("long-names", size: size) { stages.longNames }
    try picture("forty-notes", size: size) { stages.fortyNotes }
    try picture("empty-first-time", size: size) { Stage(empty: stages.emptyWindow([])) }
    try picture("empty-drop", size: size) { Stage(empty: stages.emptyWindow(stages.recents, isTarget: true)) }
    try picture("empty-long-names", size: size) { Stage(empty: stages.emptyWindow(stages.longRecents)) }

    let contrast = Theme(increasesContrast: true, reducesTransparency: true)
    try picture("contrast-lease", size: size) { stages.lease.environment(\.themeOverride, contrast) }
    try picture("contrast-form", size: size) { stages.form.environment(\.themeOverride, contrast) }
    try picture("contrast-look", size: size) { stages.look.environment(\.themeOverride, contrast) }

    try picture("larger-text-form", size: size) { stages.form.dynamicTypeSize(.accessibility1) }
    try picture("larger-text-look", size: size) { stages.look.dynamicTypeSize(.accessibility1) }
    try picture("larger-text-empty", size: size) { stages.empty.dynamicTypeSize(.accessibility1) }

    try picture("light-mode-lease", size: size, appearance: .aqua) { stages.messageShown }
  }
}

/// The states of the window that the drawings show.
@MainActor
struct Stages {
  let formPage: PaperPage.Content
  let leaseFirst: PaperPage.Content
  let leaseSecond: PaperPage.Content
  let leaseSigned: PaperPage.Content
  let formThumb: Image
  let leaseThumb: Image
  let leaseRecent: Image
  let secondThumb: Image
  let signedThumb: Image
  let notesPage: Image
  let statement: Image
  let invoice: Image
  let photo: Image
  let name: [InkStroke]

  static let zoom: CGFloat = 690.0 / 612

  init(art: Art, snapshot: Snapshot) throws {
    let marks =
      "M190 376C214 366 296 364 324 375 350 388 318 402 254 403 196 404 162 394 176 381 184 374 206 370 226 369"
      + "M434 409 341 392M341 392 350.8 399.7M341 392 353 388.7"
    guard let marks = PathData.path(marks) else { throw SnapshotError.noPicture("marks") }
    formPage = .form(try art.picture("form"))
    leaseFirst = .lease(try art.picture("lease-1"), marks: marks, keys: art.keys)
    leaseSecond = .picture(try art.picture("lease-2"))
    leaseSigned = .signed(try art.picture("lease-2"), name: art.name)
    func thumb(_ content: PaperPage.Content, width: CGFloat = Measure.thumb) throws -> Image {
      let large = try snapshot.image(of: PaperPage(content: content, zoom: 2), size: CGSize(width: 1224, height: 1584))
      return Snapshot.picture(try Snapshot.reduced(large, width: Int(width * 2)))
    }
    formThumb = try thumb(formPage)
    leaseThumb = try thumb(leaseFirst)
    leaseRecent = try thumb(leaseFirst, width: 300)
    secondThumb = try thumb(leaseSecond)
    signedThumb = try thumb(leaseSigned)
    notesPage = try art.picture("lease-3", width: 100)
    statement = try art.picture("statement", width: 448)
    invoice = try art.picture("invoice", width: 376)
    photo = try art.picture("score-photo", width: 156)
    name = art.nameStrokes()
  }

  var form: Stage {
    let words = Words.current.margin
    return Stage(
      document: BarDocument(name: "New patient"),
      pages: [PageItem(id: "1", number: 1, image: formThumb)],
      papers: [formPage], paperTop: 120,
      head: MarginHead(title: words.leftToFill(5), detail: words.nextHint),
      notes: [
        note("city", .suggestion("Port Ellery"), "City", y: 207),
        note("postcode", .suggestion("PE4 7LN"), "Postcode", y: 209),
        note("animal", .waiting, "Animal’s name", y: 265),
        note("birth", .waiting, "Date of birth", y: 267),
        note("kind", .waiting, "Cat or dog", y: 267),
      ],
      active: "city", tool: .fill)
  }

  var lease: Stage {
    let words = Words.current.margin
    return Stage(
      document: BarDocument(name: "Rental agreement"),
      pages: [
        PageItem(id: "1", number: 1, image: leaseThumb), PageItem(id: "2", number: 2, image: secondThumb),
      ],
      papers: [leaseFirst, leaseSecond], paperTop: -222,
      head: MarginHead(title: words.leftToFill(1), detail: words.held(2, 1) ?? ""),
      notes: held + [note("sign", .waiting, "Your signature", y: 808 + 612, place: "page 2")],
      tool: .draw, options: ToolOptions(draw: DrawOptions(shape: .circle)))
  }

  var look: Stage {
    var stage = lease
    stage.pages[1].image = signedThumb
    stage.papers[1] = leaseSigned
    stage.head.title = Words.current.margin.leftToFill(0)
    stage.notes = held
    stage.look = .ready(Self.rows)
    return stage
  }

  var sign: Stage {
    var stage = lease
    stage.signature = name
    return stage
  }

  var empty: Stage { Stage(empty: emptyWindow(recents)) }

  func emptyWindow(_ recents: [RecentDocument], isTarget: Bool = false) -> EmptyWindow {
    EmptyWindow(
      recents: recents, accepts: [.pdf, .image], isTarget: isTarget, onOpen: {}, onPractice: {},
      onOpenRecent: { _ in }, onDrop: { _ in true })
  }

  var recents: [RecentDocument] {
    [
      RecentDocument(id: "lease", name: "Rental agreement", status: "One thing left", image: leaseRecent),
      RecentDocument(id: "statement", name: "Statement", status: "Two details held back", image: statement),
      RecentDocument(id: "invoice", name: "Invoice", status: "Sent on Tuesday", image: invoice),
    ]
  }

  private var held: [MarginNote] {
    [
      note(
        "passport", .heldDetail, "Passport, birth date", "5550104728, 9 June 1994", y: 673, place: "page 1"),
      note("page3", .heldPage(notesPage), "Page 3", "My notes", y: 974 / Self.zoom, place: "page 3"),
    ]
  }

  static let rows = [
    LookRow("Pages", "2 of 3"), LookRow("Signed", "Page 2"), LookRow("Blanks left", "None"),
    LookRow("Hidden text", "None"), LookRow("Held back", "2 details, 1 page"),
    LookRow("Size", "247 KB, fits in an email"),
  ]

  func note(
    _ id: String, _ kind: MarginNote.Kind, _ title: String, _ detail: String? = nil, y: CGFloat,
    place: String? = nil
  ) -> MarginNote {
    MarginNote(id: id, kind: kind, title: title, detail: detail, anchor: y * Self.zoom, place: place)
  }

  // MARK: Limits

  var smallest: Stage {
    let small = Measure.smallestWindow
    var stage = form
    stage.size = small
    stage.paperLeading = 156
    stage.paperWidth = small.width - 156 - Measure.margin - 12
    stage.paperTop = 76
    let zoom = stage.paperWidth / 612
    stage.notes = stage.notes.map { note in
      var note = note
      note.anchor *= zoom / Self.zoom
      return note
    }
    return stage
  }

  var longNames: Stage {
    var stage = form
    stage.document = BarDocument(
      name: "Application for a residential tenancy at 14 Alder Lane, Apartment 3, with both references and the annex "
        + "on heating, second signed version.pdf")
    stage.head = MarginHead(
      title: Words.current.margin.leftToFill(27), detail: "Two details and fourteen pages are held back.")
    stage.notes = [
      note(
        "city", .suggestion("Newcastle upon Tyne and Wear, Northumberland"),
        "Town or city where you lived for most of the last five years", y: 207),
      note("post", .suggestion("PE4 7LN"), "Postcode of that address", y: 215),
      note("animal", .waiting, "Name and telephone number of the person to call in an emergency", y: 265),
      note(
        "held", .heldDetail, "Passport, birth date and national insurance number", "5550104728, 9 June 1994", y: 330),
      note("page", .heldPage(notesPage), "Pages 14 to 17", "My notes on what the owner said about the deposit", y: 420),
    ]
    return stage
  }

  var fortyNotes: Stage {
    var stage = form
    stage.head.title = Words.current.margin.leftToFill(40)
    stage.paperTop = -60
    stage.notes = (0..<40).map { index in
      note(
        "\(index)", index.isMultiple(of: 4) ? .suggestion("From your details") : .waiting, "Line \(index + 1)",
        y: 100 + CGFloat(index / 4) * 46, place: "page 1")
    }
    stage.active = "13"
    return stage
  }

  var messageShown: Stage {
    var stage = lease
    stage.tool = .blackOut
    stage.message = Gallery.messages[2]
    return stage
  }

  var longRecents: [RecentDocument] {
    var recents = self.recents
    recents[0].name = "Application for a residential tenancy, second signed version"
    recents[1].name = "Statement of account, January to December"
    recents[1].status = "Twelve details and two pages held back"
    recents[2].name = "Invoice for strings and the recital on 30 December"
    recents[2].aspect = 612.0 / 792
    return recents
  }
}
