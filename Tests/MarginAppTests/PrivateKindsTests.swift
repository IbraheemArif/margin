import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

@Suite("What is private by its kind")
struct PrivateKindsTests {
  private static let text =
    "Call Nora Ellis on 555-010-4477 or +1 (416) 555-0199 before 14 March 2027. Write to nora.ellis@example.com. "
    + "Account 4471 0093 2258 1106, IBAN GB29 NWBK 6016 1331 9268 19, security number 219-09-9999. "
    + "The rent is $1,250.00, and 300 EUR are for heating. Room 12 has 3 windows, see page 2041."

  private func found(_ kind: PrivateKind) -> [String] {
    PrivateKinds.ranges(of: kind, in: Self.text).map { (Self.text as NSString).substring(with: $0) }.sorted()
  }

  /// Two people with one family name. The longer name is found first, and its family name mustn't take that of the other.
  @Test func wholeNamesComeBeforeFamilyNames() {
    let known = ["Theodora Ellis", "Ellis", "Nora Ellis"].map { PrivateKinds.Known(kind: .name, text: $0) }
    let text = "Nora Ellis and Theodora Ellis, or any other Ellis"
    let found = PrivateKinds(known: known).ranges(in: text).map { (text as NSString).substring(with: $0.0) }
    #expect(found == ["Nora Ellis", "Theodora Ellis", "Ellis"])
  }

  @Test func kinds() {
    #expect(found(.email) == ["nora.ellis@example.com"])
    #expect(found(.phone).count == 2 && found(.phone).allSatisfy { $0.contains("555") }, "\(found(.phone))")
    #expect(
      found(.number) == ["219-09-9999", "4471 0093 2258 1106", "GB29 NWBK 6016 1331 9268 19"], "\(found(.number))")
    #expect(found(.amount) == ["$1,250.00", "300 EUR"], "\(found(.amount))")
    #expect(found(.date) == ["14 March 2027"], "\(found(.date))")
    #expect(found(.name).count == 1 && found(.name)[0].contains("Nora Ellis"), "\(found(.name))")
  }

  @Test("Of a number that says what it is, only the number is found, and not the little words before it")
  func namedNumbers() {
    for (text, number) in [
      ("My account number is 8835 2210 4471 and my phone is 555-0104.", "8835 2210 4471"),
      ("The policy was 90211843.", "90211843"), ("Passport no. AB 1234567", "AB 1234567"),
      ("Case: X-20418", "X-20418"), ("licence ab901234", "ab901234"), ("MEMBERSHIP ID 4471093", "4471093"),
    ] {
      let found = PrivateKinds.ranges(of: .number, in: text).map { (text as NSString).substring(with: $0) }
      #expect(found == [number], "\(text)")
    }
  }

  /// Pages of made-up lines, so that nothing has to be drawn to be read.
  private struct Reader: PageReading {
    var lines: [[String]]
    var pages: [Page]

    init(_ lines: [[String]]) throws {
      let file = try SourceFile(contents: Papers.report(lines.count), from: URL(filePath: "/nowhere/Names.pdf"))
      (self.lines, pages) = (lines, Packet(file).pages)
    }
    func words(on page: Page) async throws -> [PageWord] {
      let lines = lines[pages.firstIndex { $0.id == page.id } ?? 0]
      return lines.enumerated().flatMap { number, line -> [PageWord] in
        var x: CGFloat = 50
        return line.split(separator: " ").map { word in
          defer { x += CGFloat(word.count) * 5 + 3 }
          let area = CGRect(x: x, y: 740 - CGFloat(number) * 14, width: CGFloat(word.count) * 5, height: 11)
          return PageWord(String(word), in: area, line: number)
        }
      }
    }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
    func places(sameAs text: String, in pages: [Page]) async throws -> [FoundPlace] { [] }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { text }
    var canStraighten: Bool { false }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }

    func found(known: [PrivateKinds.Known] = []) async throws -> [String] {
      try await PrivateKinds.places(in: pages, known: known, with: self).map { "\($0.kind) \($0.place.text)" }
    }
  }

  @Test("Each of many names is found however it is written, whole, and in the order of the page")
  func manyNames() async throws {
    // The Mac takes none of these for a name, so that only what is known finds them.
    let names = (0..<200).map { "Qvarn\($0) Zelbrod\($0)" }
    let known =
      names.map { PrivateKinds.Known(kind: .name, text: $0) } + [
        .init(kind: .name, text: "Zelbrod7"), .init(kind: .address, text: "Zelbrod7 Yard"),
        .init(kind: .name, text: "Strauß"), .init(kind: .name, text: "Σωκράτης"), .init(kind: .name, text: "(+)"),
        .init(kind: .name, text: "Jose"),
      ]
    let reader = try Reader([
      [
        "we saw qvarn12 zelbrod12 and QVARN150 ZELBROD150 and qvarn1", "zelbrod1 but not qvarn1 nor zelbrod15 here",
        "qvarn7 zelbrod7 yard", "by zelbrod7 yard", "herr STRAUSS, ΣΩΚΡΆΤΗΣ", "a (+) sign and jose\u{301} too",
      ]
    ])
    #expect(
      try await reader.found(known: known) == [
        "name qvarn12 zelbrod12", "name QVARN150 ZELBROD150", "name zelbrod15",
        "name qvarn7 zelbrod7", "address zelbrod7 yard", "name STRAUSS", "name ΣΩΚΡΆΤΗΣ", "name (+)", "name jose",
        "name qvarn1 zelbrod1",
      ])
  }

  @Test("The name over an address is found, and not whatever else stands over one")
  func namesOverAddresses() async throws {
    let pages = try Reader([
      ["Statement", "Ines Corvane", "22 Quill Street, Floor 2"], ["Our Animal Clinic", "14 Alder Lane, Floor 2"],
      ["Balance and Rent", "Paid to the clinic"],
    ])
    #expect(
      try await pages.found() == [
        "name Ines Corvane", "address 22 Quill Street, Floor 2", "address 14 Alder Lane, Floor 2",
      ])
  }

  @Test("An address of two lines is one, each line has words of its own, and the first isn't found twice")
  func addressOfTwoLines() async throws {
    let reader = try Reader([["Nora Ellis", "22 Quill Street", "Port Ellery", "3 March 2027"]])
    let places = try await PrivateKinds.places(in: reader.pages, with: reader).filter { $0.kind == .address }
    let address = try #require(places.first?.place)
    #expect(places.count == 1 && address.areas.count == 2 && places.areaCount == 2)
    #expect(address.lines == ["22 Quill Street", "Port Ellery"])
    #expect(address.text(inArea: 1) == "Port Ellery" && address.text == "22 Quill Street Port Ellery")
  }

  @Test("The button, the message and the margin count the same, which is what is black on the page")
  func countsAgree() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "letter-\(UUID().uuidString).pdf")
      try Scans.file([["Nora Ellis", "22 Quill Street", "Port Ellery", "", "My account number is 8835 2210 4471"]])
        .write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      let count = try #require(model.hiding?.covered.areaCount)
      #expect(hand.frame(of: Words.current.hiding.hide(count)) != nil)
      model.hideWhatWasFound()
      let black = model.packet.pages[0].marks.compactMap(\.blackout)
      #expect(black.count == count && model.heldDetailCount == count)
      #expect(model.message?.title == Words.current.hiding.done(count))
      let said = black.compactMap { $0.text?.withoutLoosePunctuation }
      #expect(Set(said).count == count && said.contains("8835 2210 4471"), "\(said)")
    }
  }

  @Test("With four times as many names it doesn't take three times as long")
  func timeForNames() async throws {
    let line = "and nobody in the room had anything to add to what was said there before"
    let reader = try Reader(
      (0..<10).map { page in
        (0..<45).map { number in
          let person = page * 12 + number / 4
          return number % 4 == 0 ? "they heard from qvarn\(person) zelbrod\(person) about the plans" : line
        }
      })
    func time(_ count: Int) async throws -> Duration {
      let known = (0..<count).map { PrivateKinds.Known(kind: .name, text: "Qvarn\($0) Zelbrod\($0)") }
      var best = Duration.seconds(1_000)
      for _ in 0..<3 {
        let start = ContinuousClock.now
        #expect(try await reader.found(known: known).count == min(count, 120))
        best = min(best, ContinuousClock.now - start)
      }
      return best
    }
    _ = try await time(10)
    let (few, many) = (try await time(150), try await time(600))
    #expect(many < few * 3, "\(few) \(many)")
  }

  @Test("A page with one endless word doesn't keep the app busy, and what stands beside it is found")
  func endlessWords() async throws {
    for letters in ["a", "A", "A.", "1-", "Nora"] {
      let word = String(repeating: letters, count: 16_000 / letters.count)
      let reader = try Reader([[word + " nora.ellis@example.com"]])
      let start = ContinuousClock.now
      #expect(try await reader.found().contains("email nora.ellis@example.com"), "\(letters)")
      #expect(ContinuousClock.now - start < .seconds(3), "\(letters)")
    }
  }

  @Test("It stops when nobody waits for it any more")
  func stopping() async throws {
    let reader = try Reader((0..<20).map { page in (0..<45).map { "Anna Ellison\(page) paid $\($0).50 on 3 May" } })
    let task = Task { try await reader.found() }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    let start = ContinuousClock.now
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(ContinuousClock.now - start < .seconds(1))
  }
}

extension WindowTests {
  @Test("Everything of one kind goes in one step, on all pages, has its note, and can come back")
  func blackOutByKind() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "kinds-\(UUID().uuidString).pdf")
      let lines = ["Write to nora.ellis@example.com today", "and to olive@example.org as well"]
      try Scans.file([lines, ["Nothing here"], [lines[1]]]).write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      #expect(hand.open(file))
      let model = hand.model
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      #expect(model.hiding?.found.map(\.kind) == [.email, .email, .email])
      #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 }, "somebody looks at it first")
      model.hideWhatWasFound()
      #expect(hand.wait(20) { model.message?.title == "Three details are blacked out." })
      #expect(model.packet.pages.map(\.blackoutCount) == [2, 0, 1])
      #expect(hand.desk.margin.notes.count { $0.kind == .heldDetail } == 3)
      let copy = try Export.data(for: model.packet.pages)
      #expect(copy.range(of: Data("example".utf8)) == nil)
      model.answerMessage()
      #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
      // One that is spared stays, and a kind that isn't wanted goes all at once.
      model.beginHiding()
      #expect(hand.wait(20) { model.hiding?.progress == nil })
      model.toggleHiding(at: 1)
      #expect(model.hiding?.covered.count == 2)
      model.toggleHiding(.email)
      #expect(model.hiding?.covered.isEmpty == true)
      model.toggleHiding(.email)
      #expect(model.hiding?.covered.count == 3)
      let first = try #require(model.hiding?.found.first?.place)
      let sheet = try #require(hand.desk.sheet(of: first.page))
      let middle = CGPoint(x: first.areas[0].midX, y: sheet.size.height - first.areas[0].midY)
      hand.click(hand.onPage(0, middle.x, middle.y))
      #expect(model.hiding?.covered.count == 2, "a click on the page spares one")
      hand.press(.escape)
      #expect(model.hiding == nil && model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
    }
  }

  @Test("A note says what the words under the black were found as, also the next time, and not over other words")
  func notesSayTheKind() async throws {
    try await Shelf.work { shelf in
      let first = shelf.sit()
      first.hand.open(shelf.files.agreement)
      first.model.beginHiding()
      #expect(first.hand.wait(20) { first.model.hiding?.progress == nil })
      let found = try #require(first.model.hiding).covered
      #expect(Set(found.map(\.kind)).count > 1)
      first.model.hideWhatWasFound()
      @MainActor func titles(_ model: DocumentModel) -> [String: String] {
        Dictionary(
          model.noteFacts.compactMap { fact in fact.detail.map { ($0, fact.title) } },
          uniquingKeysWith: { first, _ in first })
      }
      let names = titles(first.model)
      let words = Words.current.hiding
      for (kind, place) in found.map({ ($0.kind, $0.place) }) {
        let text = place.text.withoutLoosePunctuation
        guard let name = names[text] else { continue }
        // What is printed before a number says more.
        #expect(name == words.kind(kind) || kind == .number && text.hasPrefix(name), "\(text) is \(name)")
      }
      #expect(names["Nora Ellis"] == "Name")
      #expect(first.quit())

      let second = shelf.sit()
      second.hand.open(shelf.files.agreement)
      #expect(second.hand.wait(20) { !titles(second.model).isEmpty })
      #expect(titles(second.model) == names)
      #expect(second.hand.wait(10) { !second.hand.desk.wordsAreMissing })
      // Somewhere else it isn't a name any more.
      let model = second.model
      let mark = try #require(
        model.packet.pages[0].marks.first { $0.blackout?.text?.withoutLoosePunctuation == "Nora Ellis" })
      model.move([mark.id], by: CGSize(width: 0, height: 40), during: Packet.Gesture())
      let moved = try #require(model.packet.pages[0][mark.id]?.blackout)
      #expect(moved.kind == nil && model.name(of: moved, on: model.packet.pages[0].id) != "Name")
      model.undo()
      #expect(model.packet.pages[0][mark.id]?.blackout?.kind == .name)
    }
  }

  @Test("What was found is put away as soon as a page or something on it changes, however that happens")
  func hidingEndsWhenThePagesChange() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let (first, second) = (desk.pages[0].id, desk.pages[1].id)
      @MainActor func look() {
        model.beginHiding()
        #expect(desk.hand.wait(20) { model.hiding?.progress == nil })
        #expect(model.hiding?.covered.isEmpty == false)
      }
      let half = CGRect(x: 0, y: 300, width: 612, height: 492)
      let changes: [(String, @MainActor () -> Void)] = [
        ("turned", { model.turnPages([second]) }), ("undone", { model.undo() }), ("done again", { model.redo() }),
        ("cropped", { model.change { try $0.crop([first: half]) } }), ("shown whole", { model.showWhole([first]) }),
        ("marked", { model.add(.box(CGRect(x: 50, y: 50, width: 50, height: 50)), to: first) }),
        (
          "straightened",
          {
            let picture = Result { try PagePicture(reading: Scans.picture(of: ["Straight"])) }
            model.change {
              try $0.replace(second, with: picture.get(), size: CGSize(width: 792, height: 612), movingMarksBy: { $0 })
            }
          }
        ), ("held back", { model.holdBack([second]) }),
      ]
      for (name, change) in changes {
        look()
        change()
        #expect(model.hiding == nil, "\(name)")
        #expect(model.packet.pages.allSatisfy { $0.blackoutCount == 0 })
      }
      // Where a page stands among the others says nothing about the places on it.
      look()
      model.movePages([first], to: 1)
      #expect(model.hiding != nil)
      // While it still looks for them as well.
      model.endHiding()
      model.beginHiding()
      model.turnPages([first])
      #expect(model.hiding == nil)
    }
  }

  @Test("What is found is covered with the same room as everywhere else, and what was typed as it is")
  func hidingCoversTheTails() async throws {
    try await Desk.work(.agreement) { desk in
      let model = desk.model
      let typed = Mark.text("olive@example.com", at: CGPoint(x: 80, y: 120), on: desk.pages[0])
      model.add(typed, to: desk.pages[0].id)
      model.beginHiding()
      #expect(desk.hand.wait(20) { model.hiding?.progress == nil })
      let places = try #require(model.hiding).covered.map(\.place)
      #expect(places.contains { $0.mark == typed.id } && places.contains { $0.mark == nil })
      model.hideWhatWasFound()
      for place in places {
        let marks = try #require(model.page(place.page)).marks.filter(\.isBlackout).map(\.frame)
        for area in place.areas {
          let wanted = place.mark == nil ? Cover.over(area, text: nil).area : area
          #expect(marks.contains { $0.isNear(wanted, within: 0.001) }, "\(place.text)")
        }
      }
    }
  }
}
