import CoreGraphics
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// Whoever splits a document goes on working in it meanwhile, or closes it.
extension HiddenTests {
  /// Pages that each say which one they are, and a split of them into a file for each.
  @MainActor
  private struct Splitting {
    let desk: CoverDesk
    let folder: URL
    var model: DocumentModel { desk.model }

    init(_ count: Int, reader: (any PageReading)? = nil) throws {
      try self.init((1...count).map { ["Page \($0) says so", "Let to Nora Ellis from May"] }, reader: reader)
    }

    init(_ pages: [[String]], reader: (any PageReading)? = nil) throws {
      desk = try CoverDesk(HiddenDesk.pdf(pages), reader: reader)
      folder = desk.folder.appending(path: "Parts")
    }

    func begin() { model.split(.every(1), to: folder) }

    var said: String { model.messages.all.first { $0.id == "split" }?.message.title ?? "" }
    var everythingSaid: [String] {
      model.messages.all.map { [$0.message.title, $0.message.detail].compactMap { $0 }.joined(separator: " ") }
    }

    /// Whatever is said until the files are there, each once, and `work` with each.
    func watch(_ work: (_ said: String) throws -> Void = { _ in }) async throws -> [Words.Saying] {
      var all: [Words.Saying] = []
      for _ in 0..<30_000 where model.splitting != nil {
        if let now = model.messages.all.first(where: { $0.id == "split" })?.message, now.title != all.last?.title {
          all.append(Words.Saying(now.title, now.detail))
          try work(now.title)
        }
        try await Task.sleep(for: .milliseconds(2))
      }
      try #require(model.splitting == nil, "it never ends")
      return all
    }

    func area(of text: String, on index: Int) async throws -> CGRect {
      let parts = text.split(separator: " ").map(String.init)
      let area = try await desk.words(index).filter { parts.contains($0.text) }.reduce(CGRect.null) {
        $0.union($1.area)
      }
      try #require(!area.isNull)
      return area.insetBy(dx: -1, dy: -1)
    }

    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
    func text(of name: String) -> String { PDFDocument(url: folder.appending(path: name))?.string ?? "" }
  }

  private static let again = "Making the files again:"

  private static func choices(_ kind: LabelChoices.Kind, _ words: String) -> LabelChoices {
    var choices = LabelChoices(kind)
    choices.words = words
    return choices
  }

  @Test("Marks that are made while a document is being split don't make the files anew")
  func marksWhileSplitting() async throws {
    let split = try Splitting(12)
    let (desk, model) = (split.desk, split.model)
    // The black in it is no reason either.
    let name = try await split.area(of: "Nora Ellis", on: 0)
    model.blackOut([Cover(area: name)], on: desk.page(0).id)
    for index in 1..<12 {
      model.blackOut([Cover(area: try await split.area(of: "Nora Ellis", on: index))], on: desk.page(index).id)
    }
    try await desk.settle()
    split.begin()
    var marks = 0
    let said = try await split.watch { title in
      guard title.hasPrefix("Making") else { return }
      let page = desk.page(marks % 12)
      switch marks % 3 {
      case 0: model.add(.box(CGRect(x: 60, y: 200, width: 80, height: 40)), to: page.id)
      case 1: model.add(.text("Seen", at: CGPoint(x: 330, y: 400), on: page, size: 12), to: page.id)
      default: model.toggleBookmark()
      }
      marks += 1
    }
    #expect(marks > 4, "\(said.map(\.title))")
    let numbers = said.map(\.title).filter { $0.hasPrefix("Making") }
    #expect(Set(numbers).count == numbers.count && !numbers.contains { $0.hasPrefix(Self.again) }, "\(numbers)")
    #expect(split.names.count == 12 && !split.names.contains { split.text(of: $0).contains("Nora") })
    await desk.close()
  }

  enum Meanwhile: String, CaseIterable { case black, white, turned, takenOut, watermark }

  @Test("What matters for the files is in every one of them, and the message says why they are made again")
  func matters() async throws {
    for what in Meanwhile.allCases {
      let split = try Splitting(6)
      let (desk, model, last) = (split.desk, split.model, split.desk.page(5))
      var areas: [CGRect] = []
      for index in 0..<6 { areas.append(try await split.area(of: "Nora Ellis", on: index)) }
      split.begin()
      try await desk.until("the last but one") { split.said.contains("file 5 of") || model.splitting == nil }
      try #require(model.splitting != nil)
      switch what {
      case .black: for index in areas.indices { model.blackOut([Cover(area: areas[index])], on: desk.page(index).id) }
      case .white: model.add(.whiteOut(areas[0], paper: .white), to: desk.page(0).id)
      case .turned: model.turnPages([last.id])
      case .takenOut: model.holdBack([last.id])
      case .watermark:
        var labels = PageLabels()
        labels.watermark = Watermark(Self.choices(.watermark, "COPY"))
        model.change { $0.setLabels(labels, named: "Add Watermark") }
      }
      let said = try await split.watch()
      let first = said.first { $0.title.hasPrefix(Self.again) }
      #expect(
        first?.detail == (what == .black ? "Something was blacked out." : "The pages were changed."), "\(what) \(said)")
      let texts = split.names.map(split.text)
      #expect(texts.count == (what == .takenOut ? 5 : 6), "\(what)")
      switch what {
      case .black: #expect(!texts.contains { $0.contains("Nora") })
      case .white: #expect(!split.text(of: "Lease, page 1.pdf").contains("Nora"))
      case .turned:
        let page = PDFDocument(url: split.folder.appending(path: "Lease, page 6.pdf"))?.page(at: 0)
        #expect(page?.rotation == 90 || (page?.bounds(for: .mediaBox).width ?? 0) > 700)
      case .takenOut: break
      case .watermark: #expect(texts.allSatisfy { $0.contains("COPY") }, "\(texts)")
      }
      await desk.close()
    }
  }

  @Test(
    "Page numbers and a watermark that somebody only tries out are in none of the files",
    arguments: [LabelChoices.Kind.numbers, .watermark])
  func triedWhileSplitting(_ kind: LabelChoices.Kind) async throws {
    let split = try Splitting(12)
    let model = split.model
    var added = PageLabels()
    added.numbers = PageNumbers(Self.choices(.numbers, "No. {n}"))
    model.change { $0.setLabels(added, named: "Add Page Numbers") }
    split.begin()
    try await split.desk.until("the third file") { split.said.contains("file 3 of") }
    model.beginLabels(kind)
    model.labels = Self.choices(kind, "Tried")
    #expect(model.packet.trial != nil, "the pages show it")
    let said = try await split.watch()
    #expect(!said.contains { $0.title.hasPrefix(Self.again) }, "\(said)")
    let texts = split.names.map(split.text)
    #expect(texts.count == 12 && !texts.contains { $0.contains("Tried") }, "\(texts)")
    #expect(split.text(of: "Lease, page 5.pdf").contains("No. 5"), "what was added is there")
    #expect(model.labels != nil, "the panel is still open")
    await split.desk.close()
  }

  @Test("If a split is stopped, at whatever moment, nothing of it is in the folder")
  func stoppedSplit() async throws {
    let split = try Splitting(16)
    let model = split.model
    func stop(_ isNow: () -> Bool) async throws {
      split.begin()
      let work = try #require(model.splitting)
      while !isNow(), model.splitting != nil { await Task.yield() }
      // *Cancel*.
      model.messages.end("split", nil)
      await work.value
    }
    func isThere(_ name: String) -> Bool {
      FileManager.default.fileExists(atPath: split.folder.appending(path: name).path)
    }
    try await stop { true }
    #expect(!isThere(""), "at once")
    for number in [1, 2, 16] {
      try await stop { split.said.contains("file \(number) of") }
      #expect(!isThere(""), "at file \(number)")
    }
    // While they get their names. That takes a moment if many names are there already.
    try FileManager.default.createDirectory(at: split.folder, withIntermediateDirectories: true)
    for page in 2...16 {
      for count in 1...500 {
        let name = "Lease, page \(page)" + (count == 1 ? "" : " \(count)") + ".pdf"
        try Data().write(to: split.folder.appending(path: name))
      }
    }
    let before = split.names
    try await stop { isThere("Lease, page 1.pdf") }
    #expect(split.names == before, "while they got their names")
    await split.desk.close()
  }

  @Test(
    "A split says where its files are and how many, and also which pages nobody could read",
    arguments: [0, 2])
  func unreadSplit(_ unread: Int) async throws {
    let gate = SlowReader.Gate()
    gate.fail(unread)
    let split = try Splitting(
      [["Let to Nora Ellis from May"], ["In good repair"], ["The end"]], reader: SlowReader(gate))
    split.model.blackOut([Cover(area: try await split.area(of: "Nora Ellis", on: 0))], on: split.desk.page(0).id)
    split.begin()
    _ = try await split.watch()
    let files = "Split into 3 files. They are in the folder “Parts”."
    let names = unread == 0 ? " Their names leave out what is blacked out." : ""
    #expect(
      split.everythingSaid == ["Page \(unread + 1) couldn’t be read, so nobody looked there. " + files + names],
      "\(split.everythingSaid)")
    #expect(split.names.count == 3 && split.names.allSatisfy { $0.hasPrefix("Document") } == (unread == 0))
    await split.desk.close()
  }

  @Test("If all chapters are left out while a document is being split by them, it says that it wasn't split")
  func chaptersLeftOut() async throws {
    let file = try #require(
      PDFDocument(data: HiddenDesk.pdf((1...9).map { ["Part \($0) is in good repair"] })))
    let root = PDFOutline()
    for page in [1, 2] {
      let chapter = PDFOutline()
      chapter.label = "Chapter \(page)"
      chapter.destination = PDFDestination(page: try #require(file.page(at: page)), at: CGPoint(x: 0, y: 700))
      root.insertChild(chapter, at: page - 1)
    }
    file.outlineRoot = root
    let desk = try CoverDesk(try #require(file.dataRepresentation()))
    let (model, folder) = (desk.model, desk.folder.appending(path: "Parts"))
    model.readChapters()
    try await desk.until("the chapters") { model.parts(by: .chapters).count > 1 }
    model.split(.chapters, to: folder)
    model.holdBack([desk.page(1).id, desk.page(2).id])
    try await desk.until("the end of it") { model.splitting == nil }
    #expect(
      model.message?.title == "It wasn’t split." && model.message?.detail == "What is left would be only one file.")
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    await desk.close()
  }

  @Test("The question of a split stays while somebody makes other marks, and closing it lets go of the copies")
  func closedQuestion() async throws {
    let split = try Splitting(3)
    let model = split.model
    model.blackOut([Cover(area: try await split.area(of: "Nora Ellis", on: 0))], on: split.desk.page(0).id)
    try await split.desk.settle()
    split.begin()
    _ = try await split.watch()
    #expect(model.isSaid("split") && model.splitInQuestion != nil)
    model.messages.end("split", nil)
    #expect(!model.isSaid("split") && model.splitInQuestion == nil && split.names.isEmpty)
    split.begin()
    _ = try await split.watch()
    model.add(.box(CGRect(x: 60, y: 200, width: 80, height: 40)), to: split.desk.page(1).id)
    #expect(model.isSaid("split") && model.splitInQuestion != nil)
    model.messages.end("split", .otherAction)
    try await split.desk.until("the files") { model.splitting == nil }
    #expect(split.names.count == 3)
    await split.desk.close()
  }
}
