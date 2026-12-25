import CoreGraphics
import Foundation
import Testing

@testable import MarginCore

/// Work kept between sittings: nothing lost, and nothing believed that can't be true.
struct SavedWorkTests {
  let folder: TemporaryFolder
  var packet: Packet
  let files: [SourceFile]

  /// One of everything there is to keep.
  init() throws {
    folder = try TemporaryFolder()
    let first = try folder.open(RawPDF.pages(["A", "B", "C"]).data, as: "first.pdf")
    let second = try folder.open(RawPDF.pages(["X", "Y"]).data, as: "second.pdf")
    files = [second, first]
    packet = Packet(first)
    try packet.append(second)
    let ids = packet.pages.map(\.id)
    for mark in MarkTests.oneOfEach { try packet.add(mark, to: ids[0]) }
    try packet.add(
      .blackout(CGRect(x: 60, y: 690, width: 80, height: 30), text: "B", reason: "You chose it"),
      to: ids[1])
    packet.turn([ids[0], ids[3]])
    try packet.takeOut([ids[1], ids[4]])
    packet.move(ids[3], to: 0)
    try packet.insert(
      PagePicture(PagesTests.picture(60, 80)), size: CGSize(width: 300, height: 400), at: 1)
    try packet.replace(
      ids[2], with: PagePicture(PagesTests.picture(90, 80)), size: CGSize(width: 500, height: 600))
    packet.turn([ids[2]], by: QuarterTurn(3))
  }

  private var pictures: [ContentDigest: Data] {
    Dictionary(uniqueKeysWithValues: packet.pictures.map { ($0.digest, $0.data) })
  }

  private func restored(_ work: SavedWork) throws -> Packet {
    try Packet(restoring: work, files: files, pictures: pictures)
  }

  @Test func comesBackExactly() throws {
    let data = try packet.savedWork.data()
    let back = try restored(SavedWork(reading: data))
    #expect(back.savedWork == packet.savedWork && !back.canUndo)
    #expect(try back.savedWork.data() == data)
    #expect(back.everyPage.map(\.id) == packet.everyPage.map(\.id))
    #expect(back.everyPage.map(\.marks) == packet.everyPage.map(\.marks))
    #expect(back.everyPage.map(\.sheet) == packet.everyPage.map(\.sheet))
    #expect(back.heldBack.map(\.id) == packet.heldBack.map(\.id) && back.heldBack.count == 3)
    #expect(back.pictures.map(\.digest) == packet.pictures.map(\.digest))
    #expect(try text(of: Export.data(for: [back.pages[0]])) == "X")
  }

  /// It was made before texts said whether someone gave them their width.
  @Test func leavesOldTextsAsWideAsTheyAre() throws {
    let fresh = Mark.text("word", at: CGPoint(x: 100, y: 500), on: packet.pages[0])
    var object = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(fresh)) as? [String: Any])
    var kind = try #require(object["kind"] as? [String: [String: [String: Any]]])
    #expect(kind["text"]?["_0"]?.removeValue(forKey: "followsWords") as? Bool == true)
    object["kind"] = kind
    let old = try JSONDecoder().decode(
      Mark.self, from: JSONSerialization.data(withJSONObject: object))
    guard case .text(let note) = old.kind else { return #expect(Bool(false), "it is no text") }
    #expect(!note.followsWords && note.frame == fresh.frame && note.text == "word")
  }

  @Test func stillPutsThingsBackAfterwards() throws {
    var (back, packet) = (try restored(packet.savedWork), packet)
    for item in packet.heldBack {
      back.putBack(item.id)
      packet.putBack(item.id)
    }
    try back.restoreOriginal(of: packet.pages[4].id)
    try packet.restoreOriginal(of: packet.pages[4].id)
    #expect(back.savedWork == packet.savedWork && back.pages.count == 6)
    #expect(back.pages[4].source?.index == 2)
  }

  @Test func namesItsFilesAndHoldsNoneOfThem() throws {
    let work = packet.savedWork
    #expect(Set(work.sources.map(\.name)) == ["first.pdf", "second.pdf"])
    #expect(Set(work.sources.map(\.digest)) == Set(files.map(\.digest)))
    #expect(work.pictures == Set(packet.pictures.map(\.digest)) && work.pictures.count == 2)
    let data = try work.data()
    #expect(data.count < 60_000)
    #expect(!contains("stream", in: data) && !contains(folder.url.lastPathComponent, in: data))
    #expect(ContentDigest(of: Data("abc".utf8)).hex.hasPrefix("ba7816bf8f01cfea414140de5dae2223"))
  }

  private func contains(_ text: String, in data: Data) -> Bool {
    data.range(of: Data(text.utf8)) != nil
  }

  @Test func saysWhatIsMissing() throws {
    let work = packet.savedWork
    #expect(throws: Problem.missingSource("second.pdf")) {
      try Packet(restoring: work, files: [files[1]], pictures: pictures)
    }
    #expect(throws: Problem.missingPicture) { try Packet(restoring: work, files: files) }
    var wrong = pictures
    for digest in wrong.keys { wrong[digest] = try PagePicture(PagesTests.picture(5, 5)).data }
    #expect(throws: Problem.missingPicture) {
      try Packet(restoring: work, files: files, pictures: wrong)
    }
    // The same name with something else in it isn't the same file.
    let changed = try folder.open(RawPDF.pages(["X", "Z"]).data, as: "second.pdf")
    #expect(throws: Problem.missingSource("second.pdf")) {
      try Packet(restoring: work, files: [files[1], changed], pictures: pictures)
    }
  }

  // MARK: The format

  /// Work that someone saved with an earlier version has to open in every later one. If this test
  /// fails, the format has changed: raise the version and keep reading this one.
  @Test func stillReadsTheFirstVersion() throws {
    let digest = try folder.open(RawPDF.pages(["A", "B", "C"]).data, as: "first.pdf").digest
    let old = """
      {"pages":[{"id":"11111111-2222-3333-4444-555555555555","isHeld":false,"marks":[
      {"id":"00000000-0000-0000-0000-000000000001","ink":"pencil",
      "kind":{"circle":{"_0":[[10,20],[30,40]]}},"width":2.6},
      {"id":"00000000-0000-0000-0000-000000000002","ink":"black",
      "kind":{"blackout":{"_0":{"area":[[60,690],[80,30]],"reason":"why","text":"A"}}},"width":1},
      {"id":"00000000-0000-0000-0000-000000000003","ink":"pencil",
      "kind":{"pen":{"_0":{"points":[[1,2],[30.5,40]]}}},"width":2.6},
      {"id":"00000000-0000-0000-0000-000000000004","ink":"pencil","kind":{"arrow":{"from":[1,2],
      "to":[50,60]}},"width":2.6},
      {"id":"00000000-0000-0000-0000-000000000005","ink":"pen","kind":{"answer":{"_0":{
      "area":[[90,90],[50,20]],"blank":"b1","place":{"letters":{"_0":[{"origin":[92,95],
      "text":"Yes"}],"angle":0,"size":12}},"turn":1,"value":"Yes"}}},"width":1},
      {"id":"00000000-0000-0000-0000-000000000006","ink":"pencil","kind":{"text":{"_0":{
      "frame":[[200,200],[100,19]],"size":12,"text":"note","turn":0}}},"width":2.6}],
      "sheet":{"page":{"_0":1,"file":0,"turn":2}}},
      {"id":"11111111-2222-3333-4444-555555555556","isHeld":true,"marks":[],
      "sheet":{"page":{"_0":0,"file":0,"turn":0}}}],
      "sources":[{"digest":"\(digest)","name":"first.pdf"}],"version":1}
      """
    let packet = try Packet(
      restoring: SavedWork(reading: Data(old.utf8)), files: files, pictures: [:])
    #expect(packet.pages.count == 1 && packet.heldBack.count == 2)
    let page = packet.pages[0]
    #expect(page.turn == QuarterTurn(2) && page.source?.index == 1 && page.marks.count == 6)
    #expect(page.marks[0].kind == .circle(CGRect(x: 10, y: 20, width: 30, height: 40)))
    #expect(page.marks[1].blackout?.text == nil && page.marks[1].blackout?.reason == "why")
    #expect(page.marks[4].turn == QuarterTurn(1) && page.marks[4].answer?.blank == "b1")
    #expect(packet.savedWork.version == 1)
  }

  /// 0.9.1 ran the cells of a row together and left out what was covered only in part. So black that it wrote down says
  /// nothing until this version has read it, and a copy never keeps quiet about the rest.
  @Test func readsAnewWhatAnOlderVersionHasRead() throws {
    let black = { (packet: Packet) in packet.everyPage.flatMap(\.marks).compactMap(\.blackout) }
    let covered = black(packet)
    #expect(covered.compactMap(\.text) == ["B"])
    let old = try restored(
      SavedWork(reading: tampered { #expect($0.removeValue(forKey: "reader") as? Int == SavedWork.currentReader) }))
    #expect(black(old).map(\.area) == covered.map(\.area) && black(old).map(\.reason) == covered.map(\.reason))
    #expect(black(old).allSatisfy { $0.text == nil } && Hidden(in: old).pagesToRead.count == 2)
    // Nothing else is different, and what this version keeps from now on is believed again.
    #expect(
      old.everyPage.map { $0.marks.filter { !$0.isBlackout } }
        == packet.everyPage.map { $0.marks.filter { !$0.isBlackout } })
    #expect(old.savedWork.version == packet.savedWork.version && old.heldBack.map(\.id) == packet.heldBack.map(\.id))
    #expect(
      try restored(SavedWork(reading: packet.savedWork.data())).everyPage.map(\.marks) == packet.everyPage.map(\.marks))
  }

  /// What 0.9.1 knows of saved work. It reads past everything else.
  private struct WorkIn091: Decodable {
    let version: Int
    let sources: [SavedWork.Source]
    let pages: [SavedWork.SavedPage]
    let labels: PageLabels?
  }

  @Test func canStillBeReadBy091() throws {
    let work = packet.savedWork
    let there = try JSONDecoder().decode(WorkIn091.self, from: work.data())
    #expect(there.version == work.version && there.version <= 5)
    #expect(there.pages == work.pages && there.sources == work.sources && there.labels == work.labels)
    let keys = try JSONSerialization.jsonObject(with: work.data()) as? [String: Any]
    #expect(Set(keys?.keys.map(\.self) ?? []) == ["version", "sources", "pages", "reader"])
  }

  // MARK: Not believing it

  /// The saved work with one part of it exchanged.
  private func tampered(_ change: (inout [String: Any]) throws -> Void) throws -> Data {
    var object = try #require(
      JSONSerialization.jsonObject(with: packet.savedWork.data()) as? [String: Any])
    try change(&object)
    return try JSONSerialization.data(withJSONObject: object)
  }

  @Test(arguments: [
    ("", Problem.savedWorkDamaged), ("[]", .savedWorkDamaged), ("{}", .savedWorkDamaged),
    (#"{"version":"1"}"#, .savedWorkDamaged), (#"{"version":0}"#, .savedWorkDamaged),
    (#"{"version":1}"#, .savedWorkDamaged), (#"{"version":5}"#, .savedWorkDamaged),
    (#"{"version":6}"#, .savedByNewerVersion),
    (#"{"version":99,"pages":"anything"}"#, .savedByNewerVersion),
    (#"{"version":1,"sources":[],"pages":[]}"#, .savedWorkDamaged),
  ])
  func refusesWhatItCannotRead(_ content: String, _ problem: Problem) {
    #expect(throws: problem) {
      try Packet(restoring: SavedWork(reading: Data(content.utf8)), files: files)
    }
  }

  @Test(arguments: [
    #"{"page":{"_0":3,"file":0,"turn":0}}"#, #"{"page":{"_0":-1,"file":0,"turn":0}}"#,
    #"{"page":{"_0":0,"file":7,"turn":0}}"#, #"{"page":{"_0":0,"file":-1,"turn":0}}"#,
    #"{"page":{"_0":0,"file":0,"turn":4}}"#, #"{"page":{"_0":0,"file":0}}"#,
    #"{"picture":{"_0":"../../etc/passwd","size":[5,5],"turn":0}}"#, #"{"other":{}}"#,
  ])
  func refusesAPageThatIsNotThere(_ sheet: String) throws {
    let data = try tampered { object in
      var pages = object["pages"] as? [[String: Any]] ?? []
      pages[0]["sheet"] = try JSONSerialization.jsonObject(with: Data(sheet.utf8))
      pages[0]["marks"] = [Any]()
      object["pages"] = pages
    }
    #expect(throws: Problem.savedWorkDamaged) { try restored(SavedWork(reading: data)) }
  }

  @Test func refusesAPictureWithAnImpossibleSize() throws {
    let data = try tampered { object in
      var pages = object["pages"] as? [[String: Any]] ?? []
      for index in pages.indices {
        guard var sheet = pages[index]["sheet"] as? [String: Any],
          var picture = sheet["picture"] as? [String: Any]
        else { continue }
        picture["size"] = [1e9, 5]
        sheet["picture"] = picture
        pages[index]["sheet"] = sheet
      }
      object["pages"] = pages
    }
    #expect(throws: Problem.savedWorkDamaged) { try restored(SavedWork(reading: data)) }
  }

  @Test func refusesTheSamePageTwiceAndNoPageToSend() throws {
    let twice = try tampered { object in
      let pages = object["pages"] as? [Any] ?? []
      object["pages"] = pages + pages.prefix(1)
    }
    #expect(throws: Problem.savedWorkDamaged) { try restored(SavedWork(reading: twice)) }
    let none = try tampered { object in
      object["pages"] = (object["pages"] as? [[String: Any]] ?? []).map {
        $0.merging(["isHeld": true]) { $1 }
      }
    }
    #expect(throws: Problem.savedWorkDamaged) { try restored(SavedWork(reading: none)) }
    let many = try tampered { object in
      let pages = object["pages"] as? [[String: Any]] ?? []
      object["pages"] = (0...Limits.pages).map { _ in
        pages[0].merging(["id": UUID().uuidString, "marks": [Any]()]) { $1 }
      }
    }
    #expect(throws: Problem.savedWorkDamaged) { try restored(SavedWork(reading: many)) }
  }

  /// If a black area in it can't be used, the rest must not come back without it.
  @Test(arguments: [
    Mark.blackout(.zero), .blackout(CGRect(x: 9_000, y: 0, width: 10, height: 10)),
    .blackout(
      CGRect(x: 1, y: 1, width: 9, height: 9), text: String(repeating: "x", count: 100_001)),
    Mark(.pen(Stroke([]))),
    Mark(.pen(Stroke(Array(repeating: CGPoint(x: 5, y: 5), count: 20_001)))),
    Mark(.box(CGRect(x: 1, y: 1, width: 50, height: 50)), width: 1e6),
    Mark(.box(CGRect(x: 1, y: 1, width: 50, height: 50)), width: -1),
    Mark(
      .text(
        TextNote(String(repeating: "x", count: 20_001), topLeft: CGPoint(x: 1, y: 100), width: 50))),
    Mark(.text(TextNote("x", topLeft: CGPoint(x: 1, y: 100), width: 50, size: 1e6))),
  ])
  func refusesAMarkNobodyCouldMake(_ mark: Mark) throws {
    var packet = packet
    #expect(throws: Problem.unusableMark) { try packet.add(mark, to: packet.firstPage) }
    let work = try packet.savedWork.changingFirstPage(marks: [mark])
    #expect(throws: Problem.savedWorkDamaged) { try restored(work) }
  }

  /// Editing cuts an endless area to something that can be kept, so saved work never has one.
  @Test func refusesAnEndlessArea() throws {
    let endless = Mark.blackout(CGRect(x: -1e300, y: 0, width: 1e301, height: 10))
    var packet = packet
    try packet.add(endless, to: packet.firstPage)
    _ = try restored(SavedWork(reading: packet.savedWork.data()))
    #expect(throws: Problem.savedWorkDamaged) {
      try restored(packet.savedWork.changingFirstPage(marks: [endless]))
    }
  }

  @Test func refusesTheSameMarkTwiceAndTooManyMarks() throws {
    let mark = Mark.box(CGRect(x: 1, y: 1, width: 50, height: 50))
    #expect(throws: Problem.savedWorkDamaged) {
      try restored(packet.savedWork.changingFirstPage(marks: [mark, mark]))
    }
    let many = (0...Limits.marksPerPage).map { _ in mark.copy }
    #expect(throws: Problem.savedWorkDamaged) {
      try restored(packet.savedWork.changingFirstPage(marks: many))
    }
  }

  /// Each of these would be allowed on its own page, and together they would keep someone waiting.
  @Test func refusesMoreThanCanBeRestoredInTime() throws {
    let file = try folder.open(
      RawPDF.pages((0..<Limits.pages).map { "\($0)" }).data, as: "long.pdf")
    func work(_ marks: [Mark]) throws -> SavedWork {
      let data = try Packet(file).savedWork.data()
      var pages = try SavedWork(reading: data).pages
      pages = pages.map { page in
        .init(
          id: page.id, sheet: page.sheet, original: nil, isHeld: false, marks: marks.map(\.copy))
      }
      return SavedWork(sources: [.init(digest: file.digest, name: "long.pdf")], pages: pages)
    }
    // On each page a little more than its share of the ceiling.
    let box = Mark.box(CGRect(x: 1, y: 1, width: 50, height: 50))
    let line = Mark(
      .pen(
        Stroke((0...Limits.savedPoints / Limits.pages).map { CGPoint(x: Double($0 % 600), y: Double($0 % 7)) })))
    let note = Mark(
      .text(
        TextNote(
          String(repeating: "x ", count: Limits.savedText / Limits.pages / 2 + 1), topLeft: CGPoint(x: 1, y: 100),
          width: 500)))
    for marks in [Array(repeating: box, count: Limits.savedMarks / Limits.pages + 1), [line], [note]] {
      #expect(throws: Problem.savedWorkTooLarge) {
        try Packet(restoring: work(marks), files: [file])
      }
    }
  }

  /// JSON has no word for a number that isn't one, and the reader must not invent one.
  @Test(arguments: ["NaN", "\"nan\"", "1e999", "null", "\"inf\""])
  func refusesNumbersThatAreNone(_ number: String) throws {
    let data = try packet.savedWork.data()
    let text = String(decoding: data, as: UTF8.self)
    let broken = text.replacing("\"width\":2.6", with: "\"width\":\(number)", maxReplacements: 1)
    #expect(broken != text)
    #expect(throws: Problem.savedWorkDamaged) {
      try restored(SavedWork(reading: Data(broken.utf8)))
    }
  }

  @Test func answersDamageWithAnErrorAndNotACrash() throws {
    let original = [UInt8](try packet.savedWork.data())
    var random = SeededRandom(seed: 99)
    var accepted = 0
    for _ in 0..<400 {
      var bytes = original
      for _ in 0..<Int.random(in: 1...6, using: &random) {
        bytes[Int.random(in: 0..<bytes.count, using: &random)] = UInt8.random(
          in: 32...126, using: &random)
      }
      guard let work = try? SavedWork(reading: Data(bytes)), let back = try? restored(work) else {
        continue
      }
      accepted += 1
      // Whatever is let in has to be something that can be sent and saved again.
      #expect(
        back.pages.allSatisfy { page in page.marks.allSatisfy { $0.isUsable(on: page.size) } })
      _ = try back.savedWork.data()
    }
    #expect(accepted < 400)
  }
}
