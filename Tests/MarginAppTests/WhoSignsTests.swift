import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing
import os

@testable import MarginApp

/// Names of two and three strokes, which nobody takes for the first one.
@MainActor private func made(_ strokes: Int) -> StoredSignature {
  StoredSignature(strokes: Array(Writing.signature.strokes.prefix(strokes)))
}

/// Reads like the app, and can be made to wait for one page, as on a long scan.
private struct HeldForms: FormReading {
  final class Hold: Sendable {
    private let page = OSAllocatedUnfairLock<Int?>(initialState: nil)
    func hold(_ index: Int?) { page.withLock { $0 = index } }
    func isHeld(_ index: Int) -> Bool { page.withLock { $0 == index } }
  }
  let hold: Hold
  private let finder = FormFinder()

  init(_ hold: Hold) { self.hold = hold }

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    while let (_, index) = page.source, hold.isHeld(index) { try await Task.sleep(for: .milliseconds(5)) }
    return try await finder.read(page, isAsked: isAsked)
  }
  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? { nil }
}

/// Whoever comes second doesn't sign with the first one's name: two people at one Mac, with the pointer and the keys.
@MainActor
private struct Lease {
  let hand: Hand
  var model: DocumentModel { hand.model }
  var lines: [(place: BlankPlace, blank: FormBlank)] { model.allBlanks.filter { $0.blank.kind == .signature } }

  enum Names { case printed, typed }

  /// Nora and Lena rent together, and both sign on each of two pages. Their names are printed at the lines, or go in
  /// blanks under them.
  static func paper(_ names: Names) -> Data {
    if names == .printed { return Papers.flatmates() }
    return printed(
      (0..<2).map { number in
        { page in
          page.write(number == 0 ? "House rules" : "Lease", 54, 80, 22)
          page.text(110)
          for y in [CGFloat(300), 420] {
            page.row("Signature", y)
            page.row("Print name", y + 34)
          }
        }
      })
  }

  /// Every page has one line that names nobody.
  static func bare() -> Data { Papers.unnamed() }

  static func open(
    _ paper: Data, details: [DetailKind: String] = [:], signatures: [StoredSignature] = [Writing.signature],
    size: CGSize = Hand.usualSize, hasBlanks: Bool = true, hold: HeldForms.Hold? = nil,
    _ work: @escaping @MainActor (Lease) throws -> Void
  ) async throws {
    try await Desk.onRunLoop {
      var engines = Engines.real(Keeper(WorkInMemory(details: details, signatures: signatures)))
      if let hold { engines.forms = HeldForms(hold) }
      let hand = Hand(engines: engines, size: size)
      defer { hand.close() }
      let file = FileManager.default.temporaryDirectory.appending(path: "who-\(UUID().uuidString).pdf")
      try paper.write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      #expect(hand.open(file))
      hand.model.askForBlanks()
      #expect(hand.wait(20) { hand.model.lookedThrough.isEmpty && hand.model.allBlanks.isEmpty != hasBlanks })
      hand.settle(0.1)
      try work(Lease(hand: hand))
    }
  }

  var asks: Bool { hand.frame(of: "Draw another") != nil }
  /// Asks for the first moment too, when the sheet is still on its way.
  func isAsked() -> Bool { hand.wait(2) { asks } }

  /// Why it asks.
  var reason: String? {
    if case .whoSigns(let question) = model.sheet { model.words(for: question.reason) } else { nil }
  }

  /// How many strokes the name on a line has: 7 is Nora, 2 is Lena, 3 is Sam. 0 is nobody.
  func who(_ line: Int) -> Int { model.signature(on: lines[line].place)?.nameWritten?.strokes.count ?? 0 }
  var everybody: [Int] { lines.indices.map(who) }

  /// Clicks right on a line, with nothing in hand that would choose something.
  ///
  /// - Parameter keepsTool: With Sign still in hand.
  func click(_ line: Int, keepsTool: Bool = false) {
    let (place, blank) = lines[line]
    if !keepsTool {
      hand.press(.escape)
      model.choose(nil)
    }
    hand.desk.reveal(place.page, blank.area, isGentle: false)
    hand.waitUntilSharp()
    let page = model.packet.index(of: place.page) ?? 0
    hand.click(hand.onPage(page, blank.area.midX, 792 - blank.area.midY))
    hand.settle(0.1)
  }

  /// The date beside each line that has one.
  var dates: [String?] {
    model.allBlanks.filter { $0.blank.date != nil }.map { model.answer(in: $0.place)?.answer?.value }
  }

  /// Signs a line with one of the kept signatures, as if somebody had said so.
  func sign(_ line: Int, strokes: Int) {
    guard let id = model.person.signatures.first(where: { $0.strokes.count == strokes })?.id else { return }
    model.sign(lines[line].place, with: id)
    hand.settle(0.1)
  }

  /// The page of a line is still to be looked through, as when a long document has only just been opened again.
  func isUnread(_ line: Int) {
    let page = lines[line].place.page
    model.lookedThrough.insert(page)
    model.blanks[page] = nil
  }

  func undo() {
    hand.command("z")
    hand.settle(0.1)
  }
  func redo() {
    hand.command("z", .shift)
    hand.settle(0.1)
  }
}

private let lenas = [CGPoint(x: 160, y: 176), CGPoint(x: 220, y: 90), CGPoint(x: 300, y: 178), CGPoint(x: 420, y: 150)]
private let lenasName = [
  (0...40).map { step -> CGPoint in
    let (part, t) = (min(step / 14, 2), CGFloat(step % 14) / 14)
    return CGPoint(
      x: lenas[part].x + (lenas[part + 1].x - lenas[part].x) * t,
      y: lenas[part].y + (lenas[part + 1].y - lenas[part].y) * t)
  },
  (0...12).map { CGPoint(x: 430 + CGFloat($0) * 6, y: 160 - CGFloat($0 % 3) * 5) },
]

extension WindowTests {
  @Test(
    "Two flatmates take turns: Lena is asked once, draws her name, and from then on each click signs with the right one"
  )
  func takingTurns() async throws {
    try await Lease.open(Lease.paper(.printed)) { lease in
      let hand = lease.hand
      try #require(lease.lines.count == 4 && lease.lines[1].blank.signer?.names == ["Lena Novak"])
      lease.click(0)
      #expect(lease.everybody == [7, 0, 0, 0] && !lease.asks, "with one signature and no doubt a click signs")

      lease.click(1)
      #expect(lease.isAsked() && lease.everybody == [7, 0, 0, 0], "nobody signs for Lena")
      #expect(hand.frame(of: "Signature, at Nora Ellis, page 1") != nil)
      #expect(hand.press("Draw another"))
      hand.write(lenasName)
      #expect(hand.press("Sign with this"))
      #expect(hand.wait { lease.who(1) == 2 } && lease.model.sheet == nil)
      #expect(lease.model.signatureCount == 2)

      // They take turns, and nobody is asked again.
      lease.click(2)
      #expect(!lease.asks && lease.everybody == [7, 2, 7, 0])
      lease.click(3)
      #expect(!lease.asks && lease.everybody == [7, 2, 7, 2])
    }
  }

  @Test("The same with names that were typed into the form")
  func takingTurnsWithTypedNames() async throws {
    try await Lease.open(Lease.paper(.typed), signatures: [made(2), Writing.signature]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      let names = model.allBlanks.filter { $0.blank.kind != .signature }
      try #require(lease.lines.count == 4 && names.count == 4)
      for (index, name) in ["Nora Ellis", "Lena Novak", "Nora Ellis", "Lena Novak"].enumerated() {
        model.goToBlank(names[index].place)
        hand.type(name)
      }
      hand.press(.escape)
      #expect(model.linesToSign.isEmpty, "two people have typed their names")
      model.person.prefer(model.person.signatures.first { $0.strokes.count == 7 }!.id)
      lease.click(0)
      #expect(lease.everybody == [7, 0, 0, 0])
      lease.click(1)
      #expect(lease.isAsked() && lease.everybody == [7, 0, 0, 0])
      #expect(hand.frame(of: "Signature, at Nora Ellis, page 1") != nil)
      #expect(hand.press("Signature, not in this document yet"))
      #expect(hand.wait { lease.who(1) == 2 } && model.sheet == nil)
      lease.click(2)
      lease.click(3)
      #expect(lease.everybody == [7, 2, 7, 2] && !lease.asks)
    }
  }

  @Test("The name in Yours that isn't the one at the line is a reason to ask, before anybody has signed")
  func nameInYoursIsAnother() async throws {
    try await Lease.open(Lease.paper(.printed), details: [.name: "Ms N. Ellis"]) { lease in
      lease.click(1)
      #expect(lease.isAsked() && lease.everybody == [0, 0, 0, 0])
      #expect(lease.hand.press("Cancel"))
      lease.click(0)
      #expect(lease.everybody == [7, 0, 0, 0] && !lease.asks, "Ellis is one word in common")
    }
  }

  @Test("Somebody alone with one signature is never asked on a paper that names nobody")
  func aloneOnABarePaper() async throws {
    try await Lease.open(Lease.bare(), details: [.name: "Nora Ellis"]) { lease in
      try #require(lease.lines.count == 3)
      for line in 0..<3 {
        lease.click(line)
        #expect(!lease.asks && lease.who(line) == 7)
      }
    }
  }

  @Test("One person with two signatures of their own is asked at most once for a name")
  func twoSignaturesOfOnePerson() async throws {
    try await Lease.open(Lease.paper(.printed), signatures: [Writing.signature, made(3)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      hand.press(.escape)
      // She takes the other one from now on.
      hand.command("3")
      hand.settle(0.4)
      #expect(hand.press("Another signature…"))
      hand.settle(0.4)
      #expect(hand.press("Signature 2") && model.sheet == nil)
      lease.click(2, keepsTool: true)
      #expect(!lease.asks && lease.who(2) == 3, "it is the one she has just taken, and her name")
      // For Lena, whom she signs for, she is asked once.
      lease.click(1)
      #expect(lease.isAsked() && hand.press("Signature, at Nora Ellis, page 2"))
      #expect(hand.wait { lease.who(1) == 3 })
      lease.click(3)
      #expect(!lease.asks && lease.who(3) == 3)
    }
  }

  /// How a signature that was taken in hand is put down again without having signed.
  enum PutDown: CaseIterable { case not, escape, anotherTool, fromYours, unanswered, unansweredWithSign }

  @Test(
    "A signature that was taken in hand goes before the one at a name only until it is put down",
    arguments: PutDown.allCases, [true, false])
  func putDownAgain(_ way: PutDown, _ isAll: Bool) async throws {
    // The first line that is signed all at once is asked about for other reasons while Sign is in hand.
    if way == .not, isAll { return }
    let (nora, lena) = (Writing.signature, made(2))
    try await Lease.open(Lease.paper(.printed), details: [.name: "Nora Ellis"], signatures: [nora, lena]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      #expect(lease.everybody == [7, 0, 0, 0])
      hand.press(.escape)
      let hers = try #require(model.savedThings.first { $0.id.hasSuffix(lena.id.uuidString) }?.id)
      switch way {
      case .not, .escape, .anotherTool:
        hand.command("3")
        #expect(hand.wait { hand.frame(of: "Another signature…") != nil } && hand.press("Another signature…"))
        hand.settle(0.4)
        #expect(hand.press("Signature 2") && model.sheet == nil && model.tool == .sign)
      case .fromYours:
        model.takeSaved(hers)
        #expect(model.carried == hers)
      case .unanswered, .unansweredWithSign:
        if way == .unansweredWithSign { desk(hand, takes: .sign) }
        // She puts it on her own line, is asked, and thinks better of it.
        model.takeSaved(hers)
        let line = lease.lines[1]
        lease.click(1, keepsTool: true)
        #expect(lease.isAsked() && hand.press("Cancel"), "\(line.place)")
        model.endTyping()
      }
      if way == .escape || way == .fromYours { hand.press(.escape) }
      if way == .anotherTool {
        desk(hand, takes: .draw)
        desk(hand, takes: .sign)
      }
      #expect(model.carried == nil && model.nextSignature?.count == 2)
      if isAll {
        model.signAll()
        #expect(hand.wait { !model.isWalking })
      } else {
        lease.click(2, keepsTool: true)
      }
      hand.settle(0.2)
      #expect(lease.who(2) != 2 || way == .not, "Lena doesn't sign for Nora")
      if !isAll { #expect(lease.who(2) == (way == .not ? 2 : 7)) }
    }
  }

  @Test(
    "One from Yours that is carried is meant whatever was in hand before, also with the keys", arguments: [true, false])
  func signingWithTheKeys(hadSign: Bool) async throws {
    let (nora, lena) = (Writing.signature, made(2))
    try await Lease.open(Lease.paper(.printed), details: [.name: "Nora Ellis"], signatures: [nora, lena]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      hand.press(.escape)
      model.choose(hadSign ? .sign : nil)
      hand.settle(0.2)
      model.takeSaved(try #require(model.savedThings.first { $0.id.hasSuffix(lena.id.uuidString) }?.id))
      for _ in 0..<12 where model.activeBlank != lease.lines[2].place {
        hand.press(.tab)
        hand.settle(0.1)
      }
      try #require(model.activeBlank == lease.lines[2].place)
      hand.key(" ", code: 49)
      hand.settle(0.3)
      #expect(lease.who(2) == 2, "\(lease.everybody)")
    }
  }

  @MainActor private func desk(_ hand: Hand, takes tool: ToolbarTool) {
    hand.model.press(tool)
    hand.settle(0.1)
  }

  @Test("In the question Return does nothing until a row is lit, and Escape signs nothing", arguments: [false, true])
  func returnInTheQuestion(isHeld: Bool) async throws {
    try await Lease.open(Lease.paper(.printed), signatures: [Writing.signature, made(2)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked())
      hand.settle(0.4)
      for _ in 0..<6 { hand.press(.enter, isHeld: isHeld) }
      hand.key(" ", code: 49)
      #expect(lease.asks && lease.everybody == [7, 0, 0, 0], "nobody signs by pressing on")
      hand.press(.escape)
      #expect(hand.wait { model.sheet == nil } && lease.everybody == [7, 0, 0, 0])

      lease.click(1)
      #expect(lease.isAsked())
      hand.settle(0.4)
      hand.press(.down)
      hand.press(.down)
      hand.press(.down)
      hand.press(.up)
      hand.press(.down)
      hand.press(.enter)
      #expect(hand.wait { lease.who(1) == 2 } && model.sheet == nil, "the second row was lit")
    }
  }

  @Test("The second press of the double click that opened the question chooses nothing")
  func doubleClickOnTheLine() async throws {
    try await Lease.open(Lease.paper(.printed)) { lease in
      lease.click(0)
      let (hand, line) = (lease.hand, lease.lines[1])
      hand.press(.escape)
      hand.settle(0.6)
      // Where the row will be.
      hand.scroll(hand.onPage(0, 0, 792 - line.blank.area.midY).y - hand.window.frame.height / 2)
      hand.waitUntilSharp()
      hand.click(hand.onPage(0, line.blank.area.midX, 792 - line.blank.area.midY), clicks: 2)
      #expect(lease.isAsked() && lease.everybody == [7, 0, 0, 0])
    }
  }

  @Test("Undo takes back the signature and what was chosen for it in one step, and Redo brings both back")
  func undoOfAnAnswer() async throws {
    try await Lease.open(Lease.paper(.printed), signatures: [Writing.signature, made(2)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked() && hand.press("Signature, not in this document yet"))
      #expect(hand.wait { lease.who(1) == 2 } && model.nextSignature?.count == 2)
      hand.settle(0.3)
      lease.undo()
      #expect(lease.everybody == [7, 0, 0, 0] && model.nextSignature?.count == 7)
      lease.click(3)
      #expect(lease.isAsked(), "nothing is left of the answer")
      #expect(hand.press("Cancel"))
      lease.redo()
      #expect(lease.everybody == [7, 2, 0, 0] && model.nextSignature?.count == 2)
      lease.click(3)
      #expect(!lease.asks && lease.who(3) == 2)
    }
  }

  @Test("Sign all signs with the name that stands there already, and asks if it can only be somebody else's")
  func signingAllAfterwards() async throws {
    let paper = printed(
      (0..<3).map { number in
        { page in
          page.write("Part \(number + 1)", 54, 80, 22)
          page.text(110)
          for (x, name) in [(CGFloat(54), "Nora Ellis"), (330, "Lena Novak")] where number == 0 || x < 100 {
            page.line(x, 300, 220)
            page.write("Signature of tenant", x, 312, 9)
            page.write(name, x, 325, 9)
          }
        }
      })
    try await Lease.open(paper, details: [.name: "Nora Ellis"], signatures: [Writing.signature, made(2)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      try #require(lease.lines.count == 4)
      // Lena is first. Then the button offers Nora's lines, and Lena's signature is the one in use.
      lease.click(1)
      #expect(lease.isAsked())
      hand.settle(0.3)
      hand.press(.down)
      hand.press(.down)
      hand.press(.enter)
      #expect(hand.wait { lease.everybody == [0, 2, 0, 0] })
      hand.press(.escape)
      #expect(model.linesToSign.count == 3)
      model.take(.sign)
      model.hurry()
      #expect(lease.isAsked() && lease.everybody == [0, 2, 0, 0], "never simply the one in use")
      #expect(hand.press("Signature, not in this document yet"))
      model.hurry()
      #expect(hand.wait { lease.everybody == [7, 2, 7, 7] })
      hand.settle(0.3)
      lease.undo()
      #expect(lease.everybody == [0, 2, 0, 0] && model.nextSignature?.count == 2)
    }
  }

  @Test(
    "Whoever answers for all signs every line of theirs with their own signature, and dates none of somebody else's")
  func answeringForAll() async throws {
    let paper = printed([
      { page in
        page.write("Lease", 54, 80, 22)
        page.text(110)
        for (y, name) in [(CGFloat(300), "Nora Ellis"), (420, "Lena Novak")] {
          for (x, width, text) in [(CGFloat(54), CGFloat(260), "Signature of tenant"), (370, 150, "Date")] {
            page.line(x, y, width)
            page.write(text, x, y + 12, 9)
          }
          page.write(name, 54, y + 25, 9)
        }
      },
      { page in
        page.write("House rules", 54, 80, 22)
        page.text(110)
        page.line(54, 300, 260)
        page.write("Signature of tenant", 54, 312, 9)
      },
    ])
    try await Lease.open(paper, details: [.name: "Nora Ellis"], signatures: [Writing.signature, made(2)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      try #require(lease.lines.count == 3 && lease.dates.count == 2)
      // Lena signs and leaves her date empty. Nora is next, and her line is the only one that names her.
      lease.sign(1, strokes: 2)
      hand.press(.escape)
      model.take(.sign)
      model.hurry()
      #expect(lease.isAsked() && lease.reason == "The line says Nora Ellis.")
      #expect(hand.press("Signature, not in this document yet"))
      model.hurry()
      #expect(hand.wait { lease.everybody == [7, 2, 7] }, "\(lease.everybody)")
      #expect(lease.dates[0] != nil && lease.dates[1] == nil, "only Lena can say when she signed: \(lease.dates)")
      #expect(model.nextSignature?.count == 7, "Nora is here now")
      hand.settle(0.3)
      lease.undo()
      #expect(lease.everybody == [0, 2, 0] && model.nextSignature?.count == 2)
      lease.redo()
      #expect(lease.everybody == [7, 2, 7] && model.nextSignature?.count == 7)
    }
  }

  @Test("A line where another signature stands at that name already keeps it when somebody answers for all")
  func answeringForAllBesideAnotherName() async throws {
    let paper = printed(
      (0..<3).map { number in
        { page in
          page.write("Part \(number + 1)", 54, 80, 22)
          page.text(110)
          page.line(54, 300, 260)
          page.write("Signature of tenant", 54, 312, 9)
          if number < 2 { page.write("Lena Novak", 54, 325, 9) }
        }
      })
    try await Lease.open(paper, signatures: [Writing.signature, made(2)]) { lease in
      let model = lease.model
      try #require(lease.lines.count == 3)
      lease.sign(0, strokes: 2)
      let nora = try #require(model.person.signatures.first { $0.strokes.count == 7 }?.id)
      let standing = model.standing()
      #expect(
        model.signatureNamed(at: lease.lines[1].place, besides: nora, standing)
          == model.person.signatures.first { $0.strokes.count == 2 }?.id)
      #expect(model.signatureNamed(at: lease.lines[2].place, besides: nora, standing) == nil)
      model.signAll(with: nora)
      model.hurry()
      #expect(lease.everybody == [2, 2, 7], "\(lease.everybody)")
      #expect(model.nextSignature?.count == 7)
    }
  }

  @Test("In the lease with three tenants everybody but the first is asked, and the reason says why")
  func threeTenants() async throws {
    try await Lease.open(Papers.threeTenants(), signatures: [Writing.signature, made(2), made(3)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      try #require(lease.lines.count == 5)
      #expect(Set(lease.lines[2...].map(\.blank.signer?.group)).count == 1 && lease.lines[2].blank.signer?.group != nil)
      lease.click(2)
      #expect(lease.everybody == [0, 0, 7, 0, 0] && !lease.asks)
      // The flatmate, right under her.
      lease.click(3)
      #expect(lease.isAsked() && lease.everybody == [0, 0, 7, 0, 0])
      #expect(lease.reason == "You signed the line above with this one.")
      // Whoever says that it is the same person once more has said so, and is asked for the third line again.
      #expect(hand.press("Signature, at Tenant, page 1"))
      #expect(hand.wait { lease.everybody == [0, 0, 7, 7, 0] })
      lease.click(4)
      #expect(lease.isAsked() && lease.reason == "You signed the line above with this one.")
      #expect(hand.press("Cancel"))
      hand.settle(0.3)
      lease.undo()
      lease.undo()
      #expect(lease.everybody == [0, 0, 0, 0, 0])
      lease.click(3)
      lease.click(2)
      #expect(lease.isAsked() && lease.reason == "You signed the line below with this one.")
      #expect(hand.press("Cancel"))
      // And the landlord.
      hand.settle(0.3)
      lease.click(1)
      #expect(
        lease.isAsked() && lease.reason == "This line is for the Landlord. The one you signed last is the Tenant’s.")
      hand.settle(0.4)
      hand.press(.down)
      hand.press(.down)
      hand.press(.enter)
      #expect(hand.wait { lease.everybody == [0, 2, 0, 7, 0] })
      // Another tenant, with the landlord's signature in use. The first one can have signed only for herself.
      lease.click(4)
      #expect(lease.isAsked() && lease.everybody == [0, 2, 0, 7, 0] && model.linesToSign.isEmpty)
    }
  }

  @Test("Beside each other it is asked as well, and never on the next page")
  func twoTenantsBesideEachOther() async throws {
    try await Lease.open(Papers.shared(["Tenant", "Tenant"])) { lease in
      try #require(lease.lines.count == 5)
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked() && lease.reason == "You signed the line beside it with this one.")
      #expect(lease.hand.press("Cancel"))
      lease.hand.settle(0.3)
      lease.click(2)
      #expect(!lease.asks && lease.everybody == [7, 0, 7, 0, 0])
    }
  }

  @Test("One parent who signs for three things under three headings is never asked")
  func oneParentThreeTimes() async throws {
    let camp = printed([
      { page in
        page.write("Summer week at the lake", 54, 80, 22)
        for (index, head) in ["Photo Consent", "Medical Treatment", "House Rules"].enumerated() {
          let y = 160 + CGFloat(index) * 94
          page.write(head, 54, y, 10, bold: true)
          page.write("I agree to this for the whole week.", 54, y + 16)
          page.line(54, y + 46, 260)
          page.write("Parent\u{2019}s signature", 54, y + 58, 9)
        }
      }
    ])
    try await Lease.open(camp) { lease in
      try #require(lease.lines.count == 3 && lease.lines.allSatisfy { $0.blank.signer?.party == "Parent" })
      for line in 0..<3 {
        lease.click(line)
        #expect(!lease.asks && lease.who(line) == 7)
      }
    }
  }

  @Test("A couple of one last name is two people, printed and typed")
  func couple() async throws {
    try await Lease.open(Papers.flatmates(["Nora Ellis", "Tom Ellis"]), details: [.name: "Nora Ellis"]) { lease in
      let model = lease.model
      try #require(lease.lines.count == 4)
      #expect(
        model.linesToSign.map(\.blank) == [0, 2].map { lease.lines[$0].place.blank }, "her own lines, offered as before"
      )
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked() && lease.everybody == [7, 0, 0, 0] && lease.reason == "The line says Tom Ellis.")
      #expect(lease.hand.press("Cancel"))
      lease.hand.settle(0.3)
      #expect(model.linesToSign == [lease.lines[2].place])
      model.take(.sign)
      model.hurry()
      #expect(lease.everybody == [7, 0, 7, 0])
    }
  }

  @Test("An initial is enough not to ask after a click, and too little to be signed along")
  func initial() async throws {
    try await Lease.open(Papers.flatmates(["Nora Ellis", "N. Ellis"]), details: [.name: "Nora Ellis"]) { lease in
      try #require(lease.lines.count == 4)
      #expect(lease.model.linesToSign.map(\.blank) == [0, 2].map { lease.lines[$0].place.blank })
      lease.click(0)
      lease.click(1)
      #expect(!lease.asks && lease.everybody == [7, 7, 0, 0])
      #expect(!lease.model.linesToSign.contains(lease.lines[3].place))
    }
  }

  @Test(
    "Lines with only Tenant under each of them are signed by a click, and not typed in",
    arguments: [nil, "Signed by the parties:"])
  func tenantsUnderEachOther(says: String?) async throws {
    try await Lease.open(Papers.tenantsUnderEachOther(says: says)) { lease in
      try #require(lease.lines.compactMap(\.blank.signer?.party) == ["Landlord", "Tenant", "Tenant", "Tenant"])
      #expect(lease.model.allBlanks.count == 4)
      lease.click(1)
      #expect(lease.everybody == [0, 7, 0, 0] && lease.model.typing == nil)
      lease.click(2)
      #expect(lease.isAsked() && lease.everybody == [0, 7, 0, 0])
    }
  }

  @Test("A line is asked about however it is signed: with Space, from Yours, and with Sign in hand")
  func everyWayToSign() async throws {
    try await Lease.open(Lease.paper(.printed)) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      hand.press(.escape)
      model.goToBlank(lease.lines[1].place)
      hand.key(" ", code: 49)
      #expect(lease.isAsked())
      hand.press(.escape)
      #expect(hand.wait { model.sheet == nil })
      let thing = try #require(model.savedThings.first { $0.isSignature })
      model.takeSaved(thing.id)
      if model.sheet == nil { #expect(model.putDownCarried(in: lease.lines[1].place)) }
      #expect(lease.isAsked())
      hand.press(.escape)
      #expect(hand.wait { model.sheet == nil })
      model.goToBlank(lease.lines[1].place)
      hand.command("3")
      let area = lease.lines[1].blank.area
      hand.click(hand.onPage(0, area.midX, 792 - area.midY))
      #expect(lease.isAsked() && lease.everybody == [7, 0, 0, 0])
    }
  }

  @Test("A signature that would stand on somebody's line is asked about, from wherever it was put down")
  func besideTheLine() async throws {
    try await Lease.open(Lease.paper(.printed), details: [.name: "Nora Ellis"]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      hand.press(.escape)
      let area = lease.lines[1].blank.area
      let thing = try #require(model.savedThings.first { $0.isSignature })
      // Under the pointer: the printed name, the line, and what is right over it.
      for up in stride(from: CGFloat(-20), through: 44, by: 8) {
        for isFromYours in [true, false] {
          if isFromYours { model.takeSaved(thing.id) } else { model.choose(.sign) }
          hand.click(hand.onPage(0, area.midX, 792 - area.minY - up))
          let isOnLine = lease.who(1) != 0
          #expect(!isOnLine, "\(isFromYours ? "from Yours" : "with Sign"), \(up) over the line")
          if model.sheet != nil {
            hand.press(.escape)
            #expect(hand.wait { model.sheet == nil })
          }
          while model.packet.pages[0].marks.count > 1 { model.undo() }
          model.choose(nil)
        }
      }
      // By hand, a little over her line.
      model.takeSaved(thing.id)
      hand.click(hand.onPage(0, area.midX, 792 - area.minY - 34))
      #expect(lease.isAsked() && lease.reason == "The line says Lena Novak." && lease.everybody == [7, 0, 0, 0])
      #expect(hand.press("Cancel"))
      // Her own second line takes it, and there it stands like any other.
      hand.settle(0.3)
      hand.press(.escape)
      let own = lease.lines[2]
      hand.desk.reveal(own.place.page, own.blank.area, isGentle: false)
      hand.waitUntilSharp()
      model.takeSaved(thing.id)
      hand.click(hand.onPage(1, own.blank.area.midX, 792 - own.blank.area.minY - 34))
      #expect(hand.wait { lease.everybody == [7, 0, 7, 0] } && !lease.asks, "\(lease.everybody)")
    }
  }

  @Test(
    "Somebody alone with their name in Yours signs an ordinary form with one click",
    arguments: [
      ["", "Primary Account Holder Signature"], ["", "Responsible Party Signature"],
      ["", "Signature (Block Capitals)"],
      ["Photo Consent", "Signature"], ["House Rules", "Signature"], ["Direct Debit", "Signature"],
    ])
  func aloneOnAnOrdinaryForm(words: [String]) async throws {
    let paper = printed([
      { page in
        page.write("Riverside Pool", 54, 80, 22)
        page.text(110)
        page.write(words[0], 54, 260, 11, bold: true)
        page.line(54, 300, 260)
        page.write(words[1], 54, 313, 9)
      }
    ])
    try await Lease.open(paper, details: [.name: "Nora Ellis"]) { lease in
      try #require(lease.lines.count == 1)
      lease.click(0)
      #expect(!lease.asks && lease.everybody == [7], "\(lease.reason ?? "")")
    }
  }

  @Test("Two lines whose own words say that two people sign are asked about, also if nobody has heard of them")
  func captionsOfTwo() async throws {
    let pairs = [
      ("Tenant Signature", "Landlord/Agent Signature"), ("Tenant Signature", "Property Manager Signature"),
      ("Patient Signature", "Physician Signature"), ("Employee Signature", "Supervisor Signature"),
      ("Student Signature", "Teacher Signature"), ("Client Signature", "Attorney Signature"),
      ("Taxpayer Signature", "Spouse Signature"), ("Your signature", "Spouse\u{2019}s signature"),
      ("Buyer Signature", "Broker Signature"), ("Applicant Signature", "Notary Public Signature"),
      ("Contractor Signature", "Company Representative Signature"), ("Borrower Signature", "Loan Officer Signature"),
      ("Tenant Signature", "Landlord Signature"),
    ]
    // One person signs both, or nobody can tell.
    let alike = [
      ("Signature", "Your signature"),
      ("Signature", "Spouse\u{2019}s signature"),
      ("Owner Signature", "Vehicle Owner Signature"), ("Signature for swimming", "Signature for photos"),
      ("Cardholder Signature", "Card Holder Signature"),
    ]
    let paper = printed(
      (pairs + alike).map { pair in
        { page in
          page.write("Agreement", 54, 80, 22)
          page.text(110)
          for (y, words) in [(CGFloat(300), pair.0), (400, pair.1)] {
            page.line(54, y, 260)
            page.write(words, 54, y + 12, 9)
          }
        }
      })
    try await Lease.open(paper) { lease in
      let model = lease.model
      try #require(lease.lines.count == 2 * (pairs + alike).count)
      for (index, pair) in (pairs + alike).enumerated() {
        let (one, other) = (lease.lines[2 * index].place, lease.lines[2 * index + 1].place)
        for (first, second) in [(one, other), (other, one)] {
          model.sign(.blank(first))
          try #require(model.signature(on: first) != nil, "\(pair)")
          let along = model.linesToSign
          model.sign(.blank(second))
          #expect((model.signature(on: second) == nil) == (index < pairs.count), "\(pair): \(lease.reason ?? "signed")")
          #expect(!along.contains(second) || index >= pairs.count, "\(pair) is never signed along")
          model.sheet = nil
          while model.packet.canUndo { model.undo() }
        }
      }
      // What it says.
      model.sign(.blank(lease.lines[0].place))
      model.sign(.blank(lease.lines[1].place))
      #expect(lease.reason == "This line is for the Landlord or Agent. The one you signed last is the Tenant\u{2019}s.")
      model.sheet = nil
      model.undo()
      model.sign(.blank(lease.lines[14].place))
      model.sign(.blank(lease.lines[15].place))
      #expect(lease.reason == "The line says Spouse.")
    }
  }

  @Test("Words that name no known party are enough to ask, and too little to take another signature by itself")
  func takingTurnsWithWords() async throws {
    let paper = printed(
      (0..<2).map { number in
        { page in
          page.write("Part \(number + 1)", 54, 80, 22)
          page.text(110)
          for (y, words) in [(CGFloat(300), "Patient Signature"), (400, "Physician Signature")] {
            page.line(54, y, 260)
            page.write(words, 54, y + 12, 9)
          }
        }
      })
    try await Lease.open(paper, signatures: [Writing.signature, made(2)]) { lease in
      try #require(lease.lines.count == 4)
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked() && lease.hand.press("Signature, not in this document yet"))
      #expect(lease.hand.wait { lease.everybody == [7, 2, 0, 0] })
      lease.click(2)
      #expect(!lease.asks && lease.everybody == [7, 2, 7, 0], "a patient is a party")
      lease.click(3)
      #expect(lease.isAsked() && lease.everybody == [7, 2, 7, 0])
      #expect(lease.hand.press("Signature, at Physician, page 1"))
      #expect(lease.hand.wait { lease.everybody == [7, 2, 7, 2] })
    }
  }

  @Test("Names in the headings over two lines are two people, and a heading alone is held against nobody")
  func namesInHeadings() async throws {
    let paper = printed([
      { page in
        page.write("Lease", 54, 80, 22)
        page.text(110)
        for (y, name) in [(CGFloat(300), "Tenant: Nora Ellis"), (400, "Tenant: Lena Novak")] {
          page.write(name, 54, y - 34, 10, bold: true)
          page.row("Signature", y)
        }
      }
    ])
    try await Lease.open(paper, details: [.name: "Sam Reed"]) { lease in
      try #require(lease.lines.count == 2)
      lease.click(0)
      #expect(!lease.asks && lease.everybody == [7, 0])
      lease.click(1)
      #expect(lease.isAsked() && lease.everybody == [7, 0] && lease.reason == "The line says Lena Novak.")
    }
  }

  @Test("Undo of a deletion brings a signature back, and not whoever it belongs to")
  func undoOfADeletion() async throws {
    try await Lease.open(Lease.paper(.printed), signatures: [Writing.signature, made(2)]) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      lease.sign(1, strokes: 2)
      hand.press(.escape)
      lease.click(2)
      #expect(lease.everybody == [7, 2, 7, 0] && model.nextSignature?.count == 7, "Nora is here again")
      model.select(try #require(model.signature(on: lease.lines[1].place)).id)
      model.deleteSelected()
      #expect(lease.everybody == [7, 0, 7, 0] && model.nextSignature?.count == 7)
      lease.undo()
      #expect(lease.everybody == [7, 2, 7, 0] && model.nextSignature?.count == 7, "it was only a deletion")
      lease.redo()
      #expect(lease.everybody == [7, 0, 7, 0] && model.nextSignature?.count == 7)
      // Back to the step in which Lena was chosen, and that one too.
      for _ in 0..<2 { lease.undo() }
      #expect(lease.everybody == [7, 2, 0, 0] && model.nextSignature?.count == 2, "Nora's choice is undone")
      lease.undo()
      #expect(lease.everybody == [7, 0, 0, 0] && model.nextSignature?.count == 7)
      lease.redo()
      #expect(lease.everybody == [7, 2, 0, 0] && model.nextSignature?.count == 2)
    }
  }

  @Test("A signed page that is still to be read is read before a line is signed, and the click isn't lost")
  func unreadPage() async throws {
    let paper = printed(
      ["Landlord", "Tenant", "Landlord"].map { side in
        { page in
          page.write("Lease", 54, 80, 22)
          page.text(110)
          page.line(54, 300, 260)
          page.write("Signature of \(side.lowercased())", 54, 312, 9)
        }
      })
    let hold = HeldForms.Hold()
    try await Lease.open(paper, hold: hold) { lease in
      let (hand, model) = (lease.hand, lease.model)
      try #require(lease.lines.count == 3)
      let all = lease.lines.map(\.place)
      model.sign(.blank(all[0]))
      hand.press(.escape)
      #expect(model.signature(on: all[0]) != nil)

      // It is read in no time. Somebody else signs there.
      hold.hold(0)
      lease.isUnread(0)
      model.sign(.blank(all[1]))
      #expect(model.sheet == nil && model.signature(on: all[1]) == nil && model.activeBlank == all[1])
      hold.hold(nil)
      #expect(lease.isAsked() && model.signature(on: all[1]) == nil)
      #expect(lease.reason == "This line is for the Tenant. The one you signed last is the Landlord\u{2019}s.")
      #expect(hand.press("Cancel"))
      #expect(hand.wait { model.sheet == nil })

      // The same person signs there, so the click signs by itself as soon as that is known.
      hold.hold(0)
      lease.isUnread(0)
      model.sign(.blank(all[2]))
      hand.settle(0.2)
      #expect(model.sheet == nil && model.signature(on: all[2]) == nil)
      hold.hold(nil)
      #expect(hand.wait { model.signature(on: all[2]) != nil } && model.sheet == nil)
      model.undo()

      // It takes too long. Nobody signs in the dark.
      hold.hold(0)
      lease.isUnread(0)
      model.sign(.blank(all[1]))
      #expect(hand.wait(10) { lease.asks } && model.signature(on: all[1]) == nil)
      #expect(lease.reason == "Page 1 is signed already, and margin. is still reading it.")
      #expect(hand.press("Signature, on page 1"))
      #expect(hand.wait { model.signature(on: all[1]) != nil })
      hold.hold(nil)
    }
  }

  @Test("The pointer lights a row once it moves, and not because the sheet opened under it")
  func pointerInTheQuestion() async throws {
    try await Lease.open(Lease.paper(.printed), signatures: [Writing.signature, made(2)]) { lease in
      let hand = lease.hand
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked())
      hand.settle(0.5)
      let row = try #require(hand.frame(of: "Signature, not in this document yet"))
      #expect(row.width > 600 && row.height > 71)
      hand.point(at: CGPoint(x: row.midX, y: row.midY))
      hand.press(.enter)
      #expect(lease.asks && lease.who(1) == 0, "it has only come to rest there")
      hand.point(at: CGPoint(x: row.midX + 40, y: row.midY + 4))
      hand.press(.enter)
      #expect(hand.wait { lease.everybody == [7, 2, 0, 0] }, "now it was moved, and the row is lit")
    }
  }

  @Test(
    "Another signature… and Draw another lead to the same pad, which says what its button does",
    arguments: [false, true])
  func wordsOnThePad(isSmall: Bool) async throws {
    try await Lease.open(Lease.paper(.printed), size: isSmall ? Measure.smallestWindow : Hand.usualSize) { lease in
      let (hand, model) = (lease.hand, lease.model)
      lease.click(0)
      lease.click(1)
      #expect(lease.isAsked() && hand.press("Draw another"))
      #expect(hand.wait { hand.frame(of: "Sign with this") != nil } && hand.frame(of: "Draw another") == nil)
      hand.settle(0.5)
      #expect(hand.frame(of: "Signature 1") == nil, "none of those that are kept was right")
      #expect(hand.frame(of: "Clear") == nil && hand.frame(of: "Eraser") == nil)
      hand.write(lenasName)
      #expect(hand.frame(of: "Clear") != nil && hand.frame(of: "Eraser") != nil)
      let room = CGRect(origin: .zero, size: hand.window.frame.size)
      for name in ["Cancel", "Sign with this", "Write with a finger", "Pen", "Eraser", "Undo", "Clear"] {
        let button = try #require(hand.frame(of: name), "\(name)")
        #expect(room.contains(button) && button.height >= 28, "\(name): \(button)")
      }
      // Nothing is signed or kept by Escape, and what was written stays on the pad.
      hand.press(.escape)
      #expect(hand.wait { model.sheet == nil } && lease.who(1) == 0 && model.signatureCount == 1 && model.hasInk)
      hand.settle(0.4)
      model.askForSignature()
      hand.settle(0.5)
      #expect(hand.frame(of: "Keep") != nil && hand.frame(of: "Signature 1") != nil)
      let bin = try #require(hand.frame(of: "Delete, Signature 1"))
      #expect(bin.width >= 28 && bin.height >= 28 && room.contains(bin))
    }
  }

  @Test("On a rule that no word names a signature stands on it, under the sentence over it")
  func onALoneRule() async throws {
    try await Lease.open(Papers.loneRule(), hasBlanks: false) { lease in
      let (hand, model) = (lease.hand, lease.model)
      hand.command("3")
      hand.click(hand.onPage(0, 120, 266))
      let page = model.packet.pages[0]
      guard case .signature(let placed)? = page.marks.first?.kind else {
        return #expect(Bool(false), "nothing was signed")
      }
      let foot = placed.frame.minY + placed.signature.baseline * placed.frame.width / placed.signature.size.width
      #expect(abs(foot - (792 - 274)) < 1, "on the rule")
      #expect(placed.frame.maxY < 792 - 246 && placed.frame.height >= 18, "\(placed.frame)")
    }
  }
}
